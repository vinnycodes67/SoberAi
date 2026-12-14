import Foundation

/// What a single eye-task sample is good for. Assigned per sample before any
/// detailed measure is computed; only `valid` samples feed those measures.
enum OcularSampleValidity: String, Codable, CaseIterable, Sendable {
  case valid
  /// Measured, but implausible or next to a blink: not trusted for timing.
  case lowConfidence
  /// Blink blendshapes say the lids were closed. Missing blendshapes never
  /// produce this label: no telemetry is not evidence of a closed eye.
  case eyesClosed
  /// The head turned fast enough that eye-in-head angles stop following the
  /// target (the eyes counter-rotate against the head).
  case headMoved
  /// ARKit returned no usable eye vector (non-finite or zero).
  case missing
}

/// Richer eye-task measures, recorded on every capture so they can be judged
/// against real sessions later. Nothing here is scored: `smoothnessRisk` and
/// `isUsable` are computed exactly as before, and baselines never read this.
///
/// These are engineering measures of what ARKit's eye vectors did, not
/// clinical ones. Angles come from ARKit's eye-in-head forward vectors, whose
/// x and y components are read as radians (small-angle approximation) and
/// reported in approximate degrees.
///
/// Every phase measure carries the share of its scheduled time covered by
/// valid samples. A phase below `OcularDetailedAnalyzer.minimumPhaseCoverage`
/// is nil rather than zero, so an absent measurement can never read as a
/// perfect or terrible one.
struct OcularDetailedMetrics: Codable, Equatable, Sendable {
  /// 4: screen gaze is mirrored left to right
  /// (`ScreenGazeGeometry.frontCameraSpaceIsMirrored`), so `screenGaze`'s
  /// side-to-side correlation changes sign and its on-screen share can change.
  /// Calibrated measures are unchanged: the calibration map absorbs a mirror.
  ///
  /// 3: saccades are cut at the capture's own threshold, `max(30 deg/s,
  /// noiseVelocityMultiplier x measured noise velocity)`, recorded in
  /// `noiseFloor`. Versions 1 and 2 always used 30 deg/s, so every saccade
  /// count and everything built on one can differ on a noisy capture.
  ///
  /// 2: pursuit gain takes its gaze-to-screen scale from follow-the-dot
  /// calibration when that passed its quality bar, and from the saccade phase
  /// only otherwise (`OcularPursuitMetrics.gainScaleSource` says which).
  /// Version 1 always used the saccade phase.
  static let currentVersion = 4

  /// Bumped whenever a definition or threshold changes, so values recorded
  /// under different rules are never pooled.
  var version: Int
  var validity: OcularValidityFractions
  var coverage: OcularPhaseCoverage
  var fixation: OcularFixationMetrics?
  var horizontalPursuit: OcularPursuitMetrics?
  var verticalPursuit: OcularPursuitMetrics?
  var saccades: OcularSaccadeMetrics?
  /// Saccades detected anywhere in the protocol's valid samples.
  var gazeTransitionCount: Int?
  var gazeTransitionsPerMinute: Double?
  var binocular: OcularBinocularMetrics?
  /// Same events and threshold as `OcularSignalFeatures.blinkRatePerMinute`.
  /// Nil when no sample carried blink telemetry.
  var blinkCount: Int?
  var blinkRatePerMinute: Double?
  /// Head-free gaze on the screen. The one part of this record not built on
  /// eye-in-head angles; nothing reads it yet. Nil for captures recorded
  /// before it existed and for samples that never had a camera pose. Adding
  /// it changed no other field.
  var screenGaze: OcularScreenGazeMetrics? = nil
  /// Quality of the follow-the-dot calibration run before this capture. Nil
  /// for captures recorded before calibration existed or started without one.
  var calibration: OcularCalibrationMetrics? = nil
  /// Pursuit and fixation measured again on calibrated, head-free gaze in
  /// degrees, with `smoothnessRiskV2`. Recorded only. Nil unless calibration
  /// met its quality bar, and for captures recorded before it existed.
  var calibratedGaze: OcularCalibratedGazeMetrics? = nil
  /// Measured noise of the eye-in-head gaze the measures above are built on,
  /// and the saccade threshold it set. Nil for versions 1 and 2, and when the
  /// capture had too little steady gaze to estimate it (the threshold is then
  /// the fixed 30 deg/s).
  var noiseFloor: OcularNoiseFloor? = nil
  #if INTERNAL_BUILD
  /// Lateral hold (exploratory). Internal builds only, behind a Research
  /// toggle that is off by default; never scored. A public build has no such
  /// field and ignores the key in a record that carries it.
  var lateralHold: OcularLateralHoldMetrics? = nil
  #endif

  /// The capture's noise is too high to resolve sub-degree saccades, so the
  /// saccade measures in this record are not to be trusted. Detailed measures
  /// only: the capture's verdict, `isUsable` and the score do not read this.
  var saccadeMeasuresDegraded: Bool { noiseFloor?.resolvesSubDegreeSaccades == false }
}

/// How noisy one capture's gaze was while the target held still, estimated
/// from the fixation phase and the calibration's centre point, and what that
/// lets the saccade detector see (HANDOFF 2.6c). Derived numbers only.
///
/// It cannot tell camera noise from an eye that is itself unsteady: both
/// raise it.
struct OcularNoiseFloor: Codable, Equatable, Sendable {
  /// Frame-to-frame position noise, both axes together, degrees RMS.
  var positionRMSDegrees: Double
  /// RMS speed of the filtered gaze signal the saccade detector thresholds.
  var velocityRMSDegreesPerSecond: Double
  /// Steady intervals the estimate came from.
  var intervalCount: Int
  /// `max(30, OcularDetailedAnalyzer.noiseVelocityMultiplier x velocity
  /// noise)`: the I-VT threshold this capture's saccades were cut with.
  var saccadeVelocityThreshold: Double
  /// That threshold times one frame, and never under the minimum amplitude:
  /// a smaller eye movement cannot cross the threshold.
  var smallestResolvableSaccadeDegrees: Double
  /// False when the smallest resolvable saccade is over
  /// `OcularDetailedAnalyzer.largestSaccadeStillResolved` degrees.
  var resolvesSubDegreeSaccades: Bool
}

/// Engineering measures on calibrated, head-free gaze (HANDOFF 2.6b).
///
/// Gaze here is where the eyes' rays met the screen (`ScreenGazeGeometry`),
/// passed through the capture's follow-the-dot calibration map and turned
/// into degrees of visual angle at the capture's median viewing distance.
/// The dot's position goes through the same conversion, so gain and position
/// error are in real units rather than a correlation.
///
/// Shadow mode: nothing here feeds `smoothnessRisk`, `ScreeningEngine` or a
/// baseline. Every measure is nil rather than a guess when its phase had too
/// little usable gaze.
struct OcularCalibratedGazeMetrics: Codable, Equatable, Sendable {
  /// Bumped when a definition or threshold in this block changes.
  /// 2: saccades are cut at the capture's own noise-set threshold
  /// (`noiseFloor`), and `smoothnessRiskV2` is nil when that noise is too
  /// high to resolve sub-degree saccades. Version 1 always used 30 deg/s.
  static let currentVersion = 2

  var version: Int
  /// Protocol samples with usable calibrated gaze.
  var sampleCount: Int
  /// The distance every angle in this block was computed at.
  var viewingDistanceMetres: Double
  var fixation: OcularCalibratedFixationMetrics?
  var horizontalPursuit: OcularCalibratedPursuitMetrics?
  var verticalPursuit: OcularCalibratedPursuitMetrics?
  /// 0 to 1, higher is less smooth. Recorded beside `smoothnessRisk` (v1) and
  /// never scored; its weights are engineering guesses
  /// (`OcularSmoothnessRiskV2`). Nil when any measure it needs is missing,
  /// and when `noiseFloor` says sub-degree saccades cannot be resolved.
  var smoothnessRiskV2: Double?
  /// Measured noise of the calibrated gaze this block is built on.
  var noiseFloor: OcularNoiseFloor? = nil
}

struct OcularCalibratedFixationMetrics: Codable, Equatable, Sendable {
  /// Usable-gaze time over the phase's scheduled time.
  var coverage: Double
  /// Bivariate contour ellipse area holding 68% of gaze points, square degrees.
  var bceaSquareDegrees: Double?
  /// Root-mean-square distance of gaze from its mean, degrees.
  var dispersionRMSDegrees: Double?
  /// Saccades while the target held still.
  var intrusiveSaccadeCount: Int
  var intrusiveSaccadesPerSecond: Double?
}

struct OcularCalibratedPursuitMetrics: Codable, Equatable, Sendable {
  var coverage: Double
  /// Eye velocity over target velocity along the pursuit axis, saccades
  /// removed, with the target shifted by `lagMilliseconds`. 1 keeps up.
  var gain: Double?
  /// Delay that best aligns gaze with the target, by cross-correlation.
  /// Positive means the eyes trail the target.
  var lagMilliseconds: Double?
  /// RMS distance between gaze and the lag-shifted target along the pursuit
  /// axis, degrees. Saccades are left in: they are how the eye gets back.
  var positionErrorRMSDegrees: Double?
  /// Standard deviation of the target along the pursuit axis, degrees: what
  /// the position error of someone who never followed would be.
  var targetSpreadDegrees: Double?
  var catchUpSaccadeCount: Int
  var catchUpSaccadesPerSecond: Double?
  /// Share of judged time spent moving with the target and not in a saccade.
  var smoothPursuitFraction: Double?
}

/// How well the follow-the-dot calibration fitted (`OcularCalibrationFitter`).
/// Derived numbers only: the calibration's samples are discarded once fitted.
struct OcularCalibrationMetrics: Codable, Equatable, Sendable {
  /// Shown, in quiet grey, when calibration did not pass. The capture still
  /// counts; it is marked degraded.
  static let degradedGuidance = "Keep your head still and follow the dot with your eyes."

  var pointsScheduled: Int
  /// Points with enough steady samples that were kept in the fit.
  var pointsUsed: Int
  /// RMS distance between calibrated gaze and the dot over the scored
  /// samples, in degrees of visual angle at the measured viewing distance.
  /// Nil when too few points were usable to fit.
  var residualRMSDegrees: Double?
  var viewingDistanceMetres: Double?
  /// Share of scored samples dropped as outliers before fitting.
  var rejectedSampleFraction: Double?
  /// At least `OcularCalibrationFitter.minimumPoints` points used and the
  /// residual at or under `OcularCalibrationFitter.maximumResidualDegrees`.
  var passed: Bool
}

/// Where pursuit gain's gaze-to-screen scale came from.
enum OcularGainScaleSource: String, Codable, Sendable {
  case calibration
  case saccadePhase
}

/// Where the eyes' gaze rays met the screen (`ScreenGazeGeometry`), taken in
/// the camera's frame rather than relative to the head, so following the dot
/// partly by turning the head does not read as poor following.
///
/// Counted over protocol samples that carried a screen-gaze computation and
/// whose eyes were open and tracked: samples labelled `missing` or
/// `eyesClosed` are left out. Samples labelled `headMoved` are kept, because
/// head movement is exactly what screen gaze is meant to see through.
struct OcularScreenGazeMetrics: Codable, Equatable, Sendable {
  var sampleCount: Int
  /// Combined gaze landed on the display or within
  /// `ScreenGazeGeometry.offScreenMarginMillimetres` of it. The three
  /// fractions sum to 1.
  var onScreenFraction: Double
  /// Met the screen plane off the display.
  var offScreenFraction: Double
  /// No usable intersection with the screen plane.
  var noIntersectionFraction: Double
  var medianViewingDistanceMetres: Double?
  /// Pearson correlation of screen-gaze x with the dot's x during side-to-side
  /// pursuit, after the settling time. Signed: positive means gaze moved the
  /// way the dot did on screen. Negative means a screen axis is backwards
  /// (HANDOFF 1.11). Nil when that phase did not run or had too few samples.
  var horizontalScreenCorrelation: Double?
  /// Screen-gaze y against the dot's y during up-and-down pursuit.
  var verticalScreenCorrelation: Double?
  /// |r| of the eye-in-head gaze the scored path reads, against the dot, on
  /// the same samples. For comparison only: when the head helps follow the
  /// dot, this falls while the screen correlation should not.
  var horizontalEyeInHeadCorrelation: Double?
  var verticalEyeInHeadCorrelation: Double?
}

/// Fraction of protocol samples (calibration excluded) given each label. They
/// sum to 1 when `sampleCount` is above zero.
struct OcularValidityFractions: Codable, Equatable, Sendable {
  var sampleCount: Int
  var valid: Double
  var lowConfidence: Double
  var eyesClosed: Double
  var headMoved: Double
  var missing: Double
  /// Samples with no blink blendshape at all. They are not labelled closed,
  /// but they are not confirmed open either.
  var eyeStateUnknown: Double
}

/// Valid-sample time as a fraction of each phase's scheduled duration. Nil
/// for a phase the protocol variant does not run.
struct OcularPhaseCoverage: Codable, Equatable, Sendable {
  var fixation: Double?
  var horizontalPursuit: Double?
  var verticalPursuit: Double?
  var saccades: Double?
}

struct OcularFixationMetrics: Codable, Equatable, Sendable {
  var coverage: Double
  /// Root-mean-square distance of gaze from its mean, approximate degrees.
  var dispersionRMSDegrees: Double?
  /// Bivariate contour ellipse area holding 68% of gaze points, square degrees.
  var bceaSquareDegrees: Double?
  /// Longest unbroken run of valid samples with no saccade, in ms.
  var longestStableMilliseconds: Double?
  /// Saccades while the target held still.
  var intrusiveSaccadeCount: Int
}

struct OcularPursuitMetrics: Codable, Equatable, Sendable {
  var coverage: Double
  /// Eye velocity over target velocity with saccades removed. Nil when
  /// neither calibration nor the saccade phase could supply the
  /// gaze-to-screen scale it needs.
  var gain: Double?
  /// Which scale `gain` used. Nil when gain is nil, and for version 1
  /// records, which always used the saccade phase.
  var gainScaleSource: OcularGainScaleSource? = nil
  /// Delay that best aligns gaze with the target, by cross-correlation.
  /// Positive means the eyes trail the target.
  var lagMilliseconds: Double?
  var catchUpSaccadeCount: Int
}

struct OcularSaccadeMetrics: Codable, Equatable, Sendable {
  var coverage: Double
  /// Target jumps seen in the samples.
  var jumpCount: Int
  /// Jumps with enough valid samples around them to judge.
  var analysedJumpCount: Int
  /// Share of analysed jumps followed by a detected eye movement toward the
  /// new target.
  var respondedFraction: Double?
  var medianLatencyMilliseconds: Double?
  /// First saccade's travel along the jump over where the eyes settled. Above
  /// 1 overshoots, below 1 undershoots. Calibration-free.
  var medianPrimaryGain: Double?
  /// Distance from the first saccade's landing to where the eyes settled, as
  /// a fraction of the jump.
  var medianLandingError: Double?
  var correctiveSaccadeCount: Int
  var jumps: [OcularSaccadeJump]
}

struct OcularSaccadeJump: Codable, Equatable, Sendable {
  var responded: Bool
  var latencyMilliseconds: Double?
  var primaryGain: Double?
  var landingError: Double?
  var correctiveSaccadeCount: Int
}

struct OcularBinocularMetrics: Codable, Equatable, Sendable {
  /// Mean of the per-axis Pearson correlations of left and right gaze. Nil
  /// when neither axis moved enough to correlate.
  var leftRightCorrelation: Double?
  /// RMS of left-minus-right gaze around its mean, so a constant vergence
  /// offset does not count. Approximate degrees.
  var disagreementRMSDegrees: Double?
}
