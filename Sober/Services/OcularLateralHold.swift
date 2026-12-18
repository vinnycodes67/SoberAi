#if INTERNAL_BUILD
import CoreGraphics
import Foundation

// Lateral hold (exploratory).
//
// INTERNAL BUILDS ONLY, behind a Research toggle that is off by default.
// Recorded and shown on the Research screen; never scored, never part of a
// baseline, and compiled out of the public binary entirely.
//
// What this is not. A phone held at 25 to 75 cm spans only about 10 to 15
// degrees of gaze to either side even along its long edge at the nearest
// distance. In portrait, where this dot sits, it is less: about 6 degrees to
// each side at 25 cm, 4 at 40 cm and 2 at 75 cm. Roadside protocols move the
// eyes to roughly 45 degrees. Nothing measured here is at an angle where those
// protocols look, so it is not comparable to any field test, and it must
// never be described as one. It is an engineering measure of how steadily the
// tracked gaze holds on a still dot near the edge of a phone screen.

/// The optional step after the protocol: the dot holds at the far left, then
/// the far right, inset so it stays inside the stimulus field. Its own
/// capture, started after the protocol's summary has been computed, so the
/// scored 25 seconds are untouched whether it runs or not.
///
/// The durations and positions are engineering choices, not measured on
/// people.
enum OcularLateralHoldSchedule {
  /// Used wherever this is named, so it is never shown as anything else.
  static let label = "Lateral hold (exploratory)"

  /// Far left, then far right. The protocol's own side-to-side travel stops
  /// at 0.14 and 0.86.
  static let positions: [(x: Double, y: Double)] = [(0.06, 0.5), (0.94, 0.5)]
  static let holdDuration = 3.0
  /// The start of each hold is the eyes travelling to the dot, and for the
  /// first hold the camera coming back after the protocol's capture ended.
  /// Nothing in it is measured.
  static let settlingSeconds = 0.6

  static var totalDuration: TimeInterval { Double(positions.count) * holdDuration }

  /// Which hold is showing. Nil before the start and from the end on.
  static func holdIndex(at elapsed: TimeInterval) -> Int? {
    guard elapsed.isFinite, elapsed >= 0, elapsed < totalDuration else { return nil }
    return min(Int(elapsed / holdDuration), positions.count - 1)
  }

  /// True once the settling time of the current hold has passed.
  static func isMeasured(at elapsed: TimeInterval) -> Bool {
    guard let index = holdIndex(at: elapsed) else { return false }
    return elapsed - Double(index) * holdDuration >= settlingSeconds
  }

  /// Where the dot is. Samples are tagged `fixation`: the target is still.
  /// They live in their own buffer and never meet the protocol's.
  static func target(at elapsed: TimeInterval) -> OcularTarget {
    let clamped = elapsed.isFinite ? min(max(elapsed, 0), totalDuration) : 0
    let position = positions[min(Int(clamped / holdDuration), positions.count - 1)]
    return OcularTarget(phase: .fixation, x: position.x, y: position.y)
  }
}

/// The Research toggle. Off unless someone turned it on in an internal build.
enum LateralHoldSetting {
  static let key = "research.lateralHoldExploratory.enabled"

  static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
    defaults.bool(forKey: key)
  }
}

/// Which gaze the lateral hold (exploratory) was measured on.
enum OcularLateralHoldGazeSource: String, Codable, Sendable {
  /// Head-free screen gaze through the capture's calibration, in degrees.
  case calibrated
  /// ARKit eye-in-head angles in approximate degrees, when there was no
  /// calibration that met its bar. Head movement shows up in these.
  case eyeInHead
}

/// Lateral hold (exploratory): how the tracked gaze held on a still dot at
/// each side. Engineering measures, recorded only. See the note at the top of
/// this file for why they are not comparable to any field test.
struct OcularLateralHoldMetrics: Codable, Equatable, Sendable {
  static let currentVersion = 1

  var version: Int
  var gazeSource: OcularLateralHoldGazeSource
  /// The I-VT threshold the saccades were cut with: the protocol capture's
  /// own, from its measured noise floor, or 30 deg/s when that was unknown.
  /// Never estimated from the hold itself, where an unsteady eye would raise
  /// it.
  var saccadeVelocityThreshold: Double
  /// Nil when measured on eye-in-head angles.
  var viewingDistanceMetres: Double?
  var left: OcularLateralHoldSide?
  var right: OcularLateralHoldSide?
}

struct OcularLateralHoldSide: Codable, Equatable, Sendable {
  /// Usable-gaze time over the measured part of the hold.
  var coverage: Double
  /// How far the dot sat from the centre of the stimulus field, in degrees.
  /// Only known with calibrated gaze. A few degrees, not 45.
  var eccentricityDegrees: Double?
  /// Saccades during the measured part of the hold.
  var saccadeCount: Int
  /// Times the eye's side-to-side velocity changed direction, read over a
  /// short sliding span and ignoring velocities too small to tell from noise.
  var velocitySignReversals: Int?
  /// RMS distance of gaze from its mean during the hold, degrees.
  var driftRMSDegrees: Double?
}

/// Computes `OcularLateralHoldMetrics` from the hold's own samples. Recording
/// only. Every threshold is an engineering guess (HANDOFF 2.6d).
enum OcularLateralHoldAnalyzer {
  /// Side-to-side velocity is the eye's net movement over a span this long,
  /// slid along one frame at a time, so the count does not depend on where a
  /// beat happens to fall.
  static let reversalSpanSeconds = 0.15
  /// A span slower than this is not moving either way.
  static let reversalDeadbandDegreesPerSecond = 2.0
  /// ...nor is one slower than this many times what frame noise alone would
  /// make two frames that far apart differ by.
  static let reversalNoiseMultiple = 3.0
  /// A side with less usable gaze than this share of its measured time, or
  /// fewer samples, is not measured.
  static let minimumCoverage = 0.5
  static let minimumSamples = 15

  /// `startedAt` is on the samples' clock. `protocolDetailed` is the capture
  /// the hold followed: its noise floor sets the saccade threshold here.
  static func analyze(
    samples: [OcularSample],
    startedAt: TimeInterval,
    calibration: OcularCalibration?,
    protocolDetailed: OcularDetailedMetrics?
  ) -> OcularLateralHoldMetrics? {
    typealias Analyzer = OcularDetailedAnalyzer
    let ordered = samples.filter { $0.timestamp.isFinite }.sorted { $0.timestamp < $1.timestamp }
    guard !ordered.isEmpty else { return nil }
    let labels = Analyzer.labels(for: ordered)

    // Calibrated, head-free gaze when the capture has it; eye-in-head angles
    // otherwise.
    var source = OcularLateralHoldGazeSource.eyeInHead
    var points: [Analyzer.Point] = []
    var unitsToDegrees = Analyzer.degreesPerGazeUnit
    var distance: Double?
    var noise = protocolDetailed?.noiseFloor

    if let calibration, calibration.metrics.passed, let map = calibration.map, let field = calibration.field,
      let density = calibration.pointsPerMillimetre, density.isFinite, density > 0,
      field.width > 0, field.height > 0,
      let median = Analyzer.median(
        zip(ordered, labels).compactMap { sample, label -> Double? in
          guard label == .valid || label == .headMoved, sample.screenGazeX != nil else { return nil }
          return sample.screenViewingDistanceMetres
        }.filter { $0 > 0 }), median > 0
    {
      let metresPerPoint = 1 / density / 1_000
      func degrees(_ value: Double) -> Double { atan(value * metresPerPoint / median) * 180 / .pi }
      var segment = 0
      for (sample, label) in zip(ordered, labels) {
        guard label == .valid || label == .headMoved,
          let validity = sample.screenGazeValidity, validity != .noIntersection,
          let x = sample.screenGazeX, let y = sample.screenGazeY, x.isFinite, y.isFinite
        else { continue }
        let mapped = map.apply(x: x, y: y)
        guard mapped.x.isFinite, mapped.y.isFinite else { continue }
        if let last = points.last {
          let gap = sample.timestamp - last.t
          if gap <= 0 { continue }
          if gap > Analyzer.maximumGapSeconds { segment += 1 }
        }
        let gx = degrees(mapped.x - Double(field.midX))
        let gy = degrees(mapped.y - Double(field.midY))
        points.append(Analyzer.Point(
          t: sample.timestamp, phase: sample.phase, x: gx, y: gy,
          leftX: gx, leftY: gy, rightX: gx, rightY: gy, segment: segment))
      }
      if !points.isEmpty {
        source = .calibrated
        unitsToDegrees = 1
        distance = median
        noise = protocolDetailed?.calibratedGaze?.noiseFloor
      }
    }

    var eccentricities: [Double?] = Array(repeating: nil, count: OcularLateralHoldSchedule.positions.count)
    if source == .calibrated, let calibration, let field = calibration.field,
      let density = calibration.pointsPerMillimetre, let distance
    {
      for (index, position) in OcularLateralHoldSchedule.positions.enumerated() {
        let offset = (position.x - 0.5) * Double(field.width) / density / 1_000
        eccentricities[index] = Analyzer.finite(abs(atan(offset / distance) * 180 / .pi))
      }
    }

    if source == .eyeInHead {
      var segment = 0
      for (sample, label) in zip(ordered, labels) where label == .valid {
        if let last = points.last {
          let gap = sample.timestamp - last.t
          if gap <= 0 { continue }
          if gap > Analyzer.maximumGapSeconds { segment += 1 }
        }
        points.append(Analyzer.Point(
          t: sample.timestamp, phase: sample.phase,
          x: (sample.leftGazeX + sample.rightGazeX) / 2, y: (sample.leftGazeY + sample.rightGazeY) / 2,
          leftX: sample.leftGazeX, leftY: sample.leftGazeY,
          rightX: sample.rightGazeX, rightY: sample.rightGazeY, segment: segment))
      }
    }
    guard !points.isEmpty else { return nil }

    var track = Analyzer.Track(points: points, unitsToDegrees: unitsToDegrees)
    let threshold = noise?.saccadeVelocityThreshold ?? Analyzer.saccadeVelocityThreshold
    track.detectSaccades(threshold: threshold)
    // Frame noise on one axis, for judging whether a window is moving at all.
    let axisNoise = (noise?.positionRMSDegrees ?? 0) / 2.0.squareRoot()
    let frame = min(
      Analyzer.median(Analyzer.positiveIntervals(ordered)) ?? Analyzer.maximumSampleCredit,
      Analyzer.maximumSampleCredit)

    func side(_ index: Int) -> OcularLateralHoldSide? {
      let schedule = OcularLateralHoldSchedule.self
      let start = startedAt + Double(index) * schedule.holdDuration + schedule.settlingSeconds
      let end = startedAt + Double(index + 1) * schedule.holdDuration
      let indices = track.points.indices.filter { track.points[$0].t >= start && track.points[$0].t < end }
      var observed = 0.0
      for position in indices {
        var step = frame
        if position + 1 < track.points.count, track.points[position + 1].t < end {
          step = track.points[position + 1].t - track.points[position].t
        }
        observed += min(max(step, 0), Analyzer.maximumSampleCredit)
      }
      let coverage = min(max(observed / (end - start), 0), 1)
      guard coverage >= minimumCoverage, indices.count >= minimumSamples else { return nil }

      let held = indices.map { track.points[$0] }
      let drift = Analyzer.dispersion(
        xs: held.map { $0.x * unitsToDegrees }, ys: held.map { $0.y * unitsToDegrees }).rms
      let saccades = track.events.filter { $0.onset >= start && $0.onset < end }.count

      // Side-to-side velocity as net movement over a short sliding span;
      // count the changes of direction between spans that are really moving.
      let spanIntervals = max(Int((reversalSpanSeconds / frame).rounded()), 2)
      var reversals = 0
      var judged = 0
      var lastDirection = 0
      for index in indices {
        let far = index + spanIntervals
        guard far < track.points.count, track.points[far].t < end,
          track.points[far].segment == track.points[index].segment
        else { continue }
        let elapsed = track.points[far].t - track.points[index].t
        guard elapsed > 0 else { continue }
        let velocity = (track.points[far].fx - track.points[index].fx) * unitsToDegrees / elapsed
        judged += 1
        let noiseVelocity = axisNoise * 2.0.squareRoot() / elapsed
        guard abs(velocity) >= max(reversalDeadbandDegreesPerSecond, reversalNoiseMultiple * noiseVelocity)
        else { continue }
        let direction = velocity > 0 ? 1 : -1
        if lastDirection != 0, direction != lastDirection { reversals += 1 }
        lastDirection = direction
      }

      return OcularLateralHoldSide(
        coverage: coverage,
        eccentricityDegrees: eccentricities[index],
        saccadeCount: saccades,
        velocitySignReversals: judged >= minimumSamples ? reversals : nil,
        driftRMSDegrees: drift)
    }

    let left = side(0)
    let right = side(1)
    guard left != nil || right != nil else { return nil }
    return OcularLateralHoldMetrics(
      version: OcularLateralHoldMetrics.currentVersion,
      gazeSource: source,
      saccadeVelocityThreshold: threshold,
      viewingDistanceMetres: source == .calibrated ? distance : nil,
      left: left,
      right: right)
  }
}

extension GazeCaptureSummary {
  /// The same capture with the lateral hold (exploratory) attached to its
  /// recorded measures. Nothing scored changes. A capture with no detailed
  /// record has nowhere to keep it and is returned as it was.
  func with(lateralHold: OcularLateralHoldMetrics?) -> GazeCaptureSummary {
    guard var detailed else { return self }
    detailed.lateralHold = lateralHold
    return GazeCaptureSummary(
      smoothnessRisk: smoothnessRisk, qualityScore: qualityScore, sampleCount: sampleCount,
      capturedDurationMilliseconds: capturedDurationMilliseconds, quality: quality,
      features: features, protocolVariant: protocolVariant, telemetry: telemetry,
      detailed: detailed)
  }
}
#endif
