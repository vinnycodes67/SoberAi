import CoreGraphics
import Foundation

/// How `smoothnessRiskV2` is put together from the calibrated-gaze measures.
///
/// ENGINEERING GUESSES, every weight and ceiling (HANDOFF 2.6b). None was
/// fitted to people, and none has been checked against a capture from a real
/// iPhone. They exist so v2 can be recorded beside v1 and compared; v2 is
/// never scored. Change one and `OcularCalibratedGazeMetrics.currentVersion`
/// must be bumped.
///
/// A steady delay carries no weight on purpose: trailing the dot by a
/// constant amount is how eyes follow a moving target, not a loss of
/// smoothness. Lag is recorded on its own.
enum OcularSmoothnessRiskV2 {
  // Shares of the whole on the full protocol. They sum to 1.
  static let fixationWeight = 0.2
  static let horizontalPursuitWeight = 0.4
  static let verticalPursuitWeight = 0.4

  // Within fixation. They sum to 1.
  static let bceaShare = 0.5
  static let intrusionShare = 0.5
  /// A fixation BCEA at or above this many square degrees counts in full.
  static let bceaCeilingSquareDegrees = 2.0
  /// This many saccades a second during fixation counts in full.
  static let intrusionCeilingPerSecond = 1.0

  // Within one pursuit axis. They sum to 1.
  static let gainShare = 0.35
  static let smoothPursuitShare = 0.25
  static let catchUpShare = 0.25
  static let positionErrorShare = 0.15
  /// Gain this far from 1, in either direction, counts in full.
  static let gainDeficitCeiling = 0.5
  /// This many catch-up saccades a second counts in full.
  static let catchUpCeilingPerSecond = 3.0

  static func fixationRisk(_ fixation: OcularCalibratedFixationMetrics?) -> Double? {
    guard let bcea = fixation?.bceaSquareDegrees, let rate = fixation?.intrusiveSaccadesPerSecond,
      bcea.isFinite, rate.isFinite
    else { return nil }
    return bceaShare * unit(bcea / bceaCeilingSquareDegrees)
      + intrusionShare * unit(rate / intrusionCeilingPerSecond)
  }

  static func pursuitRisk(_ pursuit: OcularCalibratedPursuitMetrics?) -> Double? {
    guard let gain = pursuit?.gain, let smooth = pursuit?.smoothPursuitFraction,
      let rate = pursuit?.catchUpSaccadesPerSecond, let error = pursuit?.positionErrorRMSDegrees,
      let spread = pursuit?.targetSpreadDegrees, spread > 0,
      [gain, smooth, rate, error, spread].allSatisfy(\.isFinite)
    else { return nil }
    // Position error is judged against the target's own spread, so someone
    // who never followed scores 1 at any viewing distance.
    return gainShare * unit(abs(1 - gain) / gainDeficitCeiling)
      + smoothPursuitShare * unit(1 - smooth)
      + catchUpShare * unit(rate / catchUpCeilingPerSecond)
      + positionErrorShare * unit(error / spread)
  }

  /// Nil when a measure it needs is missing: an absent measurement is never
  /// read as a good or a bad one. Reduced Motion has no pursuit, so its v2 is
  /// fixation alone and is not comparable with the full protocol's.
  static func risk(
    variant: OcularProtocolVariant,
    fixation: OcularCalibratedFixationMetrics?,
    horizontal: OcularCalibratedPursuitMetrics?,
    vertical: OcularCalibratedPursuitMetrics?
  ) -> Double? {
    guard let fixationRisk = fixationRisk(fixation) else { return nil }
    switch variant {
    case .noCamera:
      return nil
    case .reducedMotion:
      return unit(fixationRisk)
    case .full:
      guard let horizontalRisk = pursuitRisk(horizontal), let verticalRisk = pursuitRisk(vertical)
      else { return nil }
      return unit(
        fixationWeight * fixationRisk + horizontalPursuitWeight * horizontalRisk
          + verticalPursuitWeight * verticalRisk)
    }
  }

  private static func unit(_ value: Double) -> Double { min(max(value, 0), 1) }
}

/// Pursuit and fixation on calibrated, head-free gaze (`OcularCalibratedGazeMetrics`).
///
/// Recording only. The thresholds are engineering choices made before any
/// real capture was looked at.
extension OcularDetailedAnalyzer {
  /// Pursuit is judged in consecutive windows this long: short enough to
  /// follow a 3 s sweep, long enough that frame noise averages out of the
  /// slope.
  static let pursuitWindowSeconds = 0.2
  static let minimumWindowSamples = 4
  /// A window's samples must span at least this share of it.
  static let minimumWindowFill = 0.6
  /// Only windows where the target moves at least this share of its fastest
  /// are judged. Near a turnaround the target is almost still, and whether
  /// the eye "moves with it" is noise.
  static let judgedTargetSpeedFraction = 0.5
  /// In a judged window the eye is in smooth pursuit when it moves the
  /// target's way at no less than this share of the target's speed, with no
  /// saccade in the window.
  static let smoothPursuitMinimumGain = 0.5
  static let minimumPursuitWindows = 5
  /// A per-second rate is not quoted from less usable time than this.
  static let minimumRateSeconds = 1.0
  /// A target that moves less than this is not a pursuit target.
  static let minimumTargetSpreadDegrees = 0.1

  func calibratedGazeMetrics(
    samples: [OcularSample],
    labels: [OcularSampleValidity],
    variant: OcularProtocolVariant,
    calibration: OcularCalibration?
  ) -> OcularCalibratedGazeMetrics? {
    // No calibration that met its bar, no calibrated gaze: a scale that was
    // not trusted would turn every gain and angle below into a guess.
    guard variant != .noCamera, let calibration, calibration.metrics.passed,
      let map = calibration.map, let field = calibration.field,
      let density = calibration.pointsPerMillimetre, density.isFinite, density > 0,
      field.width > 0, field.height > 0,
      [field.minX, field.minY, field.width, field.height].allSatisfy(\.isFinite)
    else { return nil }

    // Usable: eyes open and tracked, plausible vectors, and rays that met the
    // screen plane. Samples labelled `headMoved` are kept, because seeing
    // through head movement is what head-free gaze is for.
    var usable: [(index: Int, x: Double, y: Double)] = []
    var distances: [Double] = []
    for (index, sample) in samples.enumerated() {
      guard labels[index] == .valid || labels[index] == .headMoved,
        let validity = sample.screenGazeValidity, validity != .noIntersection,
        let x = sample.screenGazeX, let y = sample.screenGazeY, x.isFinite, y.isFinite
      else { continue }
      let mapped = map.apply(x: x, y: y)
      guard mapped.x.isFinite, mapped.y.isFinite else { continue }
      usable.append((index, mapped.x, mapped.y))
      if let distance = sample.screenViewingDistanceMetres, distance.isFinite, distance > 0 {
        distances.append(distance)
      }
    }
    // One distance for the whole capture, so depth noise from frame to frame
    // does not become angle noise.
    guard let distance = Self.median(distances), distance > 0 else { return nil }
    let metresPerPoint = 1 / density / 1_000
    func degrees(_ points: Double) -> Double { atan(points * metresPerPoint / distance) * 180 / .pi }
    let centreX = Double(field.midX)
    let centreY = Double(field.midY)

    var points: [Point] = []
    var segment = 0
    for entry in usable {
      let sample = samples[entry.index]
      if let last = points.last {
        let gap = sample.timestamp - last.t
        if gap <= 0 { continue }
        if gap > Self.maximumGapSeconds { segment += 1 }
      }
      let x = degrees(entry.x - centreX)
      let y = degrees(entry.y - centreY)
      points.append(Point(
        t: sample.timestamp, phase: sample.phase, x: x, y: y,
        leftX: x, leftY: y, rightX: x, rightY: y, segment: segment))
    }
    guard !points.isEmpty else { return nil }
    var track = Track(points: points, unitsToDegrees: 1)

    // This gaze has its own noise, usually more than the eye-in-head angles:
    // it carries the head pose's noise too. Same rule, its own threshold.
    let noise = Self.noiseFloor(
      Self.pooled(
        Self.noiseEstimate(track: track) { $0.phase == .fixation },
        calibration.calibratedCentreNoise),
      frameSeconds: Self.median(Self.positiveIntervals(samples)))
    if let noise { track.detectSaccades(threshold: noise.saccadeVelocityThreshold) }

    // Each usable sample stands for the time to the next one in its phase,
    // capped so a dropout is never credited as observed.
    let frame = min(
      Self.median(Self.positiveIntervals(samples)) ?? Self.maximumSampleCredit, Self.maximumSampleCredit)
    func observedSeconds(_ phase: OcularPhase, from start: Double = -.infinity) -> Double {
      var total = 0.0
      for index in track.points.indices where track.points[index].phase == phase && track.points[index].t >= start {
        var step = frame
        if index + 1 < track.points.count, track.points[index + 1].phase == phase {
          step = track.points[index + 1].t - track.points[index].t
        }
        total += min(max(step, 0), Self.maximumSampleCredit)
      }
      return total
    }
    func coverage(_ phase: OcularPhase) -> Double? {
      let scheduled = Self.scheduledDuration(phase)
      guard scheduled > 0 else { return nil }
      let value = min(max(observedSeconds(phase) / scheduled, 0), 1)
      guard value >= Self.minimumPhaseCoverage,
        track.points.filter({ $0.phase == phase }).count >= Self.minimumPhaseSamples
      else { return nil }
      return value
    }

    let phases = Self.phases(for: variant)
    let fixation = coverage(.fixation).map { covered -> OcularCalibratedFixationMetrics in
      let held = track.points.filter { $0.phase == .fixation }
      let (rms, bcea) = Self.dispersion(xs: held.map(\.x), ys: held.map(\.y))
      let intrusions = track.events.filter { $0.phase == .fixation }.count
      let seconds = observedSeconds(.fixation)
      return OcularCalibratedFixationMetrics(
        coverage: covered,
        bceaSquareDegrees: bcea,
        dispersionRMSDegrees: rms,
        intrusiveSaccadeCount: intrusions,
        intrusiveSaccadesPerSecond: seconds >= Self.minimumRateSeconds
          ? Self.finite(Double(intrusions) / seconds) : nil)
    }

    func pursuit(_ phase: OcularPhase, horizontal: Bool) -> OcularCalibratedPursuitMetrics? {
      guard phases.contains(phase), let covered = coverage(phase) else { return nil }
      let shown = samples.filter { $0.phase == phase }
      return calibratedPursuit(
        phase: phase, horizontal: horizontal, track: track,
        targetTimes: shown.map(\.timestamp),
        targetDegrees: shown.map {
          horizontal
            ? degrees(($0.targetX - 0.5) * Double(field.width))
            : degrees(($0.targetY - 0.5) * Double(field.height))
        },
        coverage: covered,
        observedSeconds: { observedSeconds(phase, from: $0) })
    }
    let horizontal = pursuit(.horizontalPursuit, horizontal: true)
    let vertical = pursuit(.verticalPursuit, horizontal: false)

    return OcularCalibratedGazeMetrics(
      version: OcularCalibratedGazeMetrics.currentVersion,
      sampleCount: track.points.count,
      viewingDistanceMetres: distance,
      fixation: fixation,
      horizontalPursuit: horizontal,
      verticalPursuit: vertical,
      // Too noisy to see sub-degree saccades: v2 leans on saccade counts, so
      // it is left unmeasured rather than guessed.
      smoothnessRiskV2: noise?.resolvesSubDegreeSaccades == false
        ? nil
        : OcularSmoothnessRiskV2.risk(
          variant: variant, fixation: fixation, horizontal: horizontal, vertical: vertical)
          .flatMap(Self.finite),
      noiseFloor: noise)
  }

  private func calibratedPursuit(
    phase: OcularPhase,
    horizontal: Bool,
    track: Track,
    targetTimes: [Double],
    targetDegrees: [Double],
    coverage: Double,
    observedSeconds: (Double) -> Double
  ) -> OcularCalibratedPursuitMetrics {
    // As in the eye-in-head measures: the first part of the phase is the eyes
    // reaching the target's starting point, not following it.
    let start = (targetTimes.first ?? 0) + Self.pursuitSettlingSeconds
    let indices = track.points.indices.filter {
      track.points[$0].phase == phase && track.points[$0].t >= start
    }
    let catchUps = track.events.filter { $0.phase == phase && $0.onset >= start }.count
    let seconds = observedSeconds(start)
    var result = OcularCalibratedPursuitMetrics(
      coverage: coverage, gain: nil, lagMilliseconds: nil, positionErrorRMSDegrees: nil,
      targetSpreadDegrees: nil, catchUpSaccadeCount: catchUps,
      catchUpSaccadesPerSecond: seconds >= Self.minimumRateSeconds
        ? Self.finite(Double(catchUps) / seconds) : nil,
      smoothPursuitFraction: nil)

    let settledTargets = zip(targetTimes, targetDegrees).filter { $0.0 >= start }.map(\.1)
    guard indices.count >= Self.minimumPhaseSamples, targetTimes.count >= 2, settledTargets.count >= 2
    else { return result }
    let targetMean = Self.mean(settledTargets)
    let spread = sqrt(
      settledTargets.reduce(0) { $0 + ($1 - targetMean) * ($1 - targetMean) } / Double(settledTargets.count))
    guard spread.isFinite, spread >= Self.minimumTargetSpreadDegrees else { return result }
    result.targetSpreadDegrees = spread

    func axis(_ point: Point) -> Double { horizontal ? point.x : point.y }

    // Lag first; everything after compares gaze with the target shifted by
    // it. When gaze follows too poorly to read a lag, nothing is shifted and
    // the measures below say how poorly.
    let lag = Self.lag(
      gazeTimes: indices.map { track.points[$0].t },
      gazeAxis: indices.map { horizontal ? track.points[$0].fx : track.points[$0].fy },
      targetTimes: targetTimes, targetValues: targetDegrees)
    result.lagMilliseconds = lag.flatMap { Self.finite($0 * 1_000) }
    let shift = lag ?? 0

    // Position error along the pursuit axis.
    var cursor = 0
    var squared = 0.0
    var compared = 0
    for index in indices {
      let point = track.points[index]
      guard let target = Self.interpolate(targetTimes, targetDegrees, at: point.t - shift, cursor: &cursor)
      else { continue }
      let error = axis(point) - target
      squared += error * error
      compared += 1
    }
    if compared >= Self.minimumPhaseSamples {
      result.positionErrorRMSDegrees = Self.finite(sqrt(squared / Double(compared)))
    }

    // Gain: eye velocity regressed on target velocity over the intervals
    // that are not in or beside a saccade. Frame noise is zero-mean, so it
    // averages out of the regression.
    var numerator = 0.0
    var energy = 0.0
    var used = 0
    var lower = 0
    var upper = 0
    let half = 0.02
    for k in 0..<track.intervalSpeed.count {
      guard track.intervalSpeed[k] != nil, !track.nearSaccade[k],
        track.points[k].phase == phase, track.points[k + 1].phase == phase, track.points[k].t >= start
      else { continue }
      let middle = (track.points[k].t + track.points[k + 1].t) / 2 - shift
      guard let before = Self.interpolate(targetTimes, targetDegrees, at: middle - half, cursor: &lower),
        let after = Self.interpolate(targetTimes, targetDegrees, at: middle + half, cursor: &upper)
      else { continue }
      let targetVelocity = (after - before) / (2 * half)
      let eyeVelocity = horizontal ? track.intervalVX[k] : track.intervalVY[k]
      numerator += eyeVelocity * targetVelocity
      energy += targetVelocity * targetVelocity
      used += 1
    }
    if used >= Self.minimumPhaseSamples, energy > 1e-6 {
      result.gain = Self.finite(numerator / energy)
    }

    // Time in smooth pursuit, window by window.
    let saccadeSpans = track.events.map { (track.points[$0.first].t, track.points[$0.last + 1].t) }
    let width = Self.pursuitWindowSeconds
    let end = targetTimes.last ?? start
    var windows: [(eye: Double, target: Double, saccade: Bool)] = []
    var position = 0
    var targetCursor = 0
    var windowStart = start
    while windowStart + width <= end + 1e-9 {
      let windowEnd = windowStart + width
      var times: [Double] = []
      var eyes: [Double] = []
      var targets: [Double] = []
      var segments = Set<Int>()
      while position < indices.count, track.points[indices[position]].t < windowEnd {
        let point = track.points[indices[position]]
        position += 1
        guard point.t >= windowStart,
          let target = Self.interpolate(targetTimes, targetDegrees, at: point.t - shift, cursor: &targetCursor)
        else { continue }
        times.append(point.t)
        eyes.append(axis(point))
        targets.append(target)
        segments.insert(point.segment)
      }
      if times.count >= Self.minimumWindowSamples, segments.count == 1,
        let first = times.first, let last = times.last, last - first >= Self.minimumWindowFill * width,
        let eyeVelocity = Self.trend(times: times, values: eyes),
        let targetVelocity = Self.trend(times: times, values: targets)
      {
        let saccade = saccadeSpans.contains { $0.0 < windowEnd && $0.1 >= windowStart }
        windows.append((eyeVelocity, targetVelocity, saccade))
      }
      windowStart = windowEnd
    }
    let fastest = windows.map { abs($0.target) }.max() ?? 0
    if fastest > 0 {
      let judged = windows.filter { abs($0.target) >= Self.judgedTargetSpeedFraction * fastest }
      if judged.count >= Self.minimumPursuitWindows {
        let smooth = judged.filter {
          !$0.saccade
            && $0.eye * ($0.target < 0 ? -1 : 1) >= Self.smoothPursuitMinimumGain * abs($0.target)
        }.count
        result.smoothPursuitFraction = Double(smooth) / Double(judged.count)
      }
    }
    return result
  }

  /// Least-squares slope of `values` against `times`, per second.
  static func trend(times: [Double], values: [Double]) -> Double? {
    guard times.count == values.count, times.count >= 2 else { return nil }
    let meanTime = mean(times)
    let meanValue = mean(values)
    var numerator = 0.0
    var denominator = 0.0
    for index in times.indices {
      numerator += (times[index] - meanTime) * (values[index] - meanValue)
      denominator += (times[index] - meanTime) * (times[index] - meanTime)
    }
    guard denominator > 1e-12 else { return nil }
    return finite(numerator / denominator)
  }
}
