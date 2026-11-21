import XCTest

@testable import Sober

/// The lateral hold (exploratory) and Device QA exist in internal builds only
/// (HANDOFF 2.6d, 2.6e). This bundle tests the public target, so these check
/// the boundary from the outside; the features' own tests are in
/// `SoberInternalTests`.
final class InternalOnlyBoundaryTests: XCTestCase {
  /// A source scan, because the failure mode is a line added outside the
  /// `#if`: the app still builds and every other test still passes.
  func testEveryMentionInTheAppIsBehindInternalBuild() throws {
    try assertOnlyBehindInternalBuild(["lateralhold", "lateral hold"], atLeast: 20, name: "the lateral hold")
  }

  /// Device QA (HANDOFF 2.6e) is an internal tool too.
  func testEveryMentionOfDeviceQAIsBehindInternalBuild() throws {
    try assertOnlyBehindInternalBuild(["deviceqa", "device qa"], atLeast: 20, name: "Device QA")
  }

  private func assertOnlyBehindInternalBuild(
    _ needles: [String], atLeast expected: Int, name: String,
    file: StaticString = #filePath, line: UInt = #line
  ) throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let sources = root.appendingPathComponent("Sober")
    let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    var scanned = 0
    var mentions = 0
    for case let url as URL in enumerator where url.pathExtension == "swift" {
      scanned += 1
      let source = try String(contentsOf: url, encoding: .utf8)
      // One entry per open `#if`: true while inside an INTERNAL_BUILD branch.
      var blocks: [Bool] = []
      for (number, text) in source.components(separatedBy: "\n").enumerated() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#if ") {
          blocks.append(trimmed == "#if INTERNAL_BUILD")
        } else if trimmed.hasPrefix("#elseif") || trimmed == "#else" {
          if !blocks.isEmpty { blocks[blocks.count - 1] = false }
        } else if trimmed == "#endif" {
          if !blocks.isEmpty { blocks.removeLast() }
        }
        let lowered = text.lowercased()
        guard needles.contains(where: lowered.contains) else { continue }
        mentions += 1
        XCTAssertTrue(
          blocks.contains(true),
          "\(url.lastPathComponent):\(number + 1) mentions \(name) outside #if INTERNAL_BUILD",
          file: file, line: line)
      }
    }
    XCTAssertGreaterThan(scanned, 50, "the scan did not find the app's sources", file: file, line: line)
    XCTAssertGreaterThan(mentions, expected, "the scan did not find \(name)", file: file, line: line)
  }

  /// The public build's record has no such field, and reads past one in a
  /// record an internal build wrote.
  func testThePublicRecordHasNoSuchFieldAndIgnoresOne() throws {
    let samples = (0..<Int(OcularProtocolSchedule.totalDuration * 60)).map { frame -> OcularSample in
      let elapsed = (Double(frame) + 0.5) / 60
      let target = OcularProtocolSchedule.target(at: elapsed)
      return OcularSample(
        timestamp: elapsed, phase: target.phase, targetX: target.x, targetY: target.y,
        leftGazeX: -0.25 * (target.x - 0.5) + 0.01, leftGazeY: 0.25 * (target.y - 0.5),
        rightGazeX: -0.25 * (target.x - 0.5) - 0.01, rightGazeY: 0.25 * (target.y - 0.5),
        headX: 0, headY: 0, headZ: 1, blinkLeft: 0.05, blinkRight: 0.05)
    }
    let detailed = try XCTUnwrap(OcularDetailedAnalyzer().analyze(
      samples: samples, variant: .full, blinkCount: 0, blinkRatePerMinute: nil))
    let data = try JSONEncoder().encode(detailed)
    var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertNil(object["lateralHold"])

    object["lateralHold"] = [
      "version": 1, "gazeSource": "calibrated", "saccadeVelocityThreshold": 30,
      "left": ["coverage": 1, "saccadeCount": 7, "velocitySignReversals": 14, "driftRMSDegrees": 0.4],
    ]
    let decoded = try JSONDecoder().decode(
      OcularDetailedMetrics.self, from: JSONSerialization.data(withJSONObject: object))
    XCTAssertEqual(decoded, detailed)
  }
}
