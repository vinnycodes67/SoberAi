import CoreGraphics
import XCTest

@testable import SoberInternal

/// Device QA (HANDOFF 2.6e): the checklist, what it records, where it is
/// saved and how it reaches the research export. Internal builds only.
final class DeviceQATests: XCTestCase {
  private var directory: URL!

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("device-qa-tests-\(UUID().uuidString)", isDirectory: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: directory)
  }

  // MARK: - Checklist

  func testTheChecklistWalksHandoffOnePointOneToOnePointTen() throws {
    let steps = DeviceQAChecklist.steps
    XCTAssertEqual(steps.map(\.id), (1...10).map { "1.\($0)" })
    for step in steps {
      XCTAssertFalse(step.title.isEmpty, step.id)
      XCTAssertGreaterThan(step.instruction.count, 20, step.id)
      XCTAssertGreaterThan(step.expected.count, 20, step.id)
      XCTAssertGreaterThan(step.ifWrong.count, 20, step.id)
    }

    // Each step is still a row of HANDOFF section 1.
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let handoff = try String(contentsOf: root.appendingPathComponent("Docs/HANDOFF.md"), encoding: .utf8)
    for step in steps {
      XCTAssertTrue(handoff.contains("\n| \(step.id) |"), "HANDOFF section 1 has no row \(step.id)")
    }
  }

  func testTheChecklistMakesNoClaimItMustNot() {
    // An internal tool, but the same rules: no clinical or roadside framing,
    // and nothing that reads as clearing a person.
    let banned = ["hgn", "field sobriety", "bac", "clinically validated", "safe to drive", "sober"]
    for step in DeviceQAChecklist.steps {
      let text = [step.title, step.instruction, step.expected, step.ifWrong].joined(separator: " ").lowercased()
      let words = Set(text.split { !$0.isLetter }.map(String.init))
      for phrase in banned {
        let found = phrase.contains(" ") ? text.contains(phrase) : words.contains(phrase)
        XCTAssertFalse(found, "\(step.id) says \"\(phrase)\"")
      }
    }
  }

  // MARK: - Recording

  func testRecordingKeepsTheOutcomeNotesAndReadouts() {
    let started = Date(timeIntervalSince1970: 1_800_000_000)
    var report = DeviceQAReport(
      deviceModel: "iPhone16,1", systemVersion: "Version 18.1", appVersion: "1.0", appBuild: "2026110101",
      startedAt: started)
    XCTAssertEqual(report.schemaVersion, DeviceQAReport.currentSchemaVersion)
    XCTAssertEqual(report.results.map(\.stepID), DeviceQAChecklist.steps.map(\.id))
    XCTAssertEqual(report.recordedCount, 0)
    XCTAssertEqual(report.failedCount, 0)
    XCTAssertEqual(report.firstUnrecordedIndex, 0)
    XCTAssertNil(report.result(for: "1.3").outcome)

    let readouts = DeviceQAReadouts(
      facesInView: 1, distanceMetres: 0.41, headPosition: "Centred", frameRate: 59.7,
      liveGazeNoiseDegrees: 0.12, liveSaccadeThreshold: 30, latestCaptureNoiseDegrees: nil,
      latestCalibrationResidualDegrees: 0.6)
    let later = started.addingTimeInterval(90)
    report.record(.pass, for: "1.1", readouts: readouts, at: later)
    report.setNotes("Picture moved right.", for: "1.1", at: later)
    report.record(.fail, for: "1.2", readouts: nil, at: later.addingTimeInterval(60))

    let first = report.result(for: "1.1")
    XCTAssertEqual(first.outcome, .pass)
    XCTAssertEqual(first.notes, "Picture moved right.")
    XCTAssertEqual(first.recordedAt, later)
    XCTAssertEqual(first.readouts, readouts)
    XCTAssertEqual(report.result(for: "1.2").outcome, .fail)
    XCTAssertEqual(report.recordedCount, 2)
    XCTAssertEqual(report.failedCount, 1)
    XCTAssertEqual(report.firstUnrecordedIndex, 2)
    XCTAssertEqual(report.updatedAt, later.addingTimeInterval(60))

    // An answer can be changed, and notes alone do not count as an answer.
    report.record(.pass, for: "1.2", readouts: nil, at: later.addingTimeInterval(120))
    XCTAssertEqual(report.failedCount, 0)
    report.setNotes("Not yet tried.", for: "1.5")
    XCTAssertNil(report.result(for: "1.5").outcome)
    XCTAssertEqual(report.recordedCount, 2)

    for step in DeviceQAChecklist.steps { report.record(.pass, for: step.id, readouts: nil) }
    XCTAssertEqual(report.recordedCount, 10)
    XCTAssertNil(report.firstUnrecordedIndex)
  }

  func testAStepAddedLaterReadsAsNotRecorded() {
    var report = DeviceQAReport(
      deviceModel: "iPhone16,1", systemVersion: "18.1", appVersion: "1.0", appBuild: "1",
      startedAt: Date(timeIntervalSince1970: 0))
    report.results.removeAll { $0.stepID == "1.7" }
    XCTAssertNil(report.result(for: "1.7").outcome)
    XCTAssertEqual(report.firstUnrecordedIndex, 0)
    report.record(.fail, for: "1.7", readouts: nil)
    XCTAssertEqual(report.result(for: "1.7").outcome, .fail)
    XCTAssertEqual(report.results.filter { $0.stepID == "1.7" }.count, 1)
  }

  func testAReportForThisDeviceNamesItsHardwareAndBuild() {
    let report = DeviceQAReport.forThisDevice(now: Date(timeIntervalSince1970: 5))
    XCTAssertFalse(report.deviceModel.isEmpty)
    XCTAssertFalse(report.systemVersion.isEmpty)
    XCTAssertFalse(report.appBuild.isEmpty)
    XCTAssertEqual(report.startedAt, Date(timeIntervalSince1970: 5))
    XCTAssertEqual(report.results.count, DeviceQAChecklist.steps.count)
  }

  // MARK: - Saved locally

  func testResultsAreSavedAsLocalJSONAndReadBack() throws {
    XCTAssertNil(DeviceQAStore.load(from: directory), "nothing saved yet")
    var report = Self.report()
    report.record(.fail, for: "1.4", readouts: DeviceQAReadouts(distanceMetres: 0.22, headPosition: "Too close"))
    report.setNotes("Too close started at 22 cm.", for: "1.4")
    try DeviceQAStore.save(report, to: directory)

    let url = DeviceQAStore.fileURL(in: directory)
    XCTAssertEqual(url.lastPathComponent, "device-qa-v1.json")
    XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    XCTAssertEqual(DeviceQAStore.load(from: directory), report)

    // Plain JSON a person can read: outcome, notes, numbers. Nothing else.
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    XCTAssertEqual(
      Set(object.keys),
      ["schemaVersion", "deviceModel", "systemVersion", "appVersion", "appBuild", "startedAt", "updatedAt", "results"])
    let results = try XCTUnwrap(object["results"] as? [[String: Any]])
    let fourth = try XCTUnwrap(results.first { $0["stepID"] as? String == "1.4" })
    XCTAssertEqual(fourth["outcome"] as? String, "fail")
    XCTAssertEqual(fourth["notes"] as? String, "Too close started at 22 cm.")
    let readouts = try XCTUnwrap(fourth["readouts"] as? [String: Any])
    XCTAssertEqual(Set(readouts.keys), ["distanceMetres", "headPosition"])

    // Saving again replaces it; deleting removes it.
    report.record(.pass, for: "1.4", readouts: nil)
    try DeviceQAStore.save(report, to: directory)
    XCTAssertEqual(DeviceQAStore.load(from: directory)?.result(for: "1.4").outcome, .pass)
    DeviceQAStore.delete(from: directory)
    XCTAssertNil(DeviceQAStore.load(from: directory))
    DeviceQAStore.delete(from: directory)
  }

  func testADamagedOrNewerFileStartsAgainRatherThanFailing() throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: DeviceQAStore.fileURL(in: directory))
    XCTAssertNil(DeviceQAStore.load(from: directory))

    var newer = Self.report()
    newer.schemaVersion = DeviceQAReport.currentSchemaVersion + 1
    try DeviceQAStore.save(newer, to: directory)
    XCTAssertNil(DeviceQAStore.load(from: directory))
  }

  // MARK: - In the research export

  func testResultsTravelInTheResearchExport() async throws {
    let store = ResearchSessionStore(directoryURL: directory)
    // No Device QA yet: the export has no such key at all.
    let before = try await store.exportData(exportedAt: Date(timeIntervalSince1970: 100))
    let beforeObject = try XCTUnwrap(JSONSerialization.jsonObject(with: before) as? [String: Any])
    XCTAssertNil(beforeObject["deviceQA"])

    var report = Self.report()
    report.record(.pass, for: "1.1", readouts: DeviceQAReadouts(facesInView: 1, frameRate: 60))
    report.record(.fail, for: "1.7", readouts: DeviceQAReadouts(facesInView: 1))
    report.setNotes("Count never went above 1.", for: "1.7")
    try DeviceQAStore.save(report, to: directory)

    let payload = try await store.exportPayload(exportedAt: Date(timeIntervalSince1970: 200))
    XCTAssertEqual(payload.deviceQA, report)
    XCTAssertEqual(payload.sessions, [])
    let data = try await store.exportData(exportedAt: Date(timeIntervalSince1970: 200))
    let decoded = try JSONDecoder().decode(ResearchSessionExportPayload.self, from: data)
    XCTAssertEqual(decoded.deviceQA, report)
    let text = try XCTUnwrap(String(data: data, encoding: .utf8))
    XCTAssertTrue(text.contains("Count never went above 1."))

    // An export written before Device QA existed still decodes.
    XCTAssertNil(try JSONDecoder().decode(ResearchSessionExportPayload.self, from: before).deviceQA)

    // "Delete local research data" takes it with everything else.
    _ = try await store.deleteAll()
    XCTAssertNil(DeviceQAStore.load(from: directory))
    let after = try await store.exportPayload(exportedAt: Date(timeIntervalSince1970: 300))
    XCTAssertNil(after.deviceQA)
  }

  func testTheDefaultFileSitsBesideTheResearchSessions() {
    let directory = ResearchSessionStore.defaultDirectoryURL
    XCTAssertEqual(directory.lastPathComponent, "Research")
    XCTAssertEqual(directory.deletingLastPathComponent().lastPathComponent, "Sober")
    XCTAssertEqual(DeviceQAStore.fileURL().deletingLastPathComponent(), directory)
  }

  private static func report() -> DeviceQAReport {
    DeviceQAReport(
      deviceModel: "iPhone16,1", systemVersion: "Version 18.1", appVersion: "1.0", appBuild: "2026110101",
      startedAt: Date(timeIntervalSince1970: 1_800_000_000))
  }
}

/// The live readouts the screen takes from the tracking service. Samples are
/// fed in: the simulator has no TrueDepth camera.
@MainActor
final class DeviceQAReadoutTests: XCTestCase {
  func testLiveGazeNoiseComesFromTheNewestTwoSeconds() throws {
    let service = FaceTrackingService()
    XCTAssertNil(service.liveSteadyNoise(), "nothing captured yet")
    XCTAssertEqual(service.trackedFaceCount, 0)

    service.startCalibration(display: Holder.display)
    // Six seconds looking at one point: five noisy, then one quiet. Only the
    // newest two are read.
    var state: UInt64 = 7
    func gaussian() -> Double {
      func uniform() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
      }
      return (-2 * log(max(uniform(), 1e-12))).squareRoot() * cos(2 * .pi * uniform())
    }
    let sigma = 0.2 / OcularDetailedAnalyzer.degreesPerGazeUnit
    func append(frame: Int, noise: Double) {
      let x = gaussian() * noise
      let y = gaussian() * noise
      service.appendSample(OcularSample(
        timestamp: 50 + Double(frame) / 60, phase: .calibration, targetX: 0.5, targetY: 0.5,
        leftGazeX: x + 0.01, leftGazeY: y, rightGazeX: x - 0.01, rightGazeY: y,
        headX: 0, headY: 0, headZ: 1, blinkLeft: 0.05, blinkRight: 0.05))
    }
    for frame in 0..<180 { append(frame: frame, noise: sigma) }
    let noisy = try XCTUnwrap(service.liveSteadyNoise())
    XCTAssertEqual(noisy.positionRMSDegrees, 0.2 * 2.0.squareRoot(), accuracy: 0.07)
    XCTAssertGreaterThan(noisy.saccadeVelocityThreshold, OcularDetailedAnalyzer.saccadeVelocityThreshold)
    XCTAssertEqual(Double(noisy.intervalCount), 120, accuracy: 3)

    for frame in 180..<360 { append(frame: frame, noise: 0) }
    let quiet = try XCTUnwrap(service.liveSteadyNoise())
    XCTAssertEqual(quiet.positionRMSDegrees, 0, accuracy: 1e-9)
    XCTAssertEqual(quiet.saccadeVelocityThreshold, OcularDetailedAnalyzer.saccadeVelocityThreshold)

    // Leaving the screen pauses the service and the buffer goes with it.
    service.pause()
    XCTAssertNil(service.liveSteadyNoise())
  }

  func testHeadPositionHasAShortLabelForEveryCase() {
    let cases: [HeadPosition] = [
      .faceNotDetected, .tooClose, .tooFar, .offCenter(horizontal: .negative, vertical: nil), .centered,
    ]
    let labels = cases.map(\.deviceQALabel)
    XCTAssertEqual(Set(labels).count, cases.count)
    for label in labels { XCTAssertLessThanOrEqual(label.count, 12) }
  }
}
