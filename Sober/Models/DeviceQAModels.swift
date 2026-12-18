#if INTERNAL_BUILD
import Foundation

// Device QA: an internal tool that walks the real-iPhone checks in
// Docs/HANDOFF.md section 1 (1.1 to 1.10) one step at a time and keeps what
// the tester saw. Internal builds only; nothing here exists in the public
// binary. It records an outcome, the tester's notes and a few derived
// numbers. No camera frame, depth or per-frame face data is ever kept.

/// One device check. The words follow the matching row of HANDOFF section 1,
/// so a change there should be made here too (`DeviceQATests` checks the row
/// numbers still match).
struct DeviceQAStep: Identifiable, Equatable, Sendable {
  /// The HANDOFF row, "1.1" to "1.10".
  let id: String
  let title: String
  let instruction: String
  let expected: String
  let ifWrong: String
}

enum DeviceQAChecklist {
  static let steps: [DeviceQAStep] = [
    DeviceQAStep(
      id: "1.1",
      title: "The preview is a mirror",
      instruction: "Open camera setup in a check and move your head to your right.",
      expected: "The picture moves right, like a mirror.",
      ifWrong:
        "Restore the mirror transform in FaceCameraPreview and write down exactly which way the picture moved."),
    DeviceQAStep(
      id: "1.2",
      title: "An interruption ends the capture",
      instruction:
        "During the eye task, pull down Control Center, or take a FaceTime call and decline it.",
      expected:
        "“Camera interrupted…” appears, the recovery screen follows within about 3 seconds, and the result does not count.",
      ifWrong:
        "Check that sessionWasInterrupted really fires on this iPhone. The handlers are only unit-tested by calling them directly."),
    DeviceQAStep(
      id: "1.3",
      title: "Head guidance says the right thing",
      instruction:
        "Hold the phone too close, then too far. Then rest your head on the edge of the oval.",
      expected:
        "The two distance messages differ and are correct. At the edge the message does not flicker. The head position readout above should follow.",
      ifWrong: "Tune the thresholds, smoothing and framesToSwitch in HeadPositionGuide."),
    DeviceQAStep(
      id: "1.4",
      title: "The distance band is where it says",
      instruction:
        "Move the phone slowly toward your face and away again. Read the distance above at the moment head position changes to too close, and to too far.",
      expected: "Too close starts near 25 cm and too far near 75 cm. Check one of them against a tape measure.",
      ifWrong:
        "Adjust HeadPositionGuide.Thresholds and the gate in FaceTrackingService.ingest together, so they stay in step. Write both distances in the notes."),
    DeviceQAStep(
      id: "1.5",
      title: "The pupil model runs fast enough",
      instruction: "Time one inference of the Float32 pupil model in PupilCaptureService.",
      expected:
        "Fast enough to keep up with capture. Float32 may run on the GPU rather than the Neural Engine; write the time in the notes.",
      ifWrong:
        "Re-export the model at float16 precision. That costs about 2 points of iris IoU; see the model README."),
    DeviceQAStep(
      id: "1.6",
      title: "The pupil model on this iPhone's own images",
      instruction:
        "Run the pupil model on eye images from this iPhone and compare its outline with what you can see.",
      expected:
        "Not known. This has never been measured: every published number comes from infrared headset footage. Record what you find, good or bad.",
      ifWrong: "That is a finding, not a bug. Write down what was off and see HANDOFF section 3."),
    DeviceQAStep(
      id: "1.7",
      title: "A second face stops the run",
      instruction: "During the eye task, have someone lean into frame for a few seconds.",
      expected:
        "“Only you should be in view…” appears and the run does not count. A one-frame glimpse does not end it. Faces in view above should read 2 while they are there.",
      ifWrong:
        "Check that the tracked face count really goes above 1. More than one face needs an A12 chip or later."),
    DeviceQAStep(
      id: "1.8",
      title: "Directional words point the right way",
      instruction:
        "In a local build with DirectionalGuidance.isEnabled set to true, move your head to your right, then up, then down.",
      expected: "It says “Move left” when you move right, and the up and down words are right too.",
      ifWrong:
        "Flip the sign in DirectionalGuidance.mirroredOffset, write down why, and update CaptureDiagnosticsTests."),
    DeviceQAStep(
      id: "1.9",
      title: "Image thresholds mark the right captures",
      instruction:
        "On camera setup, note the verdict line in a dim room, facing a window, and with a smudged lens.",
      expected:
        "Each is called usable but marginal, with the sentence that matches it. None of them stops the capture from counting.",
      ifWrong: "Tune darkMeanLuma, clippedLimit and blurLimit in CaptureImageStats."),
    DeviceQAStep(
      id: "1.10",
      title: "The capture benchmark has real numbers",
      instruction: "Run a few eye tasks, then open the Research screen.",
      expected:
        "Capture benchmark shows detection rate, tracking losses, recovery time and processing delay from those runs.",
      ifWrong: "Quote no vision figure until it does. Note which rows stayed “Not measured”."),
  ]
}

enum DeviceQAOutcome: String, Codable, Sendable {
  case pass
  case fail
}

/// What the screen's readouts said at the moment an outcome was recorded.
/// Derived numbers and one label. Nil means not measured, never zero.
struct DeviceQAReadouts: Codable, Equatable, Sendable {
  var facesInView: Int?
  var distanceMetres: Double?
  var headPosition: String?
  var frameRate: Double?
  /// Gaze noise over the last two seconds on this screen, degrees RMS a frame.
  var liveGazeNoiseDegrees: Double?
  /// The saccade threshold that noise would set, deg/s.
  var liveSaccadeThreshold: Double?
  /// From the most recent stored eye task.
  var latestCaptureNoiseDegrees: Double?
  var latestCalibrationResidualDegrees: Double?
}

struct DeviceQAStepResult: Codable, Equatable, Sendable, Identifiable {
  var stepID: String
  /// Nil until the tester records one.
  var outcome: DeviceQAOutcome?
  var notes = ""
  var recordedAt: Date?
  var readouts: DeviceQAReadouts?

  var id: String { stepID }
}

/// One iPhone's walk through the checklist. Saved as local JSON
/// (`DeviceQAStore`) and carried in the research export.
struct DeviceQAReport: Codable, Equatable, Sendable {
  static let currentSchemaVersion = 1

  var schemaVersion: Int
  /// The hardware identifier, such as "iPhone16,1".
  var deviceModel: String
  var systemVersion: String
  var appVersion: String
  var appBuild: String
  var startedAt: Date
  var updatedAt: Date
  /// One per checklist step, in checklist order.
  var results: [DeviceQAStepResult]

  init(
    deviceModel: String, systemVersion: String, appVersion: String, appBuild: String,
    startedAt: Date
  ) {
    schemaVersion = Self.currentSchemaVersion
    self.deviceModel = deviceModel
    self.systemVersion = systemVersion
    self.appVersion = appVersion
    self.appBuild = appBuild
    self.startedAt = startedAt
    updatedAt = startedAt
    results = DeviceQAChecklist.steps.map { DeviceQAStepResult(stepID: $0.id) }
  }

  /// A fresh report for the iPhone this is running on.
  static func forThisDevice(now: Date = Date()) -> DeviceQAReport {
    var system = utsname()
    uname(&system)
    let machine = withUnsafeBytes(of: &system.machine) { bytes in
      String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
    let info = Bundle.main.infoDictionary
    return DeviceQAReport(
      deviceModel: machine.isEmpty ? "unknown" : machine,
      systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
      appVersion: info?["CFBundleShortVersionString"] as? String ?? "unknown",
      appBuild: info?["CFBundleVersion"] as? String ?? "unknown",
      startedAt: now)
  }

  /// The step's result. A step added to the checklist after this report was
  /// saved has none yet, and reads as not recorded.
  func result(for stepID: String) -> DeviceQAStepResult {
    results.first { $0.stepID == stepID } ?? DeviceQAStepResult(stepID: stepID)
  }

  mutating func record(
    _ outcome: DeviceQAOutcome, for stepID: String, readouts: DeviceQAReadouts?, at date: Date = Date()
  ) {
    update(stepID, at: date) {
      $0.outcome = outcome
      $0.recordedAt = date
      $0.readouts = readouts
    }
  }

  mutating func setNotes(_ notes: String, for stepID: String, at date: Date = Date()) {
    guard result(for: stepID).notes != notes else { return }
    update(stepID, at: date) { $0.notes = notes }
  }

  private mutating func update(_ stepID: String, at date: Date, _ change: (inout DeviceQAStepResult) -> Void) {
    if let index = results.firstIndex(where: { $0.stepID == stepID }) {
      change(&results[index])
    } else {
      var added = DeviceQAStepResult(stepID: stepID)
      change(&added)
      results.append(added)
    }
    updatedAt = date
  }

  /// Steps of the current checklist with an outcome.
  var recordedCount: Int {
    DeviceQAChecklist.steps.filter { result(for: $0.id).outcome != nil }.count
  }

  var failedCount: Int {
    DeviceQAChecklist.steps.filter { result(for: $0.id).outcome == .fail }.count
  }

  /// Where to resume: the first step with no outcome. Nil when every step
  /// has one.
  var firstUnrecordedIndex: Int? {
    DeviceQAChecklist.steps.firstIndex { result(for: $0.id).outcome == nil }
  }
}

extension HeadPosition {
  /// A short label for the Device QA readout.
  var deviceQALabel: String {
    switch self {
    case .faceNotDetected: "No face"
    case .tooClose: "Too close"
    case .tooFar: "Too far"
    case .offCenter: "Off centre"
    case .centered: "Centred"
    }
  }
}
#endif
