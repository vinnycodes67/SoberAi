import CryptoKit
import XCTest

@testable import Sober

/// Ride links, Guardian replies and random check-in windows: the pure rules
/// and what goes over the wire. Nothing here needs a relay or a second phone.
final class GuardianHelpResponseTests: XCTestCase {
  private static let now = ISO8601DateFormatter().date(from: "2026-08-06T03:00:00Z")!

  // MARK: - Pickup location

  func testAPickupNeedsALocationThePersonIsSharingNow() {
    let fresh = Self.sharing(secondsOld: 120, accuracy: 18)
    guard case let .current(point) = GuardianRideLinks.availability(sharing: fresh, now: Self.now) else {
      return XCTFail("A two-minute-old, 18 m location is current")
    }
    XCTAssertEqual(point.latitude, 41.881832)
    XCTAssertEqual(point.accuracyMeters, 18)

    XCTAssertEqual(GuardianRideLinks.availability(sharing: nil, now: Self.now), .notShared)
    XCTAssertEqual(
      GuardianRideLinks.availability(
        sharing: GuardianLocationSharingSnapshot(enabled: true, updatedAt: nil, latestLocation: nil),
        now: Self.now),
      .notShared)
    // Sharing was turned off: a location still in the snapshot is not used.
    XCTAssertEqual(
      GuardianRideLinks.availability(
        sharing: GuardianLocationSharingSnapshot(
          enabled: false, updatedAt: nil, latestLocation: fresh.latestLocation),
        now: Self.now),
      .notShared)
  }

  func testAnOldOrImpreciseLocationMustBeConfirmedFirst() {
    for (secondsOld, accuracy, label) in [
      (GuardianRideLinks.maximumPickupAgeSeconds + 1, 18.0, "old"),
      (60.0, GuardianRideLinks.maximumPickupAccuracyMeters + 1, "imprecise"),
      (60.0, -1.0, "no accuracy"),
    ] {
      guard case .needsConfirming = GuardianRideLinks.availability(
        sharing: Self.sharing(secondsOld: secondsOld, accuracy: accuracy), now: Self.now)
      else { return XCTFail("\(label) should need confirming") }
    }
    guard case .current = GuardianRideLinks.availability(
      sharing: Self.sharing(
        secondsOld: GuardianRideLinks.maximumPickupAgeSeconds,
        accuracy: GuardianRideLinks.maximumPickupAccuracyMeters),
      now: Self.now)
    else { return XCTFail("Exactly at both limits is still current") }
  }

  func testOutOfRangeCoordinatesNeverBecomeAPickup() {
    let bad = GuardianLocationSharingSnapshot(
      enabled: true, updatedAt: nil,
      latestLocation: GuardianSharedLocationSnapshot(
        latitude: 141.8, longitude: -87.6, horizontalAccuracyMeters: 10,
        capturedAt: ISO8601DateFormatter().string(from: Self.now)))
    XCTAssertEqual(GuardianRideLinks.availability(sharing: bad, now: Self.now), .notShared)
  }

  // MARK: - Links

  func testTheUberLinkCarriesOnlyThePickupSpot() throws {
    let url = try XCTUnwrap(GuardianRideLinks.uber(pickup: Self.pickup, personName: "Sam"))
    let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
    XCTAssertEqual(components.scheme, "https")
    XCTAssertEqual(components.host, "m.uber.com")
    XCTAssertEqual(components.path, "/looking")
    XCTAssertEqual(components.queryItems?.map(\.name), ["pickup"])
    let json = try XCTUnwrap(components.queryItems?.first?.value)
    let object = try XCTUnwrap(
      try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    XCTAssertEqual(Set(object.keys), ["latitude", "longitude", "addressLine1"])
    XCTAssertEqual(try XCTUnwrap(object["latitude"] as? Double), 41.881832, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(object["longitude"] as? Double), -87.623177, accuracy: 1e-9)
    XCTAssertEqual(object["addressLine1"] as? String, "Sam’s shared location")
  }

  func testLyftAndMapsLinksUsePlainDecimalCoordinates() throws {
    let lyft = try XCTUnwrap(GuardianRideLinks.lyft(pickup: Self.pickup))
    let lyftItems = try XCTUnwrap(URLComponents(url: lyft, resolvingAgainstBaseURL: false)?.queryItems)
    XCTAssertEqual(lyft.host, "lyft.com")
    XCTAssertEqual(lyft.path, "/ride")
    XCTAssertEqual(lyftItems.first { $0.name == "id" }?.value, "lyft")
    XCTAssertEqual(lyftItems.first { $0.name == "pickup[latitude]" }?.value, "41.881832")
    XCTAssertEqual(lyftItems.first { $0.name == "pickup[longitude]" }?.value, "-87.623177")

    let maps = try XCTUnwrap(GuardianRideLinks.drivingDirections(to: Self.pickup))
    let mapItems = try XCTUnwrap(URLComponents(url: maps, resolvingAgainstBaseURL: false)?.queryItems)
    XCTAssertEqual(maps.host, "maps.apple.com")
    XCTAssertEqual(mapItems.first { $0.name == "daddr" }?.value, "41.881832,-87.623177")
    XCTAssertEqual(mapItems.first { $0.name == "dirflg" }?.value, "d")
  }

  func testLocationAgeReadsInPlainWords() {
    func age(_ seconds: TimeInterval) -> String {
      GuardianRideLinks.ageText(
        of: GuardianPickupPoint(
          latitude: 0, longitude: 0, accuracyMeters: 10,
          capturedAt: Self.now.addingTimeInterval(-seconds)),
        now: Self.now)
    }
    XCTAssertEqual(age(10), "just now")
    XCTAssertEqual(age(90), "1 minute ago")
    XCTAssertEqual(age(60 * 12), "12 minutes ago")
    XCTAssertEqual(age(60 * 90), "1 hour ago")
    XCTAssertEqual(age(60 * 60 * 5), "5 hours ago")
    XCTAssertEqual(age(-30), "just now", "A clock a little ahead never reads as negative")
  }

  // MARK: - Replies

  func testAReplyDecodesAndAnOlderRelayOrNewChoiceIsHandled() throws {
    func alert(_ guardian: String) throws -> GuardianAlertSnapshot {
      try JSONDecoder().decode(GuardianAlertEnvelope.self, from: Self.alertJSON(guardian: guardian)).alert
    }
    XCTAssertNil(try alert(#"{"acknowledgedAt":null}"#).guardian.response)
    XCTAssertNil(try alert(#"{"acknowledgedAt":null,"response":null}"#).guardian.response)
    XCTAssertEqual(
      try alert(#"{"acknowledgedAt":"2026-08-05T12:01:00.000Z","response":"sendingRide"}"#).guardian.response,
      .sendingRide)
    // A reply this build does not know still decodes, and reads as plain help.
    let future = try alert(#"{"acknowledgedAt":"2026-08-05T12:01:00.000Z","response":"walkingOver"}"#)
    XCTAssertEqual(future.guardian.response, .unknown)
    XCTAssertEqual(future.guardian.response?.personText, "Your Guardian confirmed they’re helping.")
  }

  func testEveryReplyHasItsOwnWordsAndNoneNamesAResult() {
    XCTAssertEqual(GuardianHelpResponse.choices, [.pickingUp, .sendingRide, .callMe])
    let texts = GuardianHelpResponse.choices.flatMap { [$0.guardianLabel, $0.personText] }
    XCTAssertEqual(Set(texts).count, texts.count)
    for text in texts {
      for banned in ["sober", "safe", "pass", "fail", "impair", "drunk", "BAC"] {
        XCTAssertFalse(text.localizedCaseInsensitiveContains(banned), "\(text) / \(banned)")
      }
    }
  }

  func testAcknowledgmentSendsTheReplyOnlyWhenOneIsChosen() async throws {
    let bodies = BodyLog()
    let client = GuardianAPIClient(
      configuration: .init(baseURL: URL(string: "https://guardian.example.test")!),
      transport: { request in
        bodies.append(try XCTUnwrap(request.httpBody))
        XCTAssertTrue(request.url!.path.hasSuffix("/acknowledgment"))
        return (
          Self.alertJSON(guardian: #"{"acknowledgedAt":"2026-08-05T12:01:00.000Z","response":"pickingUp"}"#),
          Self.httpResponse(status: 200)
        )
      }
    )
    let eventID = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"
    _ = try await client.acknowledge(session: Self.guardianSession, eventID: eventID)
    let replied = try await client.acknowledge(
      session: Self.guardianSession, eventID: eventID, response: .pickingUp)
    _ = try await client.acknowledge(session: Self.guardianSession, eventID: eventID, response: .unknown)

    let sent = try bodies.all.map {
      try XCTUnwrap(try JSONSerialization.jsonObject(with: $0) as? [String: String])
    }
    XCTAssertEqual(sent, [
      ["action": "helping"],
      ["action": "helping", "response": "pickingUp"],
      ["action": "helping"],
    ])
    XCTAssertEqual(replied.alert.guardian.response, .pickingUp)
  }

  // MARK: - Random window

  func testAProposalNamesAWindowOnlyWhenOneIsChosen() async throws {
    let bodies = BodyLog()
    let client = GuardianAPIClient(
      configuration: .init(baseURL: URL(string: "https://guardian.example.test")!),
      transport: { request in
        bodies.append(try XCTUnwrap(request.httpBody))
        return (Self.planJSON(window: #","windowMinutes":120"#), Self.httpResponse(status: 202))
      }
    )
    for window in [0, 120] {
      _ = try await client.proposeCheckInPlan(
        session: Self.guardianSession, localTime: "22:30",
        timeZoneIdentifier: "America/Chicago", condition: .always, graceMinutes: 15,
        windowMinutes: window)
    }
    let sent = try bodies.all.map {
      try XCTUnwrap(try JSONSerialization.jsonObject(with: $0) as? [String: Any])
    }
    // A fixed time is exactly the body an older relay accepts.
    XCTAssertNil(sent[0]["windowMinutes"])
    XCTAssertEqual(sent[0].count, 7)
    XCTAssertEqual(sent[1]["windowMinutes"] as? Int, 120)
    XCTAssertEqual(sent[1]["localTime"] as? String, "22:30")
  }

  func testAPlanFromAnOlderRelayIsAFixedTime() throws {
    let old = try JSONDecoder().decode(GuardianCheckInPlanEnvelope.self, from: Self.planJSON(window: "")).checkInPlan
    XCTAssertNil(old.windowMinutes)
    XCTAssertFalse(old.isRandomWindow)
    XCTAssertNil(old.windowDescription)

    let zero = try JSONDecoder().decode(
      GuardianCheckInPlanEnvelope.self, from: Self.planJSON(window: #","windowMinutes":0"#)).checkInPlan
    XCTAssertFalse(zero.isRandomWindow)

    let windowed = try JSONDecoder().decode(
      GuardianCheckInPlanEnvelope.self, from: Self.planJSON(window: #","windowMinutes":120"#)).checkInPlan
    XCTAssertTrue(windowed.isRandomWindow)
    XCTAssertNotNil(windowed.windowDescription)
  }

  func testTheRandomMinuteIsStableSpreadAndInsideTheWindow() {
    let plan = Self.plan(window: 180)
    var offsets: [Int] = []
    for day in 1...200 {
      let id = String(format: "plan3-2026%04d-2230", day)
      let offset = GuardianCheckInDueEvaluator.windowOffsetMinutes(plan: plan, occurrenceID: id)
      XCTAssertEqual(
        offset, GuardianCheckInDueEvaluator.windowOffsetMinutes(plan: plan, occurrenceID: id),
        "The same day always gives the same minute")
      XCTAssertTrue((0...180).contains(offset))
      offsets.append(offset)
    }
    // Not one repeated time, and not bunched at either end of the window.
    XCTAssertGreaterThan(Set(offsets).count, 100)
    XCTAssertGreaterThan(offsets.filter { $0 < 60 }.count, 35)
    XCTAssertGreaterThan(offsets.filter { $0 >= 120 }.count, 35)

    // Another proposal for the same window lands on different minutes.
    var other = plan
    other = Self.plan(window: 180, proposalID: "bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee")
    let otherOffsets = (1...200).map {
      GuardianCheckInDueEvaluator.windowOffsetMinutes(
        plan: other, occurrenceID: String(format: "plan3-2026%04d-2230", $0))
    }
    XCTAssertNotEqual(offsets, otherOffsets)

    XCTAssertEqual(
      GuardianCheckInDueEvaluator.windowOffsetMinutes(plan: Self.plan(window: 0), occurrenceID: "plan3-20260805-2230"),
      0)
  }

  func testARandomCheckInIsDueAtItsMinuteAndKeepsTheRelayID() throws {
    let plan = Self.plan(window: 180)
    // 10:30 PM on 5 August in Chicago is 03:30Z on 6 August.
    let windowOpens = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-06T03:30:00Z"))
    let offset = GuardianCheckInDueEvaluator.windowOffsetMinutes(plan: plan, occurrenceID: "plan3-20260805-2230")
    let dueAt = windowOpens.addingTimeInterval(TimeInterval(offset * 60))

    guard case let .upcoming(before) = GuardianCheckInDueEvaluator.evaluate(
      plan: plan, now: dueAt.addingTimeInterval(-30), homeIsConfigured: false)
    else { return XCTFail("Not due before its minute") }
    XCTAssertEqual(before.id, "plan3-20260805-2230")
    XCTAssertEqual(before.dueAt, dueAt)

    guard case let .due(after) = GuardianCheckInDueEvaluator.evaluate(
      plan: plan, now: dueAt.addingTimeInterval(30), homeIsConfigured: false)
    else { return XCTFail("Due once its minute arrives") }
    XCTAssertEqual(after.id, "plan3-20260805-2230")
    XCTAssertEqual(after.graceEndsAt, dueAt.addingTimeInterval(15 * 60))

    let completed = Self.plan(
      window: 180,
      completion: GuardianCheckInCompletion(occurrenceId: after.id, completedAt: "2026-08-06T05:00:00.000Z"))
    guard case .completed = GuardianCheckInDueEvaluator.evaluate(
      plan: completed, now: dueAt.addingTimeInterval(30), homeIsConfigured: false)
    else { return XCTFail("Completion is recorded against the same ID") }
  }

  func testACheckInThatRunsPastMidnightStillBelongsToItsNight() throws {
    let plan = Self.plan(window: 180)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
    // Find a night whose minute falls after midnight (more than 90 minutes in).
    var found: (id: String, dueAt: Date, midnight: Date)?
    for day in 1...28 {
      let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: 22, minute: 30)))
      let id = String(format: "plan3-202609%02d-2230", day)
      let offset = GuardianCheckInDueEvaluator.windowOffsetMinutes(plan: plan, occurrenceID: id)
      if offset > 100 {
        found = (id, start.addingTimeInterval(TimeInterval(offset * 60)), start.addingTimeInterval(90 * 60))
        break
      }
    }
    let night = try XCTUnwrap(found, "Some night in the month falls after midnight")

    guard case let .upcoming(waiting) = GuardianCheckInDueEvaluator.evaluate(
      plan: plan, now: night.midnight.addingTimeInterval(60), homeIsConfigured: false)
    else { return XCTFail("Just after midnight, last night's check-in is still ahead") }
    XCTAssertEqual(waiting.id, night.id)
    XCTAssertEqual(waiting.dueAt, night.dueAt)

    guard case let .due(due) = GuardianCheckInDueEvaluator.evaluate(
      plan: plan, now: night.dueAt.addingTimeInterval(60), homeIsConfigured: false)
    else { return XCTFail("It becomes due after midnight under last night's ID") }
    XCTAssertEqual(due.id, night.id)

    // Once its grace has ended, the next night's check-in is the one ahead.
    guard case let .upcoming(next) = GuardianCheckInDueEvaluator.evaluate(
      plan: plan, now: night.dueAt.addingTimeInterval(16 * 60), homeIsConfigured: false)
    else { return XCTFail("After the grace period the next night is upcoming") }
    XCTAssertNotEqual(next.id, night.id)
    XCTAssertGreaterThan(next.dueAt, night.dueAt)
  }

  func testQueuedRemindersAreTheNextNightsInOrderAndInsideTheirWindows() throws {
    let plan = Self.plan(window: 120)
    let occurrences = GuardianCheckInDueEvaluator.upcomingOccurrences(plan: plan, from: Self.now, count: 14)
    XCTAssertEqual(occurrences.count, 14)
    XCTAssertEqual(Set(occurrences.map(\.id)).count, 14)
    XCTAssertEqual(occurrences.map(\.dueAt), occurrences.map(\.dueAt).sorted())
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
    for occurrence in occurrences {
      XCTAssertGreaterThan(occurrence.dueAt, Self.now)
      let time = calendar.dateComponents([.hour, .minute], from: occurrence.dueAt)
      let minutes = (time.hour ?? 0) * 60 + (time.minute ?? 0)
      // 10:30 PM to 12:30 AM.
      XCTAssertTrue(minutes >= 22 * 60 + 30 || minutes <= 30, "\(minutes)")
    }
    XCTAssertTrue(
      GuardianCheckInDueEvaluator.upcomingOccurrences(plan: plan, from: Self.now, count: 0).isEmpty)

    // A fixed plan gives the same time every night.
    let fixed = GuardianCheckInDueEvaluator.upcomingOccurrences(plan: Self.plan(window: 0), from: Self.now, count: 3)
    XCTAssertEqual(fixed.count, 3)
    XCTAssertEqual(fixed[1].dueAt.timeIntervalSince(fixed[0].dueAt), 24 * 60 * 60)
  }

  // MARK: - Fixtures

  private static let pickup = GuardianPickupPoint(
    latitude: 41.8818324, longitude: -87.6231768, accuracyMeters: 18, capturedAt: now)

  private static let guardianSession = GuardianSession(
    role: .guardian,
    relationshipID: "rel_test123",
    capabilityID: "rcap_guardian123",
    privateKey: P256.Signing.PrivateKey().rawRepresentation,
    inviteCode: nil,
    activeEventID: nil
  )

  private static func sharing(secondsOld: TimeInterval, accuracy: Double) -> GuardianLocationSharingSnapshot {
    GuardianLocationSharingSnapshot(
      enabled: true,
      updatedAt: nil,
      latestLocation: GuardianSharedLocationSnapshot(
        latitude: 41.881832, longitude: -87.623177, horizontalAccuracyMeters: accuracy,
        capturedAt: ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsOld))))
  }

  private static func plan(
    window: Int,
    proposalID: String = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee",
    completion: GuardianCheckInCompletion? = nil
  ) -> GuardianCheckInPlanSnapshot {
    GuardianCheckInPlanSnapshot(
      proposalId: proposalID,
      version: 3,
      state: .active,
      cadence: "daily",
      localTime: "22:30",
      timeZoneIdentifier: "America/Chicago",
      condition: .always,
      graceMinutes: 15,
      windowMinutes: window,
      proposedAt: "2026-08-05T15:00:00.000Z",
      decidedAt: "2026-08-05T15:05:00.000Z",
      lastCompletion: completion
    )
  }

  private static func planJSON(window: String) -> Data {
    Data("""
      {"checkInPlan":{"proposalId":"aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee","version":3,"state":"pendingPersonConsent","cadence":"daily","localTime":"22:30","timeZoneIdentifier":"America/Chicago","condition":"always","graceMinutes":15\(window),"proposedAt":"2026-08-05T15:00:00.000Z","decidedAt":null,"lastCompletion":null},"requestId":"req_test"}
      """.utf8)
  }

  private static func alertJSON(guardian: String) -> Data {
    let eventID = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"
    return Data("""
      {"alert":{"requestedEventId":"\(eventID)","canonicalEventId":"\(eventID)","workflowState":"guardianAcknowledged","personActionState":"guardianConfirmed","version":2,"createdAt":"2026-08-05T12:00:00.000Z","updatedAt":"2026-08-05T12:01:00.000Z","expiresAt":"2026-08-06T12:00:00.000Z","guardian":\(guardian),"nextPollAfterMilliseconds":2000},"requestId":"req_test"}
      """.utf8)
  }

  private static func httpResponse(status: Int) -> HTTPURLResponse {
    HTTPURLResponse(
      url: URL(string: "https://guardian.example.test")!, statusCode: status,
      httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]
    )!
  }
}

private final class BodyLog: @unchecked Sendable {
  private let lock = NSLock()
  private var bodies: [Data] = []

  func append(_ body: Data) {
    lock.lock()
    defer { lock.unlock() }
    bodies.append(body)
  }

  var all: [Data] {
    lock.lock()
    defer { lock.unlock() }
    return bodies
  }
}
