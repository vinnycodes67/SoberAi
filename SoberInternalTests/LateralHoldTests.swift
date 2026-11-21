import CoreGraphics
import XCTest

@testable import SoberInternal

/// Lateral hold (exploratory), HANDOFF 2.6d. Internal builds only: this test
/// bundle is hosted by SoberInternal because none of this code exists in the
/// public target. Synthetic gaze; nothing here says what a real eye does.
final class LateralHoldTests: XCTestCase {
  private typealias Schedule = OcularLateralHoldSchedule

  // MARK: - Schedule and setting

  func testTheDotHoldsFarLeftThenFarRightForThreeSecondsEach() {
    XCTAssertEqual(Schedule.label, "Lateral hold (exploratory)")
    XCTAssertEqual(Schedule.positions.count, 2)
    XCTAssertEqual(Schedule.holdDuration, 3)
    XCTAssertEqual(Schedule.totalDuration, 6)

    let left = Schedule.target(at: 1.5)
    let right = Schedule.target(at: 4.5)
    XCTAssertEqual(left.y, 0.5)
    XCTAssertEqual(right.y, 0.5)
    XCTAssertEqual(left.x, 1 - right.x, accuracy: 1e-12)
    // Further out than the protocol's own side-to-side travel, and inset far
    // enough that a 22 pt dot stays inside a 353 pt field.
    XCTAssertLessThan(left.x, 0.14)
    XCTAssertGreaterThan(right.x, 0.86)
    XCTAssertGreaterThan(left.x * 353, 11)

    // It never moves within a hold.
    for time in stride(from: 0.0, to: 3.0, by: 0.05) {
      XCTAssertEqual(Schedule.target(at: time).x, left.x)
      XCTAssertEqual(Schedule.target(at: 3 + time).x, right.x)
    }
    XCTAssertEqual(Schedule.holdIndex(at: 2.99), 0)
    XCTAssertEqual(Schedule.holdIndex(at: 3), 1)
    XCTAssertFalse(Schedule.isMeasured(at: 0.3))
    XCTAssertTrue(Schedule.isMeasured(at: 0.7))
    XCTAssertFalse(Schedule.isMeasured(at: 3.3))
    XCTAssertTrue(Schedule.isMeasured(at: 5.9))
    let outside: [Double] = [-1, 6, 60, .nan, .infinity]
    for time in outside {
      XCTAssertNil(Schedule.holdIndex(at: time))
      XCTAssertFalse(Schedule.isMeasured(at: time))
    }
    XCTAssertEqual(Schedule.target(at: .nan).x, left.x)
    XCTAssertEqual(Schedule.target(at: 99).x, right.x)

    // The scored protocol is still 25 and 11 seconds.
    XCTAssertEqual(OcularProtocolSchedule.totalDuration(for: .full), 25)
    XCTAssertEqual(OcularProtocolSchedule.totalDuration(for: .reducedMotion), 11)
  }

  func testTheToggleIsOffByDefault() throws {
    let suite = "lateral-hold-tests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertFalse(LateralHoldSetting.isEnabled(in: defaults))
    defaults.set(true, forKey: LateralHoldSetting.key)
    XCTAssertTrue(LateralHoldSetting.isEnabled(in: defaults))
  }

  // MARK: - Measures

  func testASteadyHoldHasNoSaccadesNoReversalsAndNoDrift() throws {
    let holder = Holder()
    let hold = try XCTUnwrap(analyze(holder))
    XCTAssertEqual(hold.version, OcularLateralHoldMetrics.currentVersion)
    XCTAssertEqual(hold.gazeSource, .calibrated)
    XCTAssertEqual(hold.saccadeVelocityThreshold, OcularDetailedAnalyzer.saccadeVelocityThreshold)
    XCTAssertEqual(try XCTUnwrap(hold.viewingDistanceMetres), 0.4, accuracy: 1e-12)
    for side in [try XCTUnwrap(hold.left), try XCTUnwrap(hold.right)] {
      XCTAssertGreaterThan(side.coverage, 0.95)
      // The saccade that brought the eyes to the dot is inside the settling
      // time and is not counted.
      XCTAssertEqual(side.saccadeCount, 0)
      XCTAssertEqual(side.velocitySignReversals, 0)
      XCTAssertEqual(try XCTUnwrap(side.driftRMSDegrees), 0, accuracy: 1e-9)
      // A few degrees from the centre at 40 cm. Not 45.
      XCTAssertEqual(try XCTUnwrap(side.eccentricityDegrees), 3.7, accuracy: 0.3)
    }
  }

  func testABeatingGazeIsCountedOnTheSideItHappens() throws {
    // On the right only: the eyes drift 1.2 degrees toward the centre over
    // 0.3 s and jump back, again and again.
    var holder = Holder()
    holder.beatingSides = [1]
    let hold = try XCTUnwrap(analyze(holder))
    let left = try XCTUnwrap(hold.left)
    let right = try XCTUnwrap(hold.right)
    XCTAssertEqual(left.saccadeCount, 0)
    XCTAssertEqual(left.velocitySignReversals, 0)

    // 2.4 measured seconds of a 0.3 s beat.
    XCTAssertEqual(Double(right.saccadeCount), 8, accuracy: 1)
    // Out and back on every beat.
    XCTAssertEqual(Double(try XCTUnwrap(right.velocitySignReversals)), 15, accuracy: 3)
    // A 1.2 degree sawtooth: 1.2 / sqrt(12).
    XCTAssertEqual(try XCTUnwrap(right.driftRMSDegrees), 1.2 / 12.0.squareRoot(), accuracy: 0.08)
  }

  func testFrameNoiseAloneIsNotCountedAsMovement() throws {
    for seed in 1...4 {
      var holder = Holder()
      holder.noiseDegrees = 0.1
      holder.seed = UInt64(seed)
      // The protocol capture the hold followed measured that same noise.
      let floor = OcularDetailedAnalyzer.noiseFloor(
        .init(positionRMSDegrees: 0.1 * 2.0.squareRoot(), velocityRMSDegreesPerSecond: 5.4, intervalCount: 200),
        frameSeconds: 1.0 / 60)
      let hold = try XCTUnwrap(analyze(holder, calibratedNoise: floor))
      for side in [try XCTUnwrap(hold.left), try XCTUnwrap(hold.right)] {
        XCTAssertEqual(side.saccadeCount, 0, "seed \(seed)")
        XCTAssertLessThanOrEqual(try XCTUnwrap(side.velocitySignReversals), 1, "seed \(seed)")
        XCTAssertEqual(try XCTUnwrap(side.driftRMSDegrees), 0.1 * 2.0.squareRoot(), accuracy: 0.04)
      }
    }
  }

  func testTheThresholdComesFromTheProtocolCaptureNotTheHold() throws {
    // A noisy protocol capture raised its threshold to 70 deg/s. A 1 degree
    // beat (60 deg/s in one frame) is under it and is not cut as a saccade;
    // with the usual 30 deg/s it is.
    var holder = Holder()
    holder.beatingSides = [0, 1]
    holder.beatDegrees = 1.0
    let usual = try XCTUnwrap(analyze(holder))
    XCTAssertGreaterThan(try XCTUnwrap(usual.left).saccadeCount, 5)

    let noisy = OcularDetailedAnalyzer.noiseFloor(
      .init(positionRMSDegrees: 0.3, velocityRMSDegreesPerSecond: 14, intervalCount: 200),
      frameSeconds: 1.0 / 60)
    let raised = try XCTUnwrap(analyze(holder, calibratedNoise: noisy))
    XCTAssertEqual(raised.saccadeVelocityThreshold, 70)
    XCTAssertEqual(try XCTUnwrap(raised.left).saccadeCount, 0)
  }

  func testWithoutACalibrationItFallsBackToEyeInHeadAngles() throws {
    var holder = Holder()
    holder.beatingSides = [0]
    let samples = holder.samples()

    for calibration in [nil, holder.calibration(passed: false)] as [OcularCalibration?] {
      let hold = try XCTUnwrap(OcularLateralHoldAnalyzer.analyze(
        samples: samples, startedAt: holder.start, calibration: calibration, protocolDetailed: nil))
      XCTAssertEqual(hold.gazeSource, .eyeInHead)
      XCTAssertNil(hold.viewingDistanceMetres)
      XCTAssertNil(hold.left?.eccentricityDegrees)
      XCTAssertGreaterThan(try XCTUnwrap(hold.left).saccadeCount, 5)
      XCTAssertEqual(try XCTUnwrap(hold.right).saccadeCount, 0)
    }

    // No screen gaze on the samples at all, even with a good calibration.
    var blind = holder
    blind.hasScreenGaze = false
    let hold = try XCTUnwrap(OcularLateralHoldAnalyzer.analyze(
      samples: blind.samples(), startedAt: blind.start, calibration: blind.calibration(passed: true),
      protocolDetailed: nil))
    XCTAssertEqual(hold.gazeSource, .eyeInHead)
  }

  func testASideThatWasNotSeenIsNotMeasured() throws {
    // Lids closed through the left hold.
    var holder = Holder()
    holder.closedSides = [0]
    let hold = try XCTUnwrap(analyze(holder))
    XCTAssertNil(hold.left)
    XCTAssertNotNil(hold.right)

    // Closed through both: nothing to record at all.
    holder.closedSides = [0, 1]
    XCTAssertNil(analyze(holder))

    XCTAssertNil(OcularLateralHoldAnalyzer.analyze(
      samples: [], startedAt: 0, calibration: nil, protocolDetailed: nil))
    // Samples from some other time are in neither hold.
    var mistimed = Holder()
    mistimed.start = 500
    XCTAssertNil(OcularLateralHoldAnalyzer.analyze(
      samples: mistimed.samples(), startedAt: 100, calibration: mistimed.calibration(passed: true),
      protocolDetailed: nil))
  }

  // MARK: - Stored, never scored

  func testItIsStoredWithTheCaptureAndOlderRecordsDecodeWithout() throws {
    var holder = Holder()
    holder.beatingSides = [1]
    let hold = try XCTUnwrap(analyze(holder))
    let summary = Self.protocolSummary()
    let with = summary.with(lateralHold: hold)

    // Nothing scored moved.
    XCTAssertEqual(with.smoothnessRisk, summary.smoothnessRisk)
    XCTAssertEqual(with.qualityScore, summary.qualityScore)
    XCTAssertEqual(with.features, summary.features)
    XCTAssertEqual(with.quality, summary.quality)
    XCTAssertEqual(with.telemetry, summary.telemetry)
    XCTAssertEqual(with.sampleCount, summary.sampleCount)
    var stripped = try XCTUnwrap(with.detailed)
    XCTAssertEqual(stripped.lateralHold, hold)
    stripped.lateralHold = nil
    XCTAssertEqual(stripped, summary.detailed)

    let data = try JSONEncoder().encode(with)
    XCTAssertEqual(try JSONDecoder().decode(GazeCaptureSummary.self, from: data), with)
    XCTAssertTrue(try XCTUnwrap(String(data: data, encoding: .utf8)).contains("\"lateralHold\""))

    // A record saved without one.
    let older = try JSONDecoder().decode(GazeCaptureSummary.self, from: JSONEncoder().encode(summary))
    XCTAssertNil(older.detailed?.lateralHold)
    XCTAssertEqual(older, summary)
  }

  // MARK: - Helpers

  private func analyze(
    _ holder: Holder, calibratedNoise: OcularNoiseFloor? = nil
  ) -> OcularLateralHoldMetrics? {
    var detailed = Self.protocolSummary().detailed
    detailed?.calibratedGaze = OcularCalibratedGazeMetrics(
      version: OcularCalibratedGazeMetrics.currentVersion, sampleCount: 0, viewingDistanceMetres: 0.4,
      fixation: nil, horizontalPursuit: nil, verticalPursuit: nil, smoothnessRiskV2: nil,
      noiseFloor: calibratedNoise)
    return OcularLateralHoldAnalyzer.analyze(
      samples: holder.samples(), startedAt: holder.start, calibration: holder.calibration(passed: true),
      protocolDetailed: detailed)
  }

  /// A scored protocol capture of someone on the dot throughout.
  static func protocolSummary() -> GazeCaptureSummary {
    let samples = protocolSamples()
    return OcularSignalAnalyzer().summarize(
      samples: samples, observedFrameCount: samples.count,
      liveQuality: CaptureQualitySnapshot(
        isSupported: true, hasCameraPermission: true, facePresent: true, centered: true,
        distanceAcceptable: true, lightingAcceptable: true, headStable: true,
        frameRate: 60, sampleCount: samples.count, dropoutRatio: 0, issues: []))
  }

  static func protocolSamples() -> [OcularSample] {
    (0..<Int(OcularProtocolSchedule.totalDuration * 60)).map { frame in
      let elapsed = (Double(frame) + 0.5) / 60
      let target = OcularProtocolSchedule.target(at: elapsed)
      let look = target.phase == .saccades ? OcularProtocolSchedule.target(at: elapsed - 0.2) : target
      let gx = -0.25 * (look.x - 0.5)
      let gy = 0.25 * (look.y - 0.5)
      return OcularSample(
        timestamp: 10 + elapsed, phase: target.phase, targetX: target.x, targetY: target.y,
        leftGazeX: gx + 0.01, leftGazeY: gy, rightGazeX: gx - 0.01, rightGazeY: gy,
        headX: 0, headY: 0, headZ: 1, blinkLeft: 0.05, blinkRight: 0.05)
    }
  }
}

/// The hold's way through the tracking service, after a finished capture.
/// Samples are fed in: the simulator has no TrueDepth camera.
@MainActor
final class LateralHoldCaptureTests: XCTestCase {
  func testTheHoldRunsAfterTheCaptureAndLeavesItAsItWas() throws {
    let service = FaceTrackingService()
    service.startOcularProtocol()
    for sample in LateralHoldTests.protocolSamples() { service.appendSample(sample) }
    let summary = service.stopOcularProtocol()
    XCTAssertNotNil(summary.detailed)
    XCTAssertNil(summary.detailed?.lateralHold)
    let published = (service.quality, service.status, service.assessment, service.sampleCount)

    service.startLateralHold(display: Holder.display)
    var holder = Holder()
    holder.start = try XCTUnwrap(service.lateralHoldStartedAt)
    holder.beatingSides = [1]
    let holdSamples = holder.samples()
    for sample in holdSamples { service.appendSample(sample) }
    XCTAssertEqual(service.sampleCount, holdSamples.count)
    let finished = service.finishLateralHold(after: summary)

    // The hold is recorded on the capture's detail...
    let hold = try XCTUnwrap(finished.detailed?.lateralHold)
    XCTAssertEqual(try XCTUnwrap(hold.left).saccadeCount, 0)
    XCTAssertGreaterThan(try XCTUnwrap(hold.right).saccadeCount, 5)
    // ...on eye-in-head angles here, because this capture had no calibration.
    XCTAssertEqual(hold.gazeSource, .eyeInHead)

    // ...and everything scored, and everything the service publishes about
    // the capture, is exactly what it was before the hold.
    XCTAssertEqual(finished.smoothnessRisk, summary.smoothnessRisk)
    XCTAssertEqual(finished.qualityScore, summary.qualityScore)
    XCTAssertEqual(finished.features, summary.features)
    XCTAssertEqual(finished.quality, summary.quality)
    XCTAssertEqual(finished.telemetry, summary.telemetry)
    XCTAssertEqual(finished.sampleCount, summary.sampleCount)
    var stripped = try XCTUnwrap(finished.detailed)
    stripped.lateralHold = nil
    XCTAssertEqual(stripped, summary.detailed)
    XCTAssertEqual(service.quality, published.0)
    XCTAssertEqual(service.status, published.1)
    XCTAssertEqual(service.assessment, published.2)
    XCTAssertEqual(service.sampleCount, published.3)
    XCTAssertNil(service.lateralHoldStartedAt)

    // Its samples are gone: a second finish has nothing to measure.
    XCTAssertEqual(service.finishLateralHold(after: summary), summary)
  }

  func testAbandoningTheHoldRecordsNothing() throws {
    let service = FaceTrackingService()
    service.startOcularProtocol()
    for sample in LateralHoldTests.protocolSamples() { service.appendSample(sample) }
    let summary = service.stopOcularProtocol()

    service.startLateralHold(display: Holder.display)
    XCTAssertNotNil(service.lateralHoldStartedAt)
    service.pause()
    XCTAssertNil(service.lateralHoldStartedAt)
    XCTAssertEqual(service.finishLateralHold(after: summary), summary)

    // Starting a new check drops a hold that was left running.
    service.startLateralHold(display: Holder.display)
    service.startEyeCalibration(field: Holder.field, display: Holder.display)
    XCTAssertNil(service.lateralHoldStartedAt)
    service.pause()
  }

  func testACaptureWithNoDetailHasNowhereToKeepAHold() {
    let service = FaceTrackingService()
    let empty = service.unusableSummary(issue: .interrupted)
    let hold = OcularLateralHoldMetrics(
      version: 1, gazeSource: .eyeInHead, saccadeVelocityThreshold: 30, viewingDistanceMetres: nil,
      left: nil, right: nil)
    XCTAssertEqual(empty.with(lateralHold: hold), empty)
  }
}

// MARK: - Synthetic holder

/// Someone doing the lateral hold (exploratory): their eyes reach each dot
/// `latency` after it appears and stay, unless told to beat.
struct Holder {
  static let field = CGRect(x: 20, y: 260, width: 353, height: 330)
  static let display = DisplayGeometry(nativePixelWidth: 1179, nativePixelHeight: 2556, nativeScale: 3)!

  var rate = 60.0
  /// When the hold started, on the samples' clock.
  var start = 300.0
  var latency = 0.3
  var distance = 0.4
  var noiseDegrees = 0.0
  /// Holds (0 left, 1 right) on which the eyes drift toward the centre and
  /// jump back every `beatSeconds`.
  var beatingSides: Set<Int> = []
  var beatSeconds = 0.3
  var beatDegrees = 1.2
  /// Holds spent with the lids closed.
  var closedSides: Set<Int> = []
  var hasScreenGaze = true
  var seed: UInt64 = 1

  func calibration(passed: Bool) -> OcularCalibration {
    OcularCalibration(
      metrics: OcularCalibrationMetrics(
        pointsScheduled: 5, pointsUsed: 5, residualRMSDegrees: passed ? 0.2 : 1.8,
        viewingDistanceMetres: distance, rejectedSampleFraction: 0, passed: passed),
      map: ScreenAffineMap(xx: 1, xy: 0, x0: 0, yx: 0, yy: 1, y0: 0),
      eyeInHeadPoints: [],
      field: Self.field,
      pointsPerMillimetre: Self.display.pointsPerMillimetre)
  }

  private func fieldUnits(degrees: Double) -> Double {
    tan(degrees * .pi / 180) * distance * 1_000 * Self.display.pointsPerMillimetre / Double(Self.field.width)
  }

  func samples() -> [OcularSample] {
    var state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1
    func uniform() -> Double {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(state >> 11) / Double(1 << 53)
    }
    func gaussian() -> Double {
      (-2 * log(max(uniform(), 1e-12))).squareRoot() * cos(2 * .pi * uniform())
    }

    let schedule = OcularLateralHoldSchedule.self
    var result: [OcularSample] = []
    for frame in 0..<Int((schedule.totalDuration * rate).rounded()) {
      let elapsed = (Double(frame) + 0.5) / rate
      guard let index = schedule.holdIndex(at: elapsed) else { continue }
      let target = schedule.target(at: elapsed)
      let sinceHold = elapsed - Double(index) * schedule.holdDuration
      let arrived = sinceHold >= latency
      var x = arrived ? target.x : (index > 0 ? schedule.positions[index - 1].x : 0.5)
      var y = 0.5
      if arrived, beatingSides.contains(index) {
        // Drift toward the centre, then jump back.
        let phase = (sinceHold - latency).truncatingRemainder(dividingBy: beatSeconds) / beatSeconds
        x += (target.x < 0.5 ? 1 : -1) * fieldUnits(degrees: beatDegrees) * phase
      }
      if noiseDegrees > 0 {
        x += gaussian() * fieldUnits(degrees: noiseDegrees)
        y += gaussian() * fieldUnits(degrees: noiseDegrees) * Double(Self.field.width / Self.field.height)
      }
      let lid = closedSides.contains(index) ? 0.9 : 0.05
      let gx = -0.25 * (x - 0.5)
      let gy = 0.25 * (y - 0.5)
      var sample = OcularSample(
        timestamp: start + elapsed, phase: target.phase, targetX: target.x, targetY: target.y,
        leftGazeX: gx + 0.01, leftGazeY: gy, rightGazeX: gx - 0.01, rightGazeY: gy,
        headX: 0, headY: 0, headZ: 1, blinkLeft: lid, blinkRight: lid)
      if hasScreenGaze {
        let point = ScreenGazePoint(
          x: Double(Self.field.minX) + x * Double(Self.field.width),
          y: Double(Self.field.minY) + y * Double(Self.field.height),
          validity: .onScreen, distanceMetres: distance)
        sample.setScreenGaze(ScreenGaze(left: point, right: point, combined: point))
      }
      result.append(sample)
    }
    return result
  }
}
