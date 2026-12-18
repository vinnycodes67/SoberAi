import CryptoKit
import Foundation

enum GuardianRole: String, Codable, Sendable {
  case person
  case guardian
}

enum GuardianRelationshipState: String, Codable, Sendable {
  case pendingGuardian
  case active
  case revoked
  case expired
  case unknown

  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer().decode(String.self)
    self = Self(rawValue: value) ?? .unknown
  }
}

enum GuardianPersonActionState: String, Codable, Sendable {
  case requestingHelp
  case guardianConfirmed
  case actNow
  case unknown

  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer().decode(String.self)
    self = Self(rawValue: value) ?? .unknown
  }
}

enum GuardianAlertPresentationState: Equatable, Sendable {
  case notRequired
  case preview
  case notConfigured
  case requestingHelp
  case guardianConfirmed
  case actNow
}

struct GuardianSession: Codable, Equatable, Sendable {
  let role: GuardianRole
  let relationshipID: String
  let capabilityID: String
  let privateKey: Data
  var inviteCode: String?
  var activeEventID: String?
}

struct GuardianRelationshipSnapshot: Codable, Equatable, Sendable {
  let relationshipId: String
  let state: GuardianRelationshipState
  let role: GuardianRole
  let personDisplayName: String
  let activatedAt: String?
  let expiresAt: String
  let guardianReachability: String
  let guardianCapabilityId: String?
  let expiryWarning: GuardianRelationshipExpiryWarning?
  let consents: [GuardianConsentSnapshot]?
}

struct GuardianRelationshipExpiryWarning: Codable, Equatable, Sendable {
  let state: String
  let startedAt: String
  let expiresAt: String

  var expirationDate: Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: expiresAt) ?? ISO8601DateFormatter().date(from: expiresAt)
  }
}

struct GuardianConsentSnapshot: Codable, Equatable, Sendable {
  let consentId: String
  let role: GuardianRole
  let documentVersion: String
  let documentDigest: String
  let acceptedAt: String
  let locale: String
  let appVersion: String
  let withdrawnAt: String?
}

/// What a Guardian says they are doing about a help request. Fixed choices
/// only, so a reply can never carry a location, a result, or free text.
enum GuardianHelpResponse: String, Codable, Sendable {
  case pickingUp
  case sendingRide
  case callMe
  case unknown

  /// The replies a Guardian can choose, in the order they are offered.
  static let choices: [GuardianHelpResponse] = [.pickingUp, .sendingRide, .callMe]

  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer().decode(String.self)
    self = Self(rawValue: value) ?? .unknown
  }

  /// The Guardian's own button.
  var guardianLabel: String {
    switch self {
    case .pickingUp: "I’m coming to get you"
    case .sendingRide: "I’m sending a ride"
    case .callMe: "Call me"
    case .unknown: "I’m helping"
    }
  }

  /// What the person who asked for help reads.
  var personText: String {
    switch self {
    case .pickingUp: "Your Guardian is coming to get you. Stay where you are."
    case .sendingRide: "Your Guardian is sending a ride to you. Stay where you are."
    case .callMe: "Your Guardian asked you to call them now."
    case .unknown: "Your Guardian confirmed they’re helping."
    }
  }

  var symbol: String {
    switch self {
    case .pickingUp: "car.fill"
    case .sendingRide: "car.side.fill"
    case .callMe: "phone.fill"
    case .unknown: "hand.raised.fill"
    }
  }
}

struct GuardianAlertSnapshot: Codable, Equatable, Sendable {
  struct GuardianStatus: Codable, Equatable, Sendable {
    let acknowledgedAt: String?
    /// Nil until the Guardian picks a reply, and from a relay that predates
    /// replies.
    var response: GuardianHelpResponse? = nil
  }

  let requestedEventId: String
  let canonicalEventId: String
  let workflowState: String
  let personActionState: GuardianPersonActionState
  let version: Int
  let createdAt: String
  let updatedAt: String
  let expiresAt: String
  let guardian: GuardianStatus
  let nextPollAfterMilliseconds: Int
}

struct GuardianSetupResult: Sendable {
  let session: GuardianSession
  let relationship: GuardianRelationshipSnapshot?
}

struct GuardianRelationshipEnvelope: Decodable, Sendable {
  let relationship: GuardianRelationshipSnapshot
  let activeAlert: GuardianAlertSnapshot?
  let checkInPlan: GuardianCheckInPlanSnapshot?
  let locationSharing: GuardianLocationSharingSnapshot?
}

struct GuardianAlertEnvelope: Decodable, Sendable {
  let alert: GuardianAlertSnapshot
}

enum GuardianCheckInCondition: String, Codable, CaseIterable, Sendable {
  case always
  case awayFromHome

  var title: String {
    switch self {
    case .always: "Every day"
    case .awayFromHome: "Only when away from Home"
    }
  }
}

enum GuardianCheckInPlanState: String, Codable, Sendable {
  case pendingPersonConsent
  case active
  case declined
  case unknown

  init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer().decode(String.self)
    self = Self(rawValue: value) ?? .unknown
  }
}

struct GuardianCheckInCompletion: Codable, Equatable, Sendable {
  let occurrenceId: String
  let completedAt: String
}

struct GuardianCheckInPlanSnapshot: Codable, Equatable, Sendable {
  let proposalId: String
  let version: Int
  let state: GuardianCheckInPlanState
  let cadence: String
  let localTime: String
  let timeZoneIdentifier: String
  let condition: GuardianCheckInCondition
  let graceMinutes: Int
  /// Above zero, the check-in falls at a different minute each day between
  /// `localTime` and `localTime + windowMinutes`
  /// (`GuardianCheckInDueEvaluator.windowOffsetMinutes`). Nil or zero is a
  /// fixed time, and what a relay that predates windows sends.
  var windowMinutes: Int? = nil
  let proposedAt: String
  let decidedAt: String?
  let lastCompletion: GuardianCheckInCompletion?

  var displayTime: String { Self.displayTime(minutesAfterStart: 0, of: self) ?? localTime }

  var isRandomWindow: Bool { (windowMinutes ?? 0) > 0 }

  /// "10:00 PM to 1:00 AM" for a random plan, nil for a fixed time. A random
  /// plan never shows its time for the day, to either person.
  var windowDescription: String? {
    guard isRandomWindow, let end = Self.displayTime(minutesAfterStart: windowMinutes ?? 0, of: self)
    else { return nil }
    return "\(displayTime) to \(end)"
  }

  private static func displayTime(minutesAfterStart: Int, of plan: Self) -> String? {
    guard let components = plan.timeComponents else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = plan.timeZone ?? .current
    guard let start = calendar.date(from: components) else { return nil }
    return start.addingTimeInterval(TimeInterval(minutesAfterStart * 60))
      .formatted(date: .omitted, time: .shortened)
  }

  var timeZone: TimeZone? { TimeZone(identifier: timeZoneIdentifier) }

  var timeComponents: DateComponents? {
    let values = localTime.split(separator: ":")
    guard values.count == 2, let hour = Int(values[0]), let minute = Int(values[1]) else {
      return nil
    }
    return DateComponents(hour: hour, minute: minute)
  }
}

struct GuardianCheckInPlanEnvelope: Decodable, Sendable {
  let checkInPlan: GuardianCheckInPlanSnapshot
}

struct GuardianSharedLocationSnapshot: Codable, Equatable, Sendable {
  let latitude: Double
  let longitude: Double
  let horizontalAccuracyMeters: Double
  let capturedAt: String

  var capturedDate: Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: capturedAt) ?? ISO8601DateFormatter().date(from: capturedAt)
  }
}

struct GuardianLocationSharingSnapshot: Codable, Equatable, Sendable {
  let enabled: Bool
  let updatedAt: String?
  let latestLocation: GuardianSharedLocationSnapshot?
}

struct GuardianLocationSharingEnvelope: Decodable, Sendable {
  let locationSharing: GuardianLocationSharingSnapshot
}

struct GuardianCheckInOccurrence: Equatable, Sendable {
  let id: String
  let dueAt: Date
  let graceEndsAt: Date
}

enum GuardianCheckInEvaluation: Equatable, Sendable {
  case inactive
  case upcoming(GuardianCheckInOccurrence)
  case needsHome(GuardianCheckInOccurrence)
  case needsLocation(GuardianCheckInOccurrence)
  case locationUncertain(GuardianCheckInOccurrence)
  case due(GuardianCheckInOccurrence)
  case completed(GuardianCheckInOccurrence)
  case waivedAtHome(GuardianCheckInOccurrence)
}

enum GuardianCheckInDueEvaluator {
  static let homeRadiusMeters = 200.0

  static func evaluate(
    plan: GuardianCheckInPlanSnapshot?,
    now: Date = Date(),
    homeIsConfigured: Bool,
    distanceFromHomeMeters: Double? = nil,
    locationAccuracyMeters: Double? = nil
  ) -> GuardianCheckInEvaluation {
    guard let plan, plan.state == .active,
      let zone = plan.timeZone,
      let time = plan.timeComponents,
      let hour = time.hour,
      let minute = time.minute
    else { return .inactive }

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    guard let today = occurrence(plan: plan, onDayOf: now, hour: hour, minute: minute, calendar: calendar)
    else { return .inactive }
    // A late occurrence can run past midnight (a window from 10 PM to 1 AM, or
    // a grace period that crosses it). Until its grace ends it is still the
    // one that counts, not tonight's.
    var occurrence = today
    if now < today.dueAt,
      let dayBefore = calendar.date(byAdding: .day, value: -1, to: now),
      let previous = self.occurrence(
        plan: plan, onDayOf: dayBefore, hour: hour, minute: minute, calendar: calendar),
      now <= previous.graceEndsAt
    {
      occurrence = previous
    }
    guard now >= occurrence.dueAt else { return .upcoming(occurrence) }
    if plan.lastCompletion?.occurrenceId == occurrence.id { return .completed(occurrence) }

    switch plan.condition {
    case .always:
      return .due(occurrence)
    case .awayFromHome:
      guard homeIsConfigured else { return .needsHome(occurrence) }
      guard let distanceFromHomeMeters else { return .needsLocation(occurrence) }
      guard let locationAccuracyMeters, locationAccuracyMeters >= 0 else {
        return .locationUncertain(occurrence)
      }
      if distanceFromHomeMeters + locationAccuracyMeters <= homeRadiusMeters {
        return .waivedAtHome(occurrence)
      }
      if distanceFromHomeMeters - locationAccuracyMeters > homeRadiusMeters {
        return .due(occurrence)
      }
      return .locationUncertain(occurrence)
    }
  }

  /// The plan's check-in for the calendar day `day` falls on, in the plan's
  /// time zone. Its ID names that day and the plan's start time, so a random
  /// window does not change the ID the relay already accepts.
  static func occurrence(
    plan: GuardianCheckInPlanSnapshot,
    onDayOf day: Date,
    hour: Int,
    minute: Int,
    calendar: Calendar
  ) -> GuardianCheckInOccurrence? {
    guard let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else {
      return nil
    }
    let id = occurrenceID(plan: plan, start: start, calendar: calendar)
    let offset = windowOffsetMinutes(plan: plan, occurrenceID: id)
    let dueAt = start.addingTimeInterval(TimeInterval(offset * 60))
    return GuardianCheckInOccurrence(
      id: id,
      dueAt: dueAt,
      graceEndsAt: dueAt.addingTimeInterval(TimeInterval(plan.graceMinutes * 60))
    )
  }

  /// The next `count` check-ins that are still ahead of `now`, soonest first.
  /// Used to queue reminders for a random plan, whose time differs each day.
  static func upcomingOccurrences(
    plan: GuardianCheckInPlanSnapshot, from now: Date, count: Int
  ) -> [GuardianCheckInOccurrence] {
    guard let zone = plan.timeZone, let time = plan.timeComponents,
      let hour = time.hour, let minute = time.minute, count > 0
    else { return [] }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    var found: [GuardianCheckInOccurrence] = []
    // Start a day back: last night's window can still be ahead after midnight.
    for dayOffset in -1...(count + 1) where found.count < count {
      guard let day = calendar.date(byAdding: .day, value: dayOffset, to: now),
        let occurrence = occurrence(plan: plan, onDayOf: day, hour: hour, minute: minute, calendar: calendar),
        occurrence.dueAt > now
      else { continue }
      found.append(occurrence)
    }
    return found
  }

  /// How many minutes after the window opens this occurrence falls: the same
  /// answer on every device and every launch, spread evenly over the window.
  ///
  /// It is derived from the proposal ID and the day, not drawn at random,
  /// because there is no push delivery yet: the person's own phone has to
  /// know the minute ahead of time to queue the reminder. The app never
  /// shows it, but it is not a secret from someone who inspects their phone.
  static func windowOffsetMinutes(plan: GuardianCheckInPlanSnapshot, occurrenceID: String) -> Int {
    guard let window = plan.windowMinutes, window > 0 else { return 0 }
    let digest = SHA256.hash(data: Data("\(plan.proposalId)|\(occurrenceID)".utf8))
    let value = digest.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    return Int(value % UInt64(window + 1))
  }

  private static func occurrenceID(
    plan: GuardianCheckInPlanSnapshot,
    start: Date,
    calendar: Calendar
  ) -> String {
    let components = calendar.dateComponents([.year, .month, .day], from: start)
    return String(
      format: "plan%d-%04d%02d%02d-%@",
      plan.version,
      components.year ?? 0,
      components.month ?? 0,
      components.day ?? 0,
      plan.localTime.replacingOccurrences(of: ":", with: "")
    )
  }
}

enum GuardianAPIError: LocalizedError, Equatable, Sendable {
  case missingConfiguration
  case invalidInvite
  case invalidResponse
  case relationshipUnavailable
  case alertUnavailable
  case server(code: String, retryable: Bool)

  var errorDescription: String? {
    switch self {
    case .missingConfiguration:
      "Guardian Mode needs a relay URL in this build."
    case .invalidInvite:
      "That invite is invalid, expired, or already used."
    case .invalidResponse:
      "Guardian Mode received an unreadable response."
    case .relationshipUnavailable:
      "This Guardian relationship is no longer available."
    case .alertUnavailable:
      "That Guardian help request is no longer available."
    case let .server(_, retryable):
      retryable
        ? "Guardian Mode is temporarily unavailable. Try again."
        : "The Guardian request could not be completed."
    }
  }
}
