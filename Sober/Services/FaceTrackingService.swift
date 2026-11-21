@preconcurrency import ARKit
import AVFoundation
import Combine
import Foundation
import os
import simd

enum FaceTrackingStatus: Equatable {
  case idle
  case unsupported
  case permissionDenied
  case searching
  case tracking
  case limited(String)

  var label: String {
    switch self {
    case .idle: "Camera ready"
    case .unsupported: "Live face tracking unavailable"
    case .permissionDenied: "Camera permission required"
    case .searching: "Finding your face…"
    case .tracking: "Capture quality ready"
    case .limited(let reason): reason
    }
  }
}

/// Aggregates the per-anchor checks that otherwise only describe the final
/// camera frame. A capture must finish in a good state and remain acceptable
/// for at least the same 70% coverage required by the dropout gate.
struct CaptureQualityHistory: Sendable {
  static let minimumAcceptableFraction = 0.7

  private(set) var observationCount = 0
  private var facePresentCount = 0
  private var centeredCount = 0
  private var distanceAcceptableCount = 0
  private var lightingAcceptableCount = 0
  private var headStableCount = 0
  private var multipleFaceCount = 0

  /// More than this fraction of frames with another face in view and the
  /// capture does not count. A little slack absorbs a one-frame false
  /// detection; anything sustained could mean tracking followed someone else.
  static let maximumMultipleFaceFraction = 0.05

  mutating func record(
    facePresent: Bool,
    centered: Bool,
    distanceAcceptable: Bool,
    lightingAcceptable: Bool,
    headStable: Bool,
    otherFacesInView: Bool = false
  ) {
    observationCount += 1
    facePresentCount += facePresent ? 1 : 0
    centeredCount += centered ? 1 : 0
    distanceAcceptableCount += distanceAcceptable ? 1 : 0
    lightingAcceptableCount += lightingAcceptable ? 1 : 0
    headStableCount += headStable ? 1 : 0
    multipleFaceCount += otherFacesInView ? 1 : 0
  }

  func applying(to finalFrame: CaptureQualitySnapshot) -> CaptureQualitySnapshot {
    guard observationCount > 0 else { return finalFrame }

    var result = finalFrame
    result.facePresent = finalFrame.facePresent && isAcceptable(facePresentCount)
    result.centered = finalFrame.centered && isAcceptable(centeredCount)
    result.distanceAcceptable =
      finalFrame.distanceAcceptable && isAcceptable(distanceAcceptableCount)
    result.lightingAcceptable =
      finalFrame.lightingAcceptable && isAcceptable(lightingAcceptableCount)
    result.headStable = finalFrame.headStable && isAcceptable(headStableCount)

    if !result.facePresent { append(.noFace, to: &result.issues) }
    if !result.centered { append(.offCenter, to: &result.issues) }
    if !result.distanceAcceptable { append(.distance, to: &result.issues) }
    if !result.lightingAcceptable { append(.lowLight, to: &result.issues) }
    if !result.headStable { append(.unstable, to: &result.issues) }
    if Double(multipleFaceCount) / Double(observationCount) > Self.maximumMultipleFaceFraction {
      result.otherFacesInView = true
      result.issues.removeAll { $0 == .multipleFaces }
      result.issues.insert(.multipleFaces, at: 0)
    }
    return result
  }

  private func isAcceptable(_ passingCount: Int) -> Bool {
    Double(passingCount) / Double(observationCount) >= Self.minimumAcceptableFraction
  }

  private func append(
    _ issue: CaptureQualityIssue,
    to issues: inout [CaptureQualityIssue]
  ) {
    if !issues.contains(issue) { issues.append(issue) }
  }
}

/// ARKit face and eye capture for the research prototype. The service keeps a
/// bounded in-memory buffer of numeric landmarks. Camera frames are displayed
/// by ARSCNView but are never persisted or uploaded by this code.
@MainActor
final class FaceTrackingService: NSObject, ObservableObject {
  @Published private(set) var status: FaceTrackingStatus = .idle
  @Published private(set) var sampleCount = 0
  @Published private(set) var quality: CaptureQualitySnapshot = .idle
  /// The newest frame's measured values, for the recovery screen.
  @Published private(set) var measurement: CaptureMeasurement?
  /// Smoothed, debounced head position for guidance. Never used to judge
  /// whether a capture is valid -- `quality` still does that.
  @Published private(set) var headPosition: HeadPosition = .faceNotDetected
  /// VALID / DEGRADED / INVALID with one actionable sentence.
  @Published private(set) var assessment = CaptureAssessment(verdict: .invalid, guidance: nil)

  private(set) var session = ARSession()

  private let permissionStore: any PermissionStore
  private let analyzer = OcularSignalAnalyzer()
  private var samples: [OcularSample] = []
  private let maximumSamples = 1_800
  private var observedFrameCount = 0
  private var protocolStartedAt: TimeInterval?
  /// Set while the follow-the-dot calibration that precedes the protocol is
  /// running. On the same clock as ARKit's frame timestamps.
  private(set) var eyeCalibrationStartedAt: TimeInterval?
  /// The stimulus field in screen points, from the view that draws the dot.
  private var eyeCalibrationField: CGRect?
  /// The calibration fitted for the protocol about to run or running. In
  /// memory only: its quality numbers are stored with the capture, and it is
  /// dropped when the capture ends or is abandoned.
  @Published private(set) var eyeCalibration: OcularCalibration?
  #if INTERNAL_BUILD
  /// Lateral hold (exploratory): set while that optional step runs, after
  /// the protocol's summary has been computed. Internal builds only.
  private(set) var lateralHoldStartedAt: TimeInterval?
  /// The finished capture's calibration, kept in memory for the hold only.
  private var lateralHoldCalibration: OcularCalibration?
  /// What the finished capture published, put back when the hold ends so the
  /// hold leaves no trace on it.
  private var publishedBeforeLateralHold:
    (quality: CaptureQualitySnapshot, status: FaceTrackingStatus, assessment: CaptureAssessment, sampleCount: Int)?
  /// Device QA readout: how many faces ARKit is tracking. The capture itself
  /// only ever needs to know whether that is more than one.
  @Published private(set) var trackedFaceCount = 0
  #endif
  private var captureStartedAt: TimeInterval?
  private var recentHeadPositions: [SIMD3<Float>] = []
  private var qualityHistory = CaptureQualityHistory()
  private var wantsSessionRunning = false
  private var lastFaceSeenAt: TimeInterval?
  private var activeProtocolVariant: OcularProtocolVariant = .full
  private var positionGuide = HeadPositionGuide()
  /// Set when ARKit reports the session failed or was interrupted during this
  /// capture. The samples on either side of the gap are not one continuous
  /// recording, so the capture is not scored, however good it looks after.
  private var captureWasInterrupted = false
  private var telemetry = CaptureTelemetryRecorder()
  /// Read on the main actor when a capture starts, never from ARKit's
  /// delegate queue. Nil when no window scene was available: screen gaze is
  /// then not computed.
  private var display: DisplayGeometry?
  private var latestImage: CaptureImageStats?
  /// Face centre on the mirrored preview, for directional guidance.
  private var screenOffset: CGPoint?
  /// Image statistics are sampled on every Nth camera frame. Read from ARKit's
  /// delegate queue, so it lives behind a lock rather than on the main actor.
  private nonisolated let imageSampleCounter = OSAllocatedUnfairLock(initialState: 0)
  private nonisolated static let imageSampleInterval = 6

  init(permissionStore: any PermissionStore = SystemPermissionStore()) {
    self.permissionStore = permissionStore
    super.init()
    session.delegate = self
    if !isSupported {
      quality = .unsupported
      status = .unsupported
    }
  }

  var isSupported: Bool { Self.deviceSupportsFaceTracking }

  /// Hardware capability only: true on any iPhone with a TrueDepth camera,
  /// whether or not camera access has been granted.
  static var deviceSupportsFaceTracking: Bool { ARFaceTrackingConfiguration.isSupported }

  func attach(to newSession: ARSession) {
    guard session !== newSession else { return }
    session.pause()
    session.delegate = nil
    session = newSession
    session.delegate = self
    if wantsSessionRunning {
      runSessionIfAuthorized()
    }
  }

  /// `display` defaults to the foreground scene's screen, read here on the
  /// main actor.
  func startCalibration(display: DisplayGeometry? = nil) {
    eyeCalibrationStartedAt = nil
    eyeCalibration = nil
    #if INTERNAL_BUILD
    clearLateralHold()
    #endif
    beginCapture(display: display)
  }

  /// Starts the follow-the-dot calibration that runs immediately before the
  /// protocol (`OcularCalibrationSchedule`). `field` is the stimulus field in
  /// screen points. Call `finishEyeCalibration()` when its time is up, then
  /// `startOcularProtocol`.
  func startEyeCalibration(field: CGRect?, display: DisplayGeometry? = nil) {
    #if INTERNAL_BUILD
    clearLateralHold()
    #endif
    eyeCalibration = nil
    eyeCalibrationField = field
    eyeCalibrationStartedAt = ProcessInfo.processInfo.systemUptime
    beginCapture(display: display)
  }

  /// Fits the calibration and discards its samples, so none of them is in the
  /// buffer when the protocol starts. Nil when no calibration was running.
  @discardableResult
  func finishEyeCalibration() -> OcularCalibration? {
    guard let startedAt = eyeCalibrationStartedAt else { return nil }
    let calibration = OcularCalibrationFitter.fit(
      samples: samples, startedAt: startedAt, field: eyeCalibrationField, display: display)
    eyeCalibrationStartedAt = nil
    discardSamples()
    sampleCount = 0
    eyeCalibration = calibration
    return calibration
  }

  /// The protocol itself starts exactly as it did before calibration existed:
  /// a fresh buffer, a fresh quality history and a restarted session. A
  /// calibration fitted just before is kept for this capture.
  func startOcularProtocol(variant: OcularProtocolVariant = .full, display: DisplayGeometry? = nil) {
    activeProtocolVariant = variant
    eyeCalibrationStartedAt = nil
    #if INTERNAL_BUILD
    clearLateralHold()
    #endif
    protocolStartedAt = ProcessInfo.processInfo.systemUptime
    beginCapture(preserveProtocolStart: true, display: display)
  }

  func pause() {
    wantsSessionRunning = false
    session.pause()
    discardSamples()
    eyeCalibrationStartedAt = nil
    eyeCalibration = nil
    #if INTERNAL_BUILD
    clearLateralHold()
    #endif
    if status == .tracking { status = .idle }
  }

  #if INTERNAL_BUILD
  // MARK: - Lateral hold (exploratory), internal builds only

  /// Starts the lateral hold (exploratory) as its own capture. Call it only
  /// after `stopOcularProtocol()` has returned the capture's summary: the
  /// scored protocol has ended and been analysed by then, so nothing in the
  /// hold can reach it. Call `finishLateralHold(after:)` when its time is up.
  func startLateralHold(display: DisplayGeometry? = nil) {
    publishedBeforeLateralHold = (quality, status, assessment, sampleCount)
    eyeCalibrationStartedAt = nil
    lateralHoldStartedAt = ProcessInfo.processInfo.systemUptime
    beginCapture(display: display)
  }

  /// Measures the hold, discards its samples, and returns `summary` with the
  /// measures attached to its recorded detail. Everything scored in `summary`
  /// is returned as it came in. An interrupted hold records nothing.
  func finishLateralHold(after summary: GazeCaptureSummary) -> GazeCaptureSummary {
    guard let startedAt = lateralHoldStartedAt else { return summary }
    wantsSessionRunning = false
    session.pause()
    let metrics = captureWasInterrupted
      ? nil
      : OcularLateralHoldAnalyzer.analyze(
        samples: samples, startedAt: startedAt, calibration: lateralHoldCalibration,
        protocolDetailed: summary.detailed)
    discardSamples()
    if let published = publishedBeforeLateralHold {
      quality = published.quality
      status = published.status
      assessment = published.assessment
      sampleCount = published.sampleCount
    }
    clearLateralHold()
    return summary.with(lateralHold: metrics)
  }

  private func clearLateralHold() {
    lateralHoldStartedAt = nil
    lateralHoldCalibration = nil
    publishedBeforeLateralHold = nil
  }

  // MARK: - Device QA readout, internal builds only

  /// Gaze noise over the newest `seconds` of the in-memory buffer, and the
  /// saccade threshold it would set. Meaningful only while the person looks
  /// at one point and holds still. Numbers out; nothing is kept.
  func liveSteadyNoise(overLast seconds: Double = 2) -> OcularNoiseFloor? {
    guard let newest = samples.last?.timestamp else { return nil }
    let recent = samples.filter { $0.timestamp >= newest - seconds }
    let labels = OcularDetailedAnalyzer.labels(for: recent)
    var times: [Double] = []
    var xs: [Double] = []
    var ys: [Double] = []
    for (sample, label) in zip(recent, labels) where label == .valid {
      times.append(sample.timestamp)
      xs.append((sample.leftGazeX + sample.rightGazeX) / 2)
      ys.append((sample.leftGazeY + sample.rightGazeY) / 2)
    }
    return OcularDetailedAnalyzer.noiseFloor(
      OcularDetailedAnalyzer.steadyNoise(
        times: times, xs: xs, ys: ys, unitsToDegrees: OcularDetailedAnalyzer.degreesPerGazeUnit),
      frameSeconds: OcularDetailedAnalyzer.median(OcularDetailedAnalyzer.positiveIntervals(recent)))
  }
  #endif

  /// Per-frame face data lives only for the task that captured it. The privacy
  /// policy says it is gone when the task ends, so it is
  /// dropped on stop and pause rather than lingering until the next capture.
  private func discardSamples() {
    samples.removeAll()
    recentHeadPositions.removeAll()
  }

  func stopOcularProtocol() -> GazeCaptureSummary {
    wantsSessionRunning = false
    session.pause()

    var finalQuality = qualityHistory.applying(to: quality)
    if captureWasInterrupted {
      // Same treatment as a face lost at the end: `isUsable` does not read
      // `issues`, so the capture is invalidated through `facePresent`.
      finalQuality.facePresent = false
      finalQuality.issues = mergeIssues(finalQuality.issues, [.interrupted])
    }
    if let lastFaceSeenAt,
      ProcessInfo.processInfo.systemUptime - lastFaceSeenAt > 0.75
    {
      finalQuality.facePresent = false
      finalQuality.issues = mergeIssues(finalQuality.issues, [.noFace, .interrupted])
    }

    let summary = analyzer.summarize(
      samples: samples,
      observedFrameCount: observedFrameCount,
      liveQuality: finalQuality,
      variant: activeProtocolVariant,
      calibration: eyeCalibration
    )
    discardSamples()
    quality = summary.quality
    status = summary.quality.isUsable
      ? .tracking
      : .limited(summary.quality.primaryGuidance)
    assessment = CaptureAssessment.assess(
      summary.quality, image: telemetry.averageImage, calibration: eyeCalibration?.metrics)
    #if INTERNAL_BUILD
    // Kept in memory for the lateral hold (exploratory), if it runs next.
    lateralHoldCalibration = eyeCalibration
    #endif
    eyeCalibration = nil
    var captureTelemetry = telemetry.summary(verdict: assessment.verdict)
    captureTelemetry.eyeInHeadGazeNoise = summary.detailed?.noiseFloor
    captureTelemetry.calibratedGazeNoise = summary.detailed?.calibratedGaze?.noiseFloor
    return summary.with(telemetry: captureTelemetry)
  }

  /// Builds a summary for an ocular protocol that never produced measurements
  /// (unsupported device, denied permission, or a skipped task).
  ///
  /// The snapshot must not inherit measurement fields from the earlier
  /// calibration capture: a skipped task would otherwise be recorded as a
  /// high-quality eye-tracking capture in the research archive.
  func unusableSummary(issue: CaptureQualityIssue) -> GazeCaptureSummary {
    var snapshot = issue == .unsupported ? .unsupported : quality
    if issue == .permissionDenied {
      snapshot.hasCameraPermission = false
    }
    snapshot.facePresent = false
    snapshot.centered = false
    snapshot.distanceAcceptable = false
    snapshot.lightingAcceptable = false
    snapshot.headStable = false
    snapshot.frameRate = 0
    snapshot.sampleCount = 0
    snapshot.dropoutRatio = 1
    snapshot.issues = mergeIssues(snapshot.issues, [issue, .insufficientSamples])

    return GazeCaptureSummary(
      smoothnessRisk: 1,
      qualityScore: 0,
      sampleCount: 0,
      capturedDurationMilliseconds: 0,
      quality: snapshot,
      features: .unavailable,
      protocolVariant: activeProtocolVariant
    )
  }

  private func beginCapture(preserveProtocolStart: Bool = false, display: DisplayGeometry? = nil) {
    self.display = display ?? DisplayGeometry.current()
    samples.removeAll(keepingCapacity: true)
    sampleCount = 0
    observedFrameCount = 0
    captureStartedAt = nil
    recentHeadPositions.removeAll(keepingCapacity: true)
    qualityHistory = CaptureQualityHistory()
    lastFaceSeenAt = nil
    positionGuide.reset()
    headPosition = .faceNotDetected
    captureWasInterrupted = false
    telemetry = CaptureTelemetryRecorder()
    telemetry.displayIsKnownModel = self.display?.isKnownModel
    latestImage = nil
    screenOffset = nil
    wantsSessionRunning = true
    if !preserveProtocolStart { protocolStartedAt = nil }

    guard isSupported else {
      quality = .unsupported
      status = .unsupported
      return
    }

    runSessionIfAuthorized()
  }

  private func runSessionIfAuthorized() {
    switch permissionStore.cameraAuthorization {
    case .authorized:
      startAuthorizedSession()
    case .notDetermined:
      status = .searching
      Task { [weak self] in
        guard let self else { return }
        let nextState = await self.permissionStore.requestCameraAuthorization()
        if nextState == .authorized {
          self.startAuthorizedSession()
        } else {
          self.markPermissionDenied()
        }
      }
    case .denied, .restricted:
      markPermissionDenied()
    @unknown default:
      markPermissionDenied()
    }
  }

  private func startAuthorizedSession() {
    guard wantsSessionRunning else { return }
    let configuration = ARFaceTrackingConfiguration()
    configuration.isLightEstimationEnabled = true
    // One face is the default, and ARKit silently picks it. Tracking more is
    // the only way to notice a second person in frame.
    configuration.maximumNumberOfTrackedFaces =
      min(ARFaceTrackingConfiguration.supportedNumberOfTrackedFaces, 3)
    session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
    quality = CaptureQualitySnapshot(
      isSupported: true,
      hasCameraPermission: true,
      facePresent: false,
      centered: false,
      distanceAcceptable: false,
      lightingAcceptable: false,
      headStable: false,
      frameRate: 0,
      sampleCount: 0,
      dropoutRatio: 1,
      issues: [.noFace, .insufficientSamples]
    )
    status = .searching
  }

  private func markPermissionDenied() {
    wantsSessionRunning = false
    quality = CaptureQualitySnapshot(
      isSupported: true,
      hasCameraPermission: false,
      facePresent: false,
      centered: false,
      distanceAcceptable: false,
      lightingAcceptable: false,
      headStable: false,
      frameRate: 0,
      sampleCount: 0,
      dropoutRatio: 1,
      issues: [.permissionDenied]
    )
    status = .permissionDenied
  }

  private func ingest(
    face: ARFaceAnchor,
    trackedFaceCount: Int,
    screenOffset: CGPoint?,
    cameraTransform: simd_float4x4?,
    timestamp: TimeInterval,
    ambientIntensity: CGFloat?
  ) {
    guard wantsSessionRunning else { return }
    let otherFacesInView = trackedFaceCount > 1
    #if INTERNAL_BUILD
    if self.trackedFaceCount != trackedFaceCount { self.trackedFaceCount = trackedFaceCount }
    #endif
    telemetry.recordFace(
      tracked: face.isTracked, faceCount: trackedFaceCount,
      timestamp: timestamp, now: ProcessInfo.processInfo.systemUptime)
    self.screenOffset = screenOffset
    if captureStartedAt == nil { captureStartedAt = timestamp }
    lastFaceSeenAt = ProcessInfo.processInfo.systemUptime

    let leftForward = face.leftEyeTransform.columns.2
    let rightForward = face.rightEyeTransform.columns.2
    let head = face.transform
    // Camera-relative, not world: see `FaceGeometry`. Without a frame (never
    // expected while tracking) there is no camera pose to measure against.
    let headPosition = cameraTransform.map { FaceGeometry.portraitPosition(face: head, camera: $0) }
      ?? SIMD3<Float>(head.columns.3.x, head.columns.3.y, head.columns.3.z)
    recentHeadPositions.append(headPosition)
    if recentHeadPositions.count > 30 {
      recentHeadPositions.removeFirst(recentHeadPositions.count - 30)
    }

    let target = currentTarget(at: timestamp)

    // `headPosition` in this scope is the local SIMD3; the guide is published
    // on the property of the same name.
    self.headPosition = face.isTracked
      ? positionGuide.update(
        x: Double(headPosition.x), y: Double(headPosition.y), z: Double(headPosition.z))
      : positionGuide.update(x: nil, y: nil, z: nil)

    let blinkLeft = face.blendShapes[.eyeBlinkLeft]?.doubleValue
    let blinkRight = face.blendShapes[.eyeBlinkRight]?.doubleValue
    var sample = OcularSample(
      timestamp: timestamp,
      phase: target.phase,
      targetX: target.x,
      targetY: target.y,
      leftGazeX: Double(leftForward.x),
      leftGazeY: Double(leftForward.y),
      rightGazeX: Double(rightForward.x),
      rightGazeY: Double(rightForward.y),
      headX: Double(head.columns.2.x),
      headY: Double(head.columns.2.y),
      headZ: Double(head.columns.2.z),
      blinkLeft: blinkLeft,
      blinkRight: blinkRight
    )
    // Head-free gaze on the screen, from the same eye and face transforms
    // plus the frame's camera pose. Recorded only (HANDOFF 2.5).
    if let cameraTransform, let display {
      sample.setScreenGaze(ScreenGazeGeometry.gaze(
        face: head, leftEye: face.leftEyeTransform, rightEye: face.rightEyeTransform,
        camera: cameraTransform, display: display))
    }
    appendSample(sample)

    let duration = max(timestamp - (captureStartedAt ?? timestamp), 0.1)
    let frameRate = samples.count > 1 ? Double(samples.count - 1) / duration : 0
    let dropoutRatio = observedFrameCount > 0
      ? max(1 - (Double(samples.count) / Double(observedFrameCount)), 0)
      : 1
    let limits = CaptureMeasurement.self
    let centered = abs(Double(headPosition.x)) <= limits.horizontalLimitMetres
      && abs(Double(headPosition.y)) <= limits.verticalLimitMetres
    let distance = abs(Double(headPosition.z))
    let distanceAcceptable = limits.distanceRangeMetres.contains(distance)
    let lightingAcceptable = Double(ambientIntensity ?? 0) >= limits.minimumLight
    let movement = recentHeadMovement()
    let headStable = movement <= limits.maximumMovementMetresPerFrame
    measurement = CaptureMeasurement(
      facePresent: face.isTracked, otherFacesInView: otherFacesInView,
      horizontalMetres: Double(headPosition.x), verticalMetres: Double(headPosition.y),
      distanceMetres: distance, ambientLight: ambientIntensity.map(Double.init),
      movementMetresPerFrame: movement, frameRate: frameRate, sampleCount: samples.count)

    qualityHistory.record(
      facePresent: face.isTracked,
      centered: centered,
      distanceAcceptable: distanceAcceptable,
      lightingAcceptable: lightingAcceptable,
      headStable: headStable,
      otherFacesInView: otherFacesInView
    )

    var issues: [CaptureQualityIssue] = []
    if otherFacesInView { issues.append(.multipleFaces) }
    if !face.isTracked { issues.append(.noFace) }
    if !centered { issues.append(.offCenter) }
    if !distanceAcceptable { issues.append(.distance) }
    if !lightingAcceptable { issues.append(.lowLight) }
    if !headStable { issues.append(.unstable) }
    if samples.count >= 20, frameRate < limits.minimumFrameRate { issues.append(.lowFrameRate) }
    if samples.count < 20 { issues.append(.insufficientSamples) }

    quality = CaptureQualitySnapshot(
      isSupported: true,
      hasCameraPermission: true,
      facePresent: face.isTracked,
      centered: centered,
      distanceAcceptable: distanceAcceptable,
      lightingAcceptable: lightingAcceptable,
      headStable: headStable,
      frameRate: frameRate,
      sampleCount: samples.count,
      dropoutRatio: dropoutRatio,
      issues: issues,
      otherFacesInView: otherFacesInView
    )
    invalidateLiveCaptureIfInterrupted()
    assessment = CaptureAssessment.assess(quality, image: latestImage, calibration: eyeCalibration?.metrics)
    status = quality.isUsable ? .tracking : .limited(liveGuidance)
  }

  /// Where the dot is for a frame captured at `timestamp`.
  private func currentTarget(at timestamp: TimeInterval) -> OcularTarget {
    #if INTERNAL_BUILD
    if let lateralHoldStartedAt {
      return OcularLateralHoldSchedule.target(at: timestamp - lateralHoldStartedAt)
    }
    #endif
    if let protocolStartedAt {
      return OcularProtocolSchedule.target(at: timestamp - protocolStartedAt, variant: activeProtocolVariant)
    }
    if let eyeCalibrationStartedAt {
      return OcularCalibrationSchedule.target(at: timestamp - eyeCalibrationStartedAt)
    }
    return OcularTarget(phase: .calibration, x: 0.5, y: 0.5)
  }

  /// Adds one sample to the bounded buffer. `ingest` is the only caller in the
  /// app; it is not private so tests can feed samples, because the simulator
  /// has no TrueDepth camera to produce them.
  func appendSample(_ sample: OcularSample) {
    samples.append(sample)
    if samples.count > maximumSamples {
      // Calibration has no time limit. Trimming samples without trimming the
      // frame count and start time made dropout climb past 30% and frame rate
      // decay after ~40 s, so a calibration left open could never pass again.
      let trimmed = samples.count - maximumSamples
      samples.removeFirst(trimmed)
      observedFrameCount = max(observedFrameCount - trimmed, samples.count)
      captureStartedAt = samples.first?.timestamp
    }
    sampleCount = samples.count
  }

  /// What to tell the person while the capture is not yet usable.
  ///
  /// Position comes from the debounced guide rather than the raw per-frame
  /// issues, which flip whenever a head rests on a threshold. Once the guide
  /// is satisfied, raw position issues are ignored for copy and the next real
  /// problem -- light, stillness, frame rate -- is shown instead.
  private var liveGuidance: String {
    if quality.issues.first == .interrupted { return CaptureQualityIssue.interrupted.guidance }
    if quality.otherFacesInView { return CaptureQualityIssue.multipleFaces.guidance }
    if case .offCenter(let horizontal, let vertical) = headPosition,
      DirectionalGuidance.isEnabled, let screenOffset,
      let directional = DirectionalGuidance.text(
        screenOffset: screenOffset, horizontal: horizontal != nil, vertical: vertical != nil)
    {
      return directional
    }
    if headPosition != .centered { return headPosition.guidance }
    let positional: [CaptureQualityIssue] = [.noFace, .offCenter, .distance]
    return quality.issues.first { !positional.contains($0) }?.guidance
      ?? HeadPosition.centered.guidance
  }

  // MARK: - Session failure and interruption

  /// ARKit stopped delivering frames while the app stayed in the foreground
  /// -- another process took the camera, or the hardware became unavailable.
  /// Backgrounding is handled separately by `ScreeningFlowView` through
  /// `scenePhase`.
  func handleSessionInterrupted() {
    guard wantsSessionRunning else { return }
    captureWasInterrupted = true
    invalidateLiveCaptureIfInterrupted()
    status = .limited("Camera interrupted. Hold on while it reconnects.")
  }

  /// The camera is back. Restart from a clean tracking state so the frames
  /// that resume are not stitched onto the ones before the gap; the capture
  /// itself stays marked interrupted and will not be scored.
  func handleSessionInterruptionEnded() {
    guard wantsSessionRunning, isSupported,
      permissionStore.cameraAuthorization == .authorized
    else { return }
    recentHeadPositions.removeAll(keepingCapacity: true)
    positionGuide.reset()
    headPosition = .faceNotDetected
    startAuthorizedSession()
  }

  /// ARKit gave up. Permission revoked mid-session is reported as such so the
  /// existing Settings path applies; anything else is a camera failure the
  /// person cannot fix by moving, so the capture ends rather than waiting.
  func handleSessionFailure(_ error: any Error) {
    // A failure reported after the capture ended must not rewrite the status
    // behind the result screen.
    guard wantsSessionRunning else { return }
    captureWasInterrupted = true
    if let arError = error as? ARError, arError.code == .cameraUnauthorized {
      markPermissionDenied()
      return
    }
    wantsSessionRunning = false
    session.pause()
    quality.issues = mergeIssues(quality.issues, [.interrupted])
    invalidateLiveCaptureIfInterrupted()
    status = .limited("The camera stopped. End the task and try again.")
  }

  /// An interrupted eye-task capture is rejected at the end however it looks
  /// after the gap, so the live quality has to say so as well. Left usable,
  /// the task carried on, the recovery screen never appeared, and the person
  /// waited out a run that could not count with no way to end it.
  ///
  /// Calibration is exempt: its frames are never scored, and the eye task
  /// starts a fresh capture.
  private func invalidateLiveCaptureIfInterrupted() {
    guard captureWasInterrupted, protocolStartedAt != nil else { return }
    quality.facePresent = false
    quality.issues = [.interrupted] + quality.issues.filter { $0 != .interrupted }
  }

  private func recentHeadMovement() -> Double {
    guard recentHeadPositions.count > 2 else { return 1 }
    var total = 0.0
    for index in 1..<recentHeadPositions.count {
      total += Double(simd_distance(recentHeadPositions[index], recentHeadPositions[index - 1]))
    }
    return total / Double(recentHeadPositions.count - 1)
  }

  private func mergeIssues(
    _ existing: [CaptureQualityIssue],
    _ additions: [CaptureQualityIssue]
  ) -> [CaptureQualityIssue] {
    var result = existing
    for issue in additions where !result.contains(issue) { result.append(issue) }
    return result
  }
}

extension FaceTrackingService: ARSessionDelegate {
  nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
    // Measured here, on ARKit's queue, so the frame itself is never retained
    // or sent anywhere: only four numbers cross to the main actor.
    let sampleNow = imageSampleCounter.withLock { count -> Bool in
      count += 1
      return count % Self.imageSampleInterval == 0
    }
    let image = sampleNow ? Self.imageStats(of: frame.capturedImage) : nil
    Task { @MainActor [weak self] in
      guard let self, self.wantsSessionRunning else { return }
      self.observedFrameCount += 1
      self.telemetry.recordFrame()
      if let image {
        self.latestImage = image
        self.telemetry.recordImage(image)
      }
    }
  }

  private nonisolated static func imageStats(of pixelBuffer: CVPixelBuffer) -> CaptureImageStats? {
    guard CVPixelBufferGetPlaneCount(pixelBuffer) >= 1 else { return nil }
    CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return nil }
    return CaptureImageStats.measure(
      luma: base.assumingMemoryBound(to: UInt8.self),
      width: CVPixelBufferGetWidthOfPlane(pixelBuffer, 0),
      height: CVPixelBufferGetHeightOfPlane(pixelBuffer, 0),
      bytesPerRow: CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
    )
  }

  nonisolated func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
    guard anchors.contains(where: { $0 is ARFaceAnchor }) else { return }
    let frame = session.currentFrame
    // Every face in the frame, not just the ones in this update, so a second
    // person is counted even on frames where only the first one moved.
    let faces = (frame?.anchors ?? anchors).compactMap { $0 as? ARFaceAnchor }
    let tracked = faces.filter(\.isTracked)
    // Follow the nearest face: the person holding the phone.
    guard let face = tracked.min(by: { abs($0.transform.columns.3.z) < abs($1.transform.columns.3.z) })
      ?? faces.first
    else { return }
    let timestamp = frame?.timestamp ?? ProcessInfo.processInfo.systemUptime
    let cameraTransform = frame?.camera.transform
    let ambientIntensity = frame?.lightEstimate?.ambientIntensity
    let screenOffset = frame.map { frame -> CGPoint in
      let centre = face.transform.columns.3
      let projected = frame.camera.projectPoint(
        simd_float3(centre.x, centre.y, centre.z), orientation: .portrait,
        viewportSize: CGSize(width: 1, height: 1))
      return DirectionalGuidance.mirroredOffset(fromProjected: projected)
    }

    Task { @MainActor [weak self] in
      self?.ingest(
        face: face, trackedFaceCount: tracked.count, screenOffset: screenOffset,
        cameraTransform: cameraTransform, timestamp: timestamp, ambientIntensity: ambientIntensity)
    }
  }

  nonisolated func session(_ session: ARSession, didFailWithError error: any Error) {
    Task { @MainActor [weak self] in self?.handleSessionFailure(error) }
  }

  nonisolated func sessionWasInterrupted(_ session: ARSession) {
    Task { @MainActor [weak self] in self?.handleSessionInterrupted() }
  }

  nonisolated func sessionInterruptionEnded(_ session: ARSession) {
    Task { @MainActor [weak self] in self?.handleSessionInterruptionEnded() }
  }

  nonisolated func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
    let nextStatus: FaceTrackingStatus
    switch camera.trackingState {
    case .normal:
      nextStatus = .searching
    case .notAvailable:
      nextStatus = .limited("Face tracking unavailable")
    case .limited(let reason):
      switch reason {
      case .excessiveMotion: nextStatus = .limited("Hold the phone steadier")
      case .insufficientFeatures: nextStatus = .limited("Move into more even light")
      case .initializing: nextStatus = .searching
      case .relocalizing: nextStatus = .limited("Re-centering…")
      @unknown default: nextStatus = .limited("Tracking quality is limited")
      }
    }

    Task { @MainActor [weak self] in
      guard let self, self.status != .permissionDenied, self.status != .unsupported else { return }
      if !self.quality.isUsable { self.status = nextStatus }
    }
  }
}
