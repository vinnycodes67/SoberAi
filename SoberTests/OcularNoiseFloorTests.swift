import CoreGraphics
import XCTest

@testable import Sober

/// The measured noise floor and the saccade threshold it sets (HANDOFF 2.6c),
/// on synthetic Gaussian noise. Real camera noise is not Gaussian and has not
/// been measured; these tests only show the arithmetic does what it says.
final class OcularNoiseFloorTests: XCTestCase {
  private typealias Analyzer = OcularDetailedAnalyzer

  // MARK: - The estimate

  func testNoiseIsMeasuredPerFrameAndPerSecond() throws {
    // 0.2 degrees per axis every frame: 0.2 * sqrt(2) with both axes, and an
    // RMS speed near 10.8 deg/s through the median-of-3 filter at 60 Hz.
    var follower = GazeFollower()
    follower.noiseDegrees = 0.2
    let floor = try XCTUnwrap(try calibratedGaze(follower).noiseFloor)
    XCTAssertEqual(floor.positionRMSDegrees, 0.2 * 2.0.squareRoot(), accuracy: 0.05)
    XCTAssertEqual(floor.velocityRMSDegreesPerSecond, 10.8, accuracy: 2.2)
    // The three seconds of fixation, and nothing else.
    XCTAssertEqual(Double(floor.intervalCount), OcularProtocolSchedule.fixationDuration * 60, accuracy: 3)

    // Twice the noise, twice both numbers.
    follower.noiseDegrees = 0.4
    let louder = try XCTUnwrap(try calibratedGaze(follower).noiseFloor)
    XCTAssertEqual(louder.positionRMSDegrees / floor.positionRMSDegrees, 2, accuracy: 0.25)
    XCTAssertEqual(louder.velocityRMSDegreesPerSecond / floor.velocityRMSDegreesPerSecond, 2, accuracy: 0.25)
  }

  func testRealSaccadesDuringFixationAreNotCountedAsNoise() throws {
    var steady = GazeFollower()
    steady.noiseDegrees = 0.1
    var jerked = steady
    jerked.fixationJerks = [0.6, 1.4, 2.2]
    let quiet = try XCTUnwrap(try calibratedGaze(steady).noiseFloor)
    let withSaccades = try XCTUnwrap(try calibratedGaze(jerked).noiseFloor)
    // Six 1.5 degree jumps in three seconds barely move a median.
    XCTAssertEqual(withSaccades.positionRMSDegrees, quiet.positionRMSDegrees, accuracy: 0.02)
    XCTAssertEqual(
      withSaccades.velocityRMSDegreesPerSecond, quiet.velocityRMSDegreesPerSecond, accuracy: 0.8)
    XCTAssertEqual(try XCTUnwrap(try calibratedGaze(jerked).fixation).intrusiveSaccadeCount, 6)
  }

  func testThereIsNoEstimateWithoutSteadyGaze() throws {
    // Lids closed through fixation, and no calibration behind the capture:
    // nothing to estimate from, so the fixed threshold stays and the record
    // does not claim to know what it could resolve.
    var follower = GazeFollower()
    follower.closedPhases = [.fixation]
    follower.noiseDegrees = 0.3
    let record = try XCTUnwrap(analyze(follower.samples(), calibration: nil))
    XCTAssertNil(record.noiseFloor)
    XCTAssertFalse(record.saccadeMeasuresDegraded)

    XCTAssertNil(Analyzer.steadyNoise(times: [], xs: [], ys: [], unitsToDegrees: 1))
    let few = (0..<10).map { Double($0) / 60 }
    XCTAssertNil(Analyzer.steadyNoise(times: few, xs: few, ys: few, unitsToDegrees: 1))
    XCTAssertNil(Analyzer.steadyNoise(times: few, xs: [], ys: few, unitsToDegrees: 1))
  }

  // MARK: - The threshold

  func testTheThresholdIsTheLargerOfThirtyAndKTimesNoiseVelocity() throws {
    let k = Analyzer.noiseVelocityMultiplier
    XCTAssertEqual(k, 5)
    func floor(_ velocity: Double, frame: Double? = 1.0 / 60) -> OcularNoiseFloor? {
      Analyzer.noiseFloor(
        .init(positionRMSDegrees: 0.1, velocityRMSDegreesPerSecond: velocity, intervalCount: 180),
        frameSeconds: frame)
    }

    // Quiet: the usual 30 deg/s, and the 0.5 degree minimum amplitude.
    let quiet = try XCTUnwrap(floor(4))
    XCTAssertEqual(quiet.saccadeVelocityThreshold, 30)
    XCTAssertEqual(quiet.smallestResolvableSaccadeDegrees, 0.5)
    XCTAssertTrue(quiet.resolvesSubDegreeSaccades)

    // Noisier: k times the noise, and the smallest saccade grows with it.
    let noisy = try XCTUnwrap(floor(10))
    XCTAssertEqual(noisy.saccadeVelocityThreshold, 10 * k)
    XCTAssertEqual(noisy.smallestResolvableSaccadeDegrees, 10 * k / 60, accuracy: 1e-12)
    XCTAssertTrue(noisy.resolvesSubDegreeSaccades)

    // Too noisy: a saccade under a degree cannot cross the threshold.
    let lost = try XCTUnwrap(floor(20))
    XCTAssertEqual(lost.saccadeVelocityThreshold, 20 * k)
    XCTAssertGreaterThan(lost.smallestResolvableSaccadeDegrees, Analyzer.largestSaccadeStillResolved)
    XCTAssertFalse(lost.resolvesSubDegreeSaccades)

    // 30 Hz at the floor threshold is one degree exactly: still resolved.
    XCTAssertEqual(try XCTUnwrap(floor(0, frame: 1.0 / 30)).resolvesSubDegreeSaccades, true)
    XCTAssertEqual(try XCTUnwrap(floor(8, frame: 1.0 / 30)).resolvesSubDegreeSaccades, false)
    // An unknown or broken frame time falls back to 60 Hz.
    XCTAssertEqual(floor(10, frame: nil)?.smallestResolvableSaccadeDegrees, noisy.smallestResolvableSaccadeDegrees)
    XCTAssertEqual(floor(10, frame: .nan)?.smallestResolvableSaccadeDegrees, noisy.smallestResolvableSaccadeDegrees)

    XCTAssertNil(Analyzer.noiseFloor(nil, frameSeconds: 1.0 / 60))
    XCTAssertNil(floor(.nan))
    XCTAssertNil(floor(.infinity))
  }

  func testAQuietCaptureKeepsThirtyDegreesPerSecond() throws {
    for noise in [0.0, 0.05] {
      var follower = GazeFollower()
      follower.noiseDegrees = noise
      let floor = try XCTUnwrap(try calibratedGaze(follower).noiseFloor)
      XCTAssertEqual(floor.saccadeVelocityThreshold, Analyzer.saccadeVelocityThreshold, "noise \(noise)")
      XCTAssertEqual(
        floor.smallestResolvableSaccadeDegrees, Analyzer.minimumSaccadeAmplitude, accuracy: 1e-9,
        "noise \(noise)")
      XCTAssertTrue(floor.resolvesSubDegreeSaccades)
    }
  }

  func testNoiseIsNoLongerReadAsSaccades() throws {
    // With the fixed threshold, 0.2 degrees a frame found saccades in a
    // perfect follower and put smoothness risk v2 near 0.18, and 0.3 near 0.5
    // (HANDOFF 2.6b). Now no noise level produces one.
    for noise in [0.15, 0.2, 0.3, 0.5] {
      for seed in 1...4 {
        var follower = GazeFollower()
        follower.noiseDegrees = noise
        follower.seed = UInt64(seed)
        let gaze = try calibratedGaze(follower)
        XCTAssertGreaterThan(
          try XCTUnwrap(gaze.noiseFloor).saccadeVelocityThreshold, Analyzer.saccadeVelocityThreshold,
          "noise \(noise) seed \(seed)")
        XCTAssertEqual(gaze.fixation?.intrusiveSaccadeCount, 0, "noise \(noise) seed \(seed)")
        XCTAssertEqual(gaze.horizontalPursuit?.catchUpSaccadeCount, 0, "noise \(noise) seed \(seed)")
        XCTAssertEqual(gaze.verticalPursuit?.catchUpSaccadeCount, 0, "noise \(noise) seed \(seed)")
      }
    }

    // And while sub-degree saccades can still be resolved, v2 stays low.
    for seed in 1...4 {
      var follower = GazeFollower()
      follower.noiseDegrees = 0.15
      follower.seed = UInt64(seed)
      let gaze = try calibratedGaze(follower)
      XCTAssertEqual(gaze.noiseFloor?.resolvesSubDegreeSaccades, true, "seed \(seed)")
      XCTAssertLessThan(try XCTUnwrap(gaze.smoothnessRiskV2), 0.06, "seed \(seed)")
    }
  }

  func testRealStepsAreStillSeenThroughOrdinaryNoise() throws {
    var follower = GazeFollower()
    follower.noiseDegrees = 0.1
    follower.stepInterval = 0.3
    let gaze = try calibratedGaze(follower)
    // Three seconds of fixation put the estimate within about a tenth of
    // itself, so the threshold sits at or just over 30.
    XCTAssertLessThan(try XCTUnwrap(gaze.noiseFloor).saccadeVelocityThreshold, 33)
    XCTAssertGreaterThan(try XCTUnwrap(gaze.horizontalPursuit?.catchUpSaccadesPerSecond), 1.5)
    XCTAssertGreaterThan(try XCTUnwrap(gaze.smoothnessRiskV2), 0.3)
  }

  // MARK: - Degraded, for detailed measures only

  func testANoisyCaptureIsDegradedForDetailedMeasuresOnly() throws {
    var follower = GazeFollower()
    follower.noiseDegrees = 0.4
    let summary = summarize(follower)
    let detailed = try XCTUnwrap(summary.detailed)
    let gaze = try XCTUnwrap(detailed.calibratedGaze)
    let floor = try XCTUnwrap(gaze.noiseFloor)

    // Too noisy to see a sub-degree saccade: v2 is left unmeasured, not
    // guessed. The measures that do not lean on saccade counts stay.
    XCTAssertFalse(floor.resolvesSubDegreeSaccades)
    XCTAssertGreaterThan(floor.smallestResolvableSaccadeDegrees, 1)
    XCTAssertNil(gaze.smoothnessRiskV2)
    XCTAssertEqual(try XCTUnwrap(gaze.horizontalPursuit?.gain), 1, accuracy: 0.1)
    XCTAssertNotNil(gaze.fixation?.bceaSquareDegrees)
    XCTAssertTrue(detailed.saccadeMeasuresDegraded)
    XCTAssertEqual(detailed.noiseFloor?.resolvesSubDegreeSaccades, false)

    // Only the detailed measures. The capture still counts, its verdict is
    // untouched and the score is what the scored path alone makes it.
    XCTAssertTrue(summary.quality.isUsable)
    XCTAssertEqual(
      CaptureAssessment.assess(summary.quality, image: nil, calibration: detailed.calibration).verdict, .valid)
    let scoredAlone = summarize(follower.samples(), variant: .full, calibration: nil)
    XCTAssertEqual(summary.smoothnessRisk, scoredAlone.smoothnessRisk)
    XCTAssertEqual(summary.qualityScore, scoredAlone.qualityScore)
    XCTAssertEqual(summary.features, scoredAlone.features)
    XCTAssertEqual(summary.quality, scoredAlone.quality)
    XCTAssertLessThan(summary.smoothnessRisk, 1)
  }

  // MARK: - The calibration's centre point

  func testTheCalibrationCentrePointGivesAFirstReading() throws {
    var person = CalibrationPerson()
    person.noisePoints = 6
    let calibration = OcularCalibrationFitter.fit(
      samples: person.samples(field: GazeFollower.field), startedAt: person.start,
      field: GazeFollower.field, display: GazeFollower.display)
    XCTAssertTrue(calibration.metrics.passed)

    // 0.6 scored seconds at 60 Hz, less the samples either side of a step.
    let screen = try XCTUnwrap(calibration.calibratedCentreNoise)
    XCTAssertEqual(Double(screen.intervalCount), 35, accuracy: 2)
    // 6 pt of raw noise per axis, undone by the map (x was 0.8 of true, y
    // 1.15), as an angle at 40 cm.
    let density = GazeFollower.display.pointsPerMillimetre
    func degrees(_ points: Double) -> Double { atan(points / density / 1_000 / 0.4) * 180 / .pi }
    let expected = hypot(degrees(6 / person.rawScaleX), degrees(6 / person.rawScaleY))
    XCTAssertEqual(screen.positionRMSDegrees, expected, accuracy: expected * 0.4)
    XCTAssertGreaterThan(screen.velocityRMSDegreesPerSecond, 0)

    // The synthetic person's eye-in-head gaze has no noise at all.
    let eye = try XCTUnwrap(calibration.eyeInHeadCentreNoise)
    XCTAssertEqual(eye.positionRMSDegrees, 0, accuracy: 1e-9)

    // With fixation lost, the centre point alone sets the capture's floor.
    var follower = GazeFollower()
    follower.closedPhases = [.fixation]
    follower.rawScaleX = person.rawScaleX
    follower.rawScaleY = person.rawScaleY
    follower.rawOffsetX = person.rawOffsetX
    follower.rawOffsetY = person.rawOffsetY
    let record = try XCTUnwrap(analyze(follower.samples(), calibration: calibration))
    XCTAssertEqual(record.noiseFloor?.intervalCount, eye.intervalCount)
    XCTAssertEqual(record.calibratedGaze?.noiseFloor?.intervalCount, screen.intervalCount)
    XCTAssertEqual(
      try XCTUnwrap(record.calibratedGaze?.noiseFloor?.positionRMSDegrees), screen.positionRMSDegrees,
      accuracy: 1e-12)
  }

  func testTwoEstimatesPoolByTheIntervalsBehindThem() throws {
    let a = Analyzer.NoiseEstimate(positionRMSDegrees: 0.1, velocityRMSDegreesPerSecond: 3, intervalCount: 30)
    let b = Analyzer.NoiseEstimate(positionRMSDegrees: 0.3, velocityRMSDegreesPerSecond: 9, intervalCount: 90)
    let both = try XCTUnwrap(Analyzer.pooled(a, b))
    XCTAssertEqual(both.intervalCount, 120)
    XCTAssertEqual(both.positionRMSDegrees, ((30 * 0.01 + 90 * 0.09) / 120).squareRoot(), accuracy: 1e-12)
    XCTAssertEqual(both.velocityRMSDegreesPerSecond, ((30 * 9.0 + 90 * 81) / 120).squareRoot(), accuracy: 1e-12)
    XCTAssertEqual(Analyzer.pooled(a, nil), a)
    XCTAssertEqual(Analyzer.pooled(nil, b), b)
    XCTAssertNil(Analyzer.pooled(nil, nil))
  }

  func testACalibrationWithoutAScreenFitStillReadsTheEyes() {
    var person = CalibrationPerson()
    person.hasScreenGaze = false
    let calibration = OcularCalibrationFitter.fit(
      samples: person.samples(field: GazeFollower.field), startedAt: person.start,
      field: GazeFollower.field, display: GazeFollower.display)
    XCTAssertNil(calibration.map)
    XCTAssertNil(calibration.calibratedCentreNoise)
    XCTAssertNotNil(calibration.eyeInHeadCentreNoise)

    // A blink through the centre point leaves nothing to read.
    var blinked = CalibrationPerson()
    blinked.blinkPoints = [4]
    let lost = OcularCalibrationFitter.fit(
      samples: blinked.samples(field: GazeFollower.field), startedAt: blinked.start,
      field: GazeFollower.field, display: GazeFollower.display)
    XCTAssertNil(lost.eyeInHeadCentreNoise)
    XCTAssertNil(lost.calibratedCentreNoise)
  }

  // MARK: - Stored

  func testVersionsMovedAndOlderRecordsDecode() throws {
    XCTAssertEqual(OcularDetailedMetrics.currentVersion, 4)
    XCTAssertEqual(OcularCalibratedGazeMetrics.currentVersion, 2)

    var follower = GazeFollower()
    follower.noiseDegrees = 0.2
    let detailed = try XCTUnwrap(summarize(follower).detailed)
    XCTAssertEqual(detailed.version, 4)
    XCTAssertEqual(detailed.calibratedGaze?.version, 2)
    XCTAssertNotNil(detailed.noiseFloor)
    let data = try JSONEncoder().encode(detailed)
    XCTAssertEqual(try JSONDecoder().decode(OcularDetailedMetrics.self, from: data), detailed)

    // A version 2 record: no noise floor anywhere.
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    legacy["version"] = 2
    XCTAssertNotNil(legacy.removeValue(forKey: "noiseFloor"))
    var gaze = try XCTUnwrap(legacy["calibratedGaze"] as? [String: Any])
    gaze["version"] = 1
    XCTAssertNotNil(gaze.removeValue(forKey: "noiseFloor"))
    legacy["calibratedGaze"] = gaze
    let old = try JSONDecoder().decode(
      OcularDetailedMetrics.self, from: JSONSerialization.data(withJSONObject: legacy))
    XCTAssertEqual(old.version, 2)
    XCTAssertNil(old.noiseFloor)
    XCTAssertFalse(old.saccadeMeasuresDegraded)
    XCTAssertNil(old.calibratedGaze?.noiseFloor)
    XCTAssertEqual(old.calibratedGaze?.smoothnessRiskV2, detailed.calibratedGaze?.smoothnessRiskV2)
    XCTAssertEqual(old.fixation, detailed.fixation)

    // Telemetry saved before the noise fields existed.
    let telemetry = CaptureTelemetry(
      framesObserved: 1500, framesWithFace: 1490, trackingLosses: 0, medianRecoveryMilliseconds: nil,
      maxRecoveryMilliseconds: nil, medianLatencyMilliseconds: 9, p95LatencyMilliseconds: 14,
      multipleFaceFraction: 0, image: nil, verdict: .valid, displayIsKnownModel: true,
      eyeInHeadGazeNoise: detailed.noiseFloor, calibratedGazeNoise: detailed.calibratedGaze?.noiseFloor)
    let telemetryData = try JSONEncoder().encode(telemetry)
    XCTAssertEqual(try JSONDecoder().decode(CaptureTelemetry.self, from: telemetryData), telemetry)
    var oldTelemetry = try XCTUnwrap(JSONSerialization.jsonObject(with: telemetryData) as? [String: Any])
    XCTAssertNotNil(oldTelemetry.removeValue(forKey: "eyeInHeadGazeNoise"))
    XCTAssertNotNil(oldTelemetry.removeValue(forKey: "calibratedGazeNoise"))
    let decoded = try JSONDecoder().decode(
      CaptureTelemetry.self, from: JSONSerialization.data(withJSONObject: oldTelemetry))
    XCTAssertNil(decoded.eyeInHeadGazeNoise)
    XCTAssertNil(decoded.calibratedGazeNoise)
    XCTAssertEqual(decoded.framesObserved, 1500)
  }

  // MARK: - Helpers

  private func calibratedGaze(_ follower: GazeFollower) throws -> OcularCalibratedGazeMetrics {
    try XCTUnwrap(analyze(follower.samples(), calibration: follower.calibration)?.calibratedGaze)
  }

  private func analyze(_ samples: [OcularSample], calibration: OcularCalibration?) -> OcularDetailedMetrics? {
    OcularDetailedAnalyzer().analyze(
      samples: samples, variant: .full,
      blinkCount: OcularSignalAnalyzer.countBlinkEvents(samples), blinkRatePerMinute: nil,
      calibration: calibration)
  }

  private func summarize(_ follower: GazeFollower) -> GazeCaptureSummary {
    summarize(follower.samples(), variant: follower.variant, calibration: follower.calibration)
  }

  private func summarize(
    _ samples: [OcularSample], variant: OcularProtocolVariant, calibration: OcularCalibration?
  ) -> GazeCaptureSummary {
    OcularSignalAnalyzer().summarize(
      samples: samples, observedFrameCount: samples.count,
      liveQuality: CaptureQualitySnapshot(
        isSupported: true, hasCameraPermission: true, facePresent: true, centered: true,
        distanceAcceptable: true, lightingAcceptable: true, headStable: true,
        frameRate: 60, sampleCount: samples.count, dropoutRatio: 0, issues: []),
      variant: variant, calibration: calibration)
  }
}

/// The noise estimate's way from the analysis into the capture's telemetry,
/// through the tracking service. Samples are fed in: the simulator has no
/// TrueDepth camera.
@MainActor
final class NoiseFloorTelemetryTests: XCTestCase {
  func testTheNoiseEstimateIsStoredInTheCapturesTelemetry() throws {
    let service = FaceTrackingService()
    service.startEyeCalibration(field: GazeFollower.field, display: GazeFollower.display)
    var person = CalibrationPerson()
    person.start = try XCTUnwrap(service.eyeCalibrationStartedAt)
    person.noisePoints = 3
    for sample in person.samples(field: GazeFollower.field) { service.appendSample(sample) }
    XCTAssertEqual(service.finishEyeCalibration()?.metrics.passed, true)

    service.startOcularProtocol()
    var follower = GazeFollower()
    follower.noiseDegrees = 0.2
    follower.rawScaleX = person.rawScaleX
    follower.rawScaleY = person.rawScaleY
    follower.rawOffsetX = person.rawOffsetX
    follower.rawOffsetY = person.rawOffsetY
    for sample in follower.samples() { service.appendSample(sample) }
    let summary = service.stopOcularProtocol()

    let detailed = try XCTUnwrap(summary.detailed)
    let telemetry = try XCTUnwrap(summary.telemetry)
    let eye = try XCTUnwrap(telemetry.eyeInHeadGazeNoise)
    let screen = try XCTUnwrap(telemetry.calibratedGazeNoise)
    XCTAssertEqual(eye, detailed.noiseFloor)
    XCTAssertEqual(screen, detailed.calibratedGaze?.noiseFloor)
    // Fixation and the calibration's centre point, pooled.
    XCTAssertGreaterThan(screen.intervalCount, 200)
    XCTAssertGreaterThan(screen.positionRMSDegrees, 0.15)
    XCTAssertGreaterThanOrEqual(screen.saccadeVelocityThreshold, OcularDetailedAnalyzer.saccadeVelocityThreshold)

    // A capture with no eye task has no noise to report.
    XCTAssertNil(service.unusableSummary(issue: .unsupported).telemetry?.eyeInHeadGazeNoise)
  }
}
