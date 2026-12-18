import CoreGraphics
import XCTest

@testable import Sober

/// Pursuit and fixation on calibrated, head-free gaze, and `smoothnessRiskV2`
/// beside v1 (HANDOFF 2.6b), against synthetic followers whose gain, lag and
/// smoothness are known. Synthetic only: nothing here says how a real eye or
/// a real TrueDepth camera behaves.
final class CalibratedGazeMetricsTests: XCTestCase {
  // MARK: - The four followers the measures exist to tell apart

  func testAPerfectFollowerHasUnitGainNoLagAndNoRisk() throws {
    let gaze = try measured(GazeFollower())
    XCTAssertEqual(gaze.version, OcularCalibratedGazeMetrics.currentVersion)
    XCTAssertEqual(gaze.viewingDistanceMetres, 0.4, accuracy: 1e-12)
    for pursuit in [try XCTUnwrap(gaze.horizontalPursuit), try XCTUnwrap(gaze.verticalPursuit)] {
      XCTAssertEqual(try XCTUnwrap(pursuit.gain), 1, accuracy: 0.02)
      XCTAssertEqual(try XCTUnwrap(pursuit.lagMilliseconds), 0, accuracy: 5)
      XCTAssertEqual(try XCTUnwrap(pursuit.positionErrorRMSDegrees), 0, accuracy: 0.02)
      XCTAssertEqual(pursuit.catchUpSaccadeCount, 0)
      XCTAssertEqual(pursuit.catchUpSaccadesPerSecond, 0)
      XCTAssertEqual(pursuit.smoothPursuitFraction, 1)
      XCTAssertGreaterThan(pursuit.coverage, 0.95)
    }
    // The dot's travel, in degrees at 40 cm: a few degrees, not a correlation.
    XCTAssertEqual(try XCTUnwrap(gaze.horizontalPursuit?.targetSpreadDegrees), 2.1, accuracy: 0.2)
    XCTAssertEqual(try XCTUnwrap(gaze.verticalPursuit?.targetSpreadDegrees), 1.8, accuracy: 0.2)
    let fixation = try XCTUnwrap(gaze.fixation)
    XCTAssertEqual(try XCTUnwrap(fixation.bceaSquareDegrees), 0, accuracy: 1e-9)
    XCTAssertEqual(fixation.intrusiveSaccadeCount, 0)
    XCTAssertEqual(try XCTUnwrap(gaze.smoothnessRiskV2), 0, accuracy: 0.01)
  }

  func testASteadyLagIsPenalisedByV1AndNotByV2() throws {
    let perfect = summarize(GazeFollower())
    var follower = GazeFollower()
    follower.lag = 0.12
    let lagged = summarize(follower)
    XCTAssertTrue(perfect.quality.isUsable)
    XCTAssertTrue(lagged.quality.isUsable)

    // v1 reads the delay as worse following.
    XCTAssertGreaterThan(lagged.features.horizontalPursuitError, perfect.features.horizontalPursuitError + 0.01)
    XCTAssertGreaterThan(lagged.features.verticalPursuitError, perfect.features.verticalPursuitError + 0.01)
    XCTAssertGreaterThan(lagged.smoothnessRisk, perfect.smoothnessRisk + 0.005)

    // v2 measures the delay, takes it out, and finds the same smooth pursuit.
    let gaze = try XCTUnwrap(lagged.detailed?.calibratedGaze)
    for pursuit in [try XCTUnwrap(gaze.horizontalPursuit), try XCTUnwrap(gaze.verticalPursuit)] {
      XCTAssertEqual(try XCTUnwrap(pursuit.lagMilliseconds), 120, accuracy: 10)
      XCTAssertEqual(try XCTUnwrap(pursuit.gain), 1, accuracy: 0.05)
      XCTAssertEqual(try XCTUnwrap(pursuit.positionErrorRMSDegrees), 0, accuracy: 0.1)
      XCTAssertEqual(pursuit.catchUpSaccadeCount, 0)
      XCTAssertEqual(pursuit.smoothPursuitFraction, 1)
    }
    let perfectRisk = try XCTUnwrap(perfect.detailed?.calibratedGaze?.smoothnessRiskV2)
    XCTAssertEqual(try XCTUnwrap(gaze.smoothnessRiskV2), perfectRisk, accuracy: 0.03)
  }

  func testALowGainFollowerLooksPerfectToV1AndIsFlaggedByV2() throws {
    let perfect = summarize(GazeFollower())
    var follower = GazeFollower()
    follower.gain = 0.4
    let low = summarize(follower)

    // v1 is a correlation, and a correlation cannot see amplitude.
    XCTAssertEqual(low.features.horizontalPursuitError, perfect.features.horizontalPursuitError, accuracy: 1e-9)
    XCTAssertEqual(low.features.verticalPursuitError, perfect.features.verticalPursuitError, accuracy: 1e-9)
    XCTAssertEqual(low.smoothnessRisk, perfect.smoothnessRisk, accuracy: 1e-9)

    let gaze = try XCTUnwrap(low.detailed?.calibratedGaze)
    for pursuit in [try XCTUnwrap(gaze.horizontalPursuit), try XCTUnwrap(gaze.verticalPursuit)] {
      XCTAssertEqual(try XCTUnwrap(pursuit.gain), 0.4, accuracy: 0.03)
      XCTAssertEqual(try XCTUnwrap(pursuit.lagMilliseconds), 0, accuracy: 5)
      XCTAssertEqual(pursuit.smoothPursuitFraction, 0)
      let spread = try XCTUnwrap(pursuit.targetSpreadDegrees)
      XCTAssertEqual(try XCTUnwrap(pursuit.positionErrorRMSDegrees), 0.6 * spread, accuracy: 0.05)
    }
    let perfectRisk = try XCTUnwrap(perfect.detailed?.calibratedGaze?.smoothnessRiskV2)
    XCTAssertGreaterThan(try XCTUnwrap(gaze.smoothnessRiskV2), perfectRisk + 0.4)
  }

  func testStepwisePursuitHasAHighCatchUpRate() throws {
    let perfect = summarize(GazeFollower())
    var follower = GazeFollower()
    follower.stepInterval = 0.3
    let jerky = summarize(follower)
    let gaze = try XCTUnwrap(jerky.detailed?.calibratedGaze)
    for pursuit in [try XCTUnwrap(gaze.horizontalPursuit), try XCTUnwrap(gaze.verticalPursuit)] {
      XCTAssertGreaterThan(try XCTUnwrap(pursuit.catchUpSaccadesPerSecond), 2)
      XCTAssertLessThan(try XCTUnwrap(pursuit.smoothPursuitFraction), 0.2)
      // Between the steps the eye is still: with saccades removed there is
      // almost no pursuit left.
      XCTAssertLessThan(try XCTUnwrap(pursuit.gain), 0.3)
    }
    // The eye is never far from the dot, so the correlation v1 scores barely
    // moves; v2 does.
    XCTAssertLessThan(jerky.features.horizontalPursuitError, 0.1)
    let perfectRisk = try XCTUnwrap(perfect.detailed?.calibratedGaze?.smoothnessRiskV2)
    XCTAssertGreaterThan(try XCTUnwrap(gaze.smoothnessRiskV2), perfectRisk + 0.4)
  }

  func testSmallFrameNoiseDoesNotMakeAPerfectFollowerLookJerky() throws {
    // Up to a tenth of a degree a frame, the fixed 30 deg/s saccade threshold
    // holds. Above about 0.2 it starts reading noise as saccades, which is
    // what the measured noise floor (HANDOFF 2.6c) is for.
    for noise in [0.02, 0.05, 0.1] {
      var follower = GazeFollower()
      follower.noiseDegrees = noise
      let gaze = try measured(follower)
      for pursuit in [try XCTUnwrap(gaze.horizontalPursuit), try XCTUnwrap(gaze.verticalPursuit)] {
        XCTAssertEqual(try XCTUnwrap(pursuit.gain), 1, accuracy: 0.05, "noise \(noise)")
        XCTAssertEqual(pursuit.catchUpSaccadeCount, 0, "noise \(noise)")
        XCTAssertEqual(try XCTUnwrap(pursuit.positionErrorRMSDegrees), noise, accuracy: noise * 0.3)
        XCTAssertGreaterThan(try XCTUnwrap(pursuit.smoothPursuitFraction), 0.9, "noise \(noise)")
      }
      XCTAssertLessThan(try XCTUnwrap(gaze.smoothnessRiskV2), 0.05, "noise \(noise)")
    }
  }

  // MARK: - Fixation

  func testFixationSpreadIsInCalibratedDegrees() throws {
    var follower = GazeFollower()
    follower.fixationNoiseDegrees = 0.05
    let fixation = try XCTUnwrap(try measured(follower).fixation)
    // BCEA for 68% of a circular Gaussian: 2 pi k sigma^2.
    let expected = 2 * Double.pi * OcularDetailedAnalyzer.bceaK * 0.05 * 0.05
    XCTAssertEqual(try XCTUnwrap(fixation.bceaSquareDegrees), expected, accuracy: expected * 0.25)
    XCTAssertEqual(try XCTUnwrap(fixation.dispersionRMSDegrees), 0.05 * 2.0.squareRoot(), accuracy: 0.015)
    XCTAssertEqual(fixation.intrusiveSaccadeCount, 0)
    XCTAssertGreaterThan(fixation.coverage, 0.95)
  }

  func testSaccadesDuringFixationAreCountedPerSecond() throws {
    var follower = GazeFollower()
    follower.fixationJerks = [0.8, 1.9]
    let gaze = try measured(follower)
    let fixation = try XCTUnwrap(gaze.fixation)
    // Each jerk is a jump of 1.5 degrees away and a jump back.
    XCTAssertEqual(fixation.intrusiveSaccadeCount, 4)
    XCTAssertEqual(
      try XCTUnwrap(fixation.intrusiveSaccadesPerSecond), 4 / OcularProtocolSchedule.fixationDuration,
      accuracy: 0.1)
    XCTAssertGreaterThan(try XCTUnwrap(gaze.smoothnessRiskV2), 0.05)
  }

  // MARK: - Head-free, calibrated

  func testFollowingWithTheHeadStillMeasures() throws {
    // The head swings fast through side-to-side pursuit. Eye-in-head samples
    // are labelled `headMoved` and that phase is lost to the older measures;
    // the gaze on the screen is still on the dot.
    var follower = GazeFollower()
    follower.headSwings = true
    let detailed = try XCTUnwrap(summarize(follower).detailed)
    XCTAssertGreaterThan(detailed.validity.headMoved, 0.15)
    XCTAssertLessThan(try XCTUnwrap(detailed.coverage.horizontalPursuit), 0.6)
    let pursuit = try XCTUnwrap(detailed.calibratedGaze?.horizontalPursuit)
    XCTAssertGreaterThan(pursuit.coverage, 0.95)
    XCTAssertEqual(try XCTUnwrap(pursuit.gain), 1, accuracy: 0.02)
    XCTAssertEqual(pursuit.smoothPursuitFraction, 1)
  }

  func testAFittedCalibrationRemovesThePersonsOffsetAndScale() throws {
    // Raw screen gaze is off by a known offset and scale, during calibration
    // and during the protocol. Fitted on the first, the measures on the
    // second come out as if it were not.
    let person = CalibrationPerson()
    let calibration = OcularCalibrationFitter.fit(
      samples: person.samples(field: GazeFollower.field), startedAt: person.start,
      field: GazeFollower.field, display: GazeFollower.display)
    XCTAssertTrue(calibration.metrics.passed)
    XCTAssertEqual(calibration.pointsPerMillimetre, GazeFollower.display.pointsPerMillimetre)

    var follower = GazeFollower()
    follower.rawScaleX = person.rawScaleX
    follower.rawScaleY = person.rawScaleY
    follower.rawOffsetX = person.rawOffsetX
    follower.rawOffsetY = person.rawOffsetY
    let fitted = try XCTUnwrap(analyze(follower.samples(), calibration: calibration)?.calibratedGaze)
    XCTAssertEqual(try XCTUnwrap(fitted.horizontalPursuit?.gain), 1, accuracy: 0.02)
    XCTAssertEqual(try XCTUnwrap(fitted.verticalPursuit?.gain), 1, accuracy: 0.02)
    XCTAssertEqual(try XCTUnwrap(fitted.horizontalPursuit?.positionErrorRMSDegrees), 0, accuracy: 0.02)

    // The same gaze read without the fit: 0.8 of the travel side to side.
    let unfitted = try XCTUnwrap(analyze(follower.samples(), calibration: follower.calibration)?.calibratedGaze)
    XCTAssertEqual(try XCTUnwrap(unfitted.horizontalPursuit?.gain), person.rawScaleX, accuracy: 0.03)
    XCTAssertEqual(try XCTUnwrap(unfitted.verticalPursuit?.gain), person.rawScaleY, accuracy: 0.03)
  }

  func testAnglesFollowTheViewingDistance() throws {
    var near = GazeFollower()
    near.distance = 0.3
    var far = GazeFollower()
    far.distance = 0.6
    let nearSpread = try XCTUnwrap(try measured(near).horizontalPursuit?.targetSpreadDegrees)
    let farSpread = try XCTUnwrap(try measured(far).horizontalPursuit?.targetSpreadDegrees)
    // The same dot is half the angle from twice as far, and gain does not care.
    XCTAssertEqual(nearSpread / farSpread, 2, accuracy: 0.02)
    XCTAssertEqual(try XCTUnwrap(try measured(far).horizontalPursuit?.gain), 1, accuracy: 0.02)
  }

  // MARK: - Never a guess

  func testWithoutACalibrationThatPassedNothingIsMeasured() throws {
    let follower = GazeFollower()
    let samples = follower.samples()
    XCTAssertNil(analyze(samples, calibration: nil)?.calibratedGaze)

    var failed = follower.calibration
    failed.metrics.passed = false
    XCTAssertNil(analyze(samples, calibration: failed)?.calibratedGaze)

    var noMap = follower.calibration
    noMap.map = nil
    XCTAssertNil(analyze(samples, calibration: noMap)?.calibratedGaze)

    var noField = follower.calibration
    noField.field = nil
    XCTAssertNil(analyze(samples, calibration: noField)?.calibratedGaze)

    var noDensity = follower.calibration
    noDensity.pointsPerMillimetre = nil
    XCTAssertNil(analyze(samples, calibration: noDensity)?.calibratedGaze)

    var brokenDensity = follower.calibration
    brokenDensity.pointsPerMillimetre = .nan
    XCTAssertNil(analyze(samples, calibration: brokenDensity)?.calibratedGaze)

    // A capture with no screen gaze at all (no camera pose, no display).
    var blind = follower
    blind.hasScreenGaze = false
    let record = try XCTUnwrap(analyze(blind.samples(), calibration: follower.calibration))
    XCTAssertNil(record.calibratedGaze)
    // The eye-in-head measures do not depend on any of it.
    XCTAssertNotNil(record.horizontalPursuit)
  }

  func testAMissingPhaseLeavesV2Unmeasured() throws {
    // Lids closed through the whole up-and-down phase.
    var follower = GazeFollower()
    follower.closedPhases = [.verticalPursuit]
    let gaze = try measured(follower)
    XCTAssertNotNil(gaze.horizontalPursuit)
    XCTAssertNil(gaze.verticalPursuit)
    XCTAssertNil(gaze.smoothnessRiskV2)

    // Gaze rays that never met the screen during fixation.
    var away = GazeFollower()
    away.noIntersectionPhases = [.fixation]
    let lost = try measured(away)
    XCTAssertNil(lost.fixation)
    XCTAssertNil(lost.smoothnessRiskV2)
  }

  func testSomeoneWhoNeverFollowsScoresHighNotUnmeasured() throws {
    var follower = GazeFollower()
    follower.gain = 0
    let gaze = try measured(follower)
    for pursuit in [try XCTUnwrap(gaze.horizontalPursuit), try XCTUnwrap(gaze.verticalPursuit)] {
      XCTAssertNil(pursuit.lagMilliseconds)
      XCTAssertEqual(try XCTUnwrap(pursuit.gain), 0, accuracy: 0.01)
      XCTAssertEqual(pursuit.smoothPursuitFraction, 0)
      XCTAssertEqual(
        try XCTUnwrap(pursuit.positionErrorRMSDegrees), try XCTUnwrap(pursuit.targetSpreadDegrees),
        accuracy: 0.05)
    }
    XCTAssertGreaterThan(try XCTUnwrap(gaze.smoothnessRiskV2), 0.55)
  }

  func testReducedMotionV2IsFixationAloneAndNoCameraHasNone() throws {
    var follower = GazeFollower()
    follower.variant = .reducedMotion
    follower.fixationJerks = [1.2]
    let gaze = try measured(follower)
    XCTAssertNil(gaze.horizontalPursuit)
    XCTAssertNil(gaze.verticalPursuit)
    XCTAssertEqual(
      gaze.smoothnessRiskV2,
      OcularSmoothnessRiskV2.fixationRisk(gaze.fixation))
    XCTAssertGreaterThan(try XCTUnwrap(gaze.smoothnessRiskV2), 0)

    XCTAssertNil(OcularDetailedAnalyzer().calibratedGazeMetrics(
      samples: GazeFollower().samples(), labels: [], variant: .noCamera,
      calibration: GazeFollower().calibration))
  }

  // MARK: - Shadow mode

  func testV2NeverReachesTheScore() {
    let follower = GazeFollower()
    var jerky = follower
    jerky.stepInterval = 0.3
    for person in [follower, jerky] {
      let samples = person.samples()
      let without = summarize(samples, variant: person.variant, calibration: nil)
      let with = summarize(samples, variant: person.variant, calibration: person.calibration)
      XCTAssertNil(without.detailed?.calibratedGaze)
      XCTAssertNotNil(with.detailed?.calibratedGaze?.smoothnessRiskV2)
      XCTAssertEqual(with.smoothnessRisk, without.smoothnessRisk)
      XCTAssertEqual(with.qualityScore, without.qualityScore)
      XCTAssertEqual(with.features, without.features)
      XCTAssertEqual(with.quality, without.quality)
      // Every measure that existed before is unchanged by the new block.
      var stripped = with.detailed
      stripped?.calibratedGaze = nil
      stripped?.calibration = nil
      XCTAssertEqual(stripped?.fixation, without.detailed?.fixation)
      XCTAssertEqual(stripped?.saccades, without.detailed?.saccades)
      XCTAssertEqual(stripped?.screenGaze, without.detailed?.screenGaze)
      XCTAssertEqual(stripped?.horizontalPursuit?.lagMilliseconds, without.detailed?.horizontalPursuit?.lagMilliseconds)
    }
  }

  func testTheWeightsAreWholeAndTheRiskStaysInRange() {
    let risk = OcularSmoothnessRiskV2.self
    XCTAssertEqual(risk.fixationWeight + risk.horizontalPursuitWeight + risk.verticalPursuitWeight, 1, accuracy: 1e-12)
    XCTAssertEqual(risk.bceaShare + risk.intrusionShare, 1, accuracy: 1e-12)
    XCTAssertEqual(
      risk.gainShare + risk.smoothPursuitShare + risk.catchUpShare + risk.positionErrorShare, 1, accuracy: 1e-12)

    let worstFixation = OcularCalibratedFixationMetrics(
      coverage: 1, bceaSquareDegrees: 500, dispersionRMSDegrees: 9, intrusiveSaccadeCount: 99,
      intrusiveSaccadesPerSecond: 33)
    let worstPursuit = OcularCalibratedPursuitMetrics(
      coverage: 1, gain: -4, lagMilliseconds: nil, positionErrorRMSDegrees: 40, targetSpreadDegrees: 2,
      catchUpSaccadeCount: 99, catchUpSaccadesPerSecond: 20, smoothPursuitFraction: 0)
    XCTAssertEqual(
      risk.risk(variant: .full, fixation: worstFixation, horizontal: worstPursuit, vertical: worstPursuit), 1)

    // Any one measure missing leaves the whole unmeasured.
    var noGain = worstPursuit
    noGain.gain = nil
    XCTAssertNil(risk.risk(variant: .full, fixation: worstFixation, horizontal: noGain, vertical: worstPursuit))
    var noRate = worstFixation
    noRate.intrusiveSaccadesPerSecond = nil
    XCTAssertNil(risk.risk(variant: .full, fixation: noRate, horizontal: worstPursuit, vertical: worstPursuit))
    var notFinite = worstPursuit
    notFinite.positionErrorRMSDegrees = .nan
    XCTAssertNil(risk.pursuitRisk(notFinite))
    XCTAssertNil(risk.risk(variant: .noCamera, fixation: worstFixation, horizontal: worstPursuit, vertical: worstPursuit))
  }

  // MARK: - Stored and exported

  func testV2PersistsIsExportedAndOlderRecordsDecodeWithout() throws {
    var follower = GazeFollower()
    follower.stepInterval = 0.3
    let summary = summarize(follower)
    let detailed = try XCTUnwrap(summary.detailed)
    let gaze = try XCTUnwrap(detailed.calibratedGaze)
    XCTAssertNotNil(gaze.smoothnessRiskV2)

    let data = try JSONEncoder().encode(detailed)
    XCTAssertEqual(try JSONDecoder().decode(OcularDetailedMetrics.self, from: data), detailed)

    // v1 and v2 travel together in the research export.
    let export = try researchExport(summary)
    let text = try XCTUnwrap(String(data: export, encoding: .utf8))
    XCTAssertTrue(text.contains("\"smoothnessRiskV2\""))
    XCTAssertTrue(text.contains("\"smoothnessRisk\""))
    let decoded = try JSONDecoder().decode(ResearchSessionExportPayload.self, from: export)
    XCTAssertEqual(decoded.sessions.first?.ocularSummary?.detailed?.calibratedGaze, gaze)
    XCTAssertEqual(decoded.sessions.first?.ocularSummary?.smoothnessRisk, summary.smoothnessRisk)

    // A record saved before the block existed.
    var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertNotNil(legacy.removeValue(forKey: "calibratedGaze"))
    let old = try JSONDecoder().decode(
      OcularDetailedMetrics.self, from: JSONSerialization.data(withJSONObject: legacy))
    XCTAssertNil(old.calibratedGaze)
    XCTAssertEqual(old.horizontalPursuit, detailed.horizontalPursuit)
    XCTAssertEqual(old.calibration, detailed.calibration)
  }

  // MARK: - Randomised

  func testRandomFollowersNeverProduceAValueOutOfRange() throws {
    var random = FollowerRandom(seed: 20261120)
    for run in 0..<40 {
      var follower = GazeFollower()
      follower.variant = random.uniform() < 0.25 ? .reducedMotion : .full
      follower.rate = random.uniform() < 0.3 ? 30 : 60
      follower.gain = random.uniform() * 1.6
      follower.lag = random.uniform() * 0.3
      follower.stepInterval = random.uniform() < 0.3 ? 0.1 + random.uniform() * 0.5 : nil
      follower.noiseDegrees = random.uniform() < 0.5 ? random.uniform() * 0.6 : 0
      follower.distance = 0.25 + random.uniform() * 0.5
      follower.dropProbability = random.uniform() < 0.4 ? random.uniform() * 0.5 : 0
      follower.seed = UInt64(run + 1)
      if random.uniform() < 0.2 { follower.closedPhases = [.horizontalPursuit] }
      if random.uniform() < 0.2 { follower.noIntersectionPhases = [.verticalPursuit] }

      let record = analyze(follower.samples(), variant: follower.variant, calibration: follower.calibration)
      guard let gaze = record?.calibratedGaze else { continue }
      XCTAssertGreaterThan(gaze.viewingDistanceMetres, 0, "run \(run)")
      if let risk = gaze.smoothnessRiskV2 {
        XCTAssertTrue((0...1).contains(risk), "run \(run): \(risk)")
      }
      if follower.variant == .reducedMotion {
        XCTAssertNil(gaze.horizontalPursuit, "run \(run)")
        XCTAssertNil(gaze.verticalPursuit, "run \(run)")
      }
      if let fixation = gaze.fixation {
        XCTAssertTrue((0...1).contains(fixation.coverage), "run \(run)")
        for value in [fixation.bceaSquareDegrees, fixation.dispersionRMSDegrees, fixation.intrusiveSaccadesPerSecond] {
          if let value { XCTAssertTrue(value.isFinite && value >= 0, "run \(run): \(value)") }
        }
      }
      for pursuit in [gaze.horizontalPursuit, gaze.verticalPursuit].compactMap({ $0 }) {
        XCTAssertTrue((0...1).contains(pursuit.coverage), "run \(run)")
        if let fraction = pursuit.smoothPursuitFraction {
          XCTAssertTrue((0...1).contains(fraction), "run \(run): \(fraction)")
        }
        if let lag = pursuit.lagMilliseconds {
          XCTAssertTrue((-200.0...500.0).contains(lag), "run \(run): \(lag)")
        }
        for value in [pursuit.positionErrorRMSDegrees, pursuit.targetSpreadDegrees, pursuit.catchUpSaccadesPerSecond] {
          if let value { XCTAssertTrue(value.isFinite && value >= 0, "run \(run): \(value)") }
        }
        if let gain = pursuit.gain { XCTAssertTrue(gain.isFinite, "run \(run)") }
      }
    }
  }

  // MARK: - Helpers

  private func measured(_ follower: GazeFollower) throws -> OcularCalibratedGazeMetrics {
    try XCTUnwrap(
      analyze(follower.samples(), variant: follower.variant, calibration: follower.calibration)?.calibratedGaze)
  }

  private func analyze(
    _ samples: [OcularSample], variant: OcularProtocolVariant = .full, calibration: OcularCalibration?
  ) -> OcularDetailedMetrics? {
    OcularDetailedAnalyzer().analyze(
      samples: samples, variant: variant,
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

  /// The research JSON export holding one session with this capture.
  private func researchExport(_ summary: GazeCaptureSummary) throws -> Data {
    let startedAt = Date(timeIntervalSince1970: 1_700_000_000)
    let envelope = ResearchSessionEnvelope(
      participantID: .init(rawValue: "participant_test"),
      startedAt: startedAt,
      completedAt: startedAt.addingTimeInterval(45),
      metadata: ResearchSessionMetadata(
        device: ResearchDeviceMetadata(
          platform: "iOS", deviceModel: "iPhone", systemName: "iOS", systemVersion: "17.0",
          localeIdentifier: "en_US"),
        app: ResearchAppMetadata(bundleIdentifier: "com.soberprototype.tests", version: "0.2.0", build: "2"),
        protocolMetadata: ResearchProtocolMetadata(name: "Sober Research Battery", version: "0.2")),
      context: ResearchSessionContext(
        sessionKind: .soberBaseline, soberAtStartAttested: true, reportedAlcoholUse: false,
        reportedCannabisUse: false, sleepHours: 8, visionCorrection: .none, ambientLighting: .moderate),
      metrics: ResearchScreeningMetrics(
        reactionTimeMilliseconds: 300, reactionMisses: 0, trackingError: 0.18, timeEstimateError: 0.08,
        gazeSmoothness: summary.smoothnessRisk, qualityScore: summary.qualityScore, completedAllTasks: true),
      ocularSummary: summary
    )
    return try JSONEncoder().encode(
      ResearchSessionExportPayload(exportedAt: Date(timeIntervalSince1970: 120), sessions: [envelope]))
  }
}

// MARK: - Synthetic follower

/// Someone doing the 25-second protocol whose gaze is known exactly: where
/// they look on the stimulus field drives both the eye-in-head vectors v1
/// scores and the screen gaze v2 measures.
struct GazeFollower {
  /// The same field and display the calibration tests use.
  static let field = CGRect(x: 20, y: 260, width: 353, height: 330)
  static let display = DisplayGeometry(nativePixelWidth: 1179, nativePixelHeight: 2556, nativeScale: 3)!

  var variant: OcularProtocolVariant = .full
  var rate = 60.0
  /// Share of the dot's travel from the centre the eyes make in pursuit.
  var gain = 1.0
  /// Seconds the eyes trail the dot in pursuit.
  var lag = 0.0
  /// When set, the eyes hold still and jump to the dot this often in pursuit.
  var stepInterval: Double?
  /// Gaussian noise on where the eyes point, degrees per axis, every phase.
  var noiseDegrees = 0.0
  /// The same during fixation only.
  var fixationNoiseDegrees = 0.0
  /// Times in fixation of a 1.5 degree jump away, held 0.2 s, and back.
  var fixationJerks: [Double] = []
  var distance = 0.4
  /// Raw screen gaze is the true point scaled and offset, in points.
  var rawScaleX = 1.0
  var rawScaleY = 1.0
  var rawOffsetX = 0.0
  var rawOffsetY = 0.0
  var hasScreenGaze = true
  /// The head swings fast through side-to-side pursuit.
  var headSwings = false
  /// Phases spent with the lids closed.
  var closedPhases: Set<OcularPhase> = []
  /// Phases in which the gaze rays never met the screen plane.
  var noIntersectionPhases: Set<OcularPhase> = []
  /// Chance that any one frame is missing.
  var dropProbability = 0.0
  var seed: UInt64 = 1

  private static let eyeScaleX = -0.25
  private static let eyeScaleY = 0.25

  /// A calibration that met its bar and maps raw gaze to itself.
  var calibration: OcularCalibration {
    OcularCalibration(
      metrics: OcularCalibrationMetrics(
        pointsScheduled: 5, pointsUsed: 5, residualRMSDegrees: 0.2, viewingDistanceMetres: distance,
        rejectedSampleFraction: 0, passed: true),
      map: ScreenAffineMap(xx: 1, xy: 0, x0: 0, yx: 0, yy: 1, y0: 0),
      eyeInHeadPoints: [],
      field: Self.field,
      pointsPerMillimetre: Self.display.pointsPerMillimetre)
  }

  private func phaseStart(_ phase: OcularPhase) -> Double {
    let schedule = OcularProtocolSchedule.self
    switch phase {
    case .calibration, .fixation: return 0
    case .horizontalPursuit: return schedule.fixationDuration
    case .verticalPursuit: return schedule.fixationDuration + schedule.horizontalDuration
    case .saccades:
      return variant == .full
        ? schedule.fixationDuration + schedule.horizontalDuration + schedule.verticalDuration
        : schedule.fixationDuration
    }
  }

  /// Where the eyes point at `time`, in units of the field.
  private func look(at time: Double) -> (x: Double, y: Double) {
    let target = OcularProtocolSchedule.target(at: time, variant: variant)
    switch target.phase {
    case .calibration:
      return (0.5, 0.5)
    case .fixation:
      let jerked = fixationJerks.contains { time >= $0 && time < $0 + 0.2 }
      return (0.5 + (jerked ? fieldUnits(degrees: 1.5, horizontal: true) : 0), 0.5)
    case .saccades:
      // Eyes land 0.2 s after each jump, as eyes do.
      let seen = OcularProtocolSchedule.target(at: time - 0.2, variant: variant)
      return (seen.x, seen.y)
    case .horizontalPursuit, .verticalPursuit:
      let start = phaseStart(target.phase)
      var seenAt = max(time - lag, start)
      if let stepInterval {
        seenAt = start + ((seenAt - start) / stepInterval).rounded(.down) * stepInterval
      }
      let seen = OcularProtocolSchedule.target(at: seenAt, variant: variant)
      return (0.5 + gain * (seen.x - 0.5), 0.5 + gain * (seen.y - 0.5))
    }
  }

  private func fieldUnits(degrees: Double, horizontal: Bool) -> Double {
    let points = tan(degrees * .pi / 180) * distance * 1_000 * Self.display.pointsPerMillimetre
    return points / Double(horizontal ? Self.field.width : Self.field.height)
  }

  func samples() -> [OcularSample] {
    var random = FollowerRandom(seed: seed)
    var result: [OcularSample] = []
    let duration = OcularProtocolSchedule.totalDuration(for: variant)
    for frame in 0..<Int((duration * rate).rounded()) {
      let time = (Double(frame) + 0.5) / rate
      let target = OcularProtocolSchedule.target(at: time, variant: variant)
      var point = look(at: time)
      let sigma = noiseDegrees + (target.phase == .fixation ? fixationNoiseDegrees : 0)
      if sigma > 0 {
        point.x += random.gaussian() * fieldUnits(degrees: sigma, horizontal: true)
        point.y += random.gaussian() * fieldUnits(degrees: sigma, horizontal: false)
      }
      if dropProbability > 0, random.uniform() < dropProbability { continue }

      var head = (x: 0.0, y: 0.0, z: 1.0)
      if headSwings, target.phase == .horizontalPursuit {
        let angle = 0.12 * sin(2 * .pi * 1.5 * time)
        head = (sin(angle), 0, cos(angle))
      }
      let lid = closedPhases.contains(target.phase) ? 0.9 : 0.05
      let gx = Self.eyeScaleX * (point.x - 0.5)
      let gy = Self.eyeScaleY * (point.y - 0.5)
      var sample = OcularSample(
        timestamp: 200 + time, phase: target.phase, targetX: target.x, targetY: target.y,
        leftGazeX: gx + 0.01, leftGazeY: gy, rightGazeX: gx - 0.01, rightGazeY: gy,
        headX: head.x, headY: head.y, headZ: head.z, blinkLeft: lid, blinkRight: lid)
      if hasScreenGaze {
        let x = (Double(Self.field.minX) + point.x * Double(Self.field.width)) * rawScaleX + rawOffsetX
        let y = (Double(Self.field.minY) + point.y * Double(Self.field.height)) * rawScaleY + rawOffsetY
        let gaze = ScreenGazePoint(
          x: x, y: y,
          validity: noIntersectionPhases.contains(target.phase) ? .noIntersection : .onScreen,
          distanceMetres: distance)
        sample.setScreenGaze(ScreenGaze(left: gaze, right: gaze, combined: gaze))
      }
      result.append(sample)
    }
    return result
  }
}

/// Deterministic, so a failing run can be replayed.
struct FollowerRandom {
  private var state: UInt64

  init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1 }

  mutating func uniform() -> Double {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Double(state >> 11) / Double(1 << 53)
  }

  mutating func gaussian() -> Double {
    let u = max(uniform(), 1e-12)
    return (-2 * log(u)).squareRoot() * cos(2 * .pi * uniform())
  }
}
