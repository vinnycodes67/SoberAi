import Foundation

/// Where a Guardian would send a car or drive to: the person's latest Circle
/// location, which exists only while they have chosen to share it.
struct GuardianPickupPoint: Equatable, Sendable {
  let latitude: Double
  let longitude: Double
  let accuracyMeters: Double
  let capturedAt: Date
}

/// Whether there is a location good enough to send a car to.
enum GuardianPickupAvailability: Equatable, Sendable {
  /// Recent and precise enough to use as it is.
  case current(GuardianPickupPoint)
  /// Shared, but old or imprecise: the Guardian should confirm before a car
  /// is sent. The links still work, because they can move the pin.
  case needsConfirming(GuardianPickupPoint)
  /// The person is not sharing a location. A help request never carries one.
  case notShared
}

/// Links that open another app with the person's shared location filled in,
/// so a Guardian can book a ride from their own account or drive there.
///
/// Sober never books, pays for, or tracks a ride, and sends nothing to Uber,
/// Lyft or Apple itself: the link opens on the Guardian's phone only when
/// they tap it. The location comes from Circle sharing, never from the help
/// request, which still says only that help is needed.
enum GuardianRideLinks {
  /// ENGINEERING GUESS: a location older than this may no longer be where the
  /// person is, so the Guardian is told to confirm it first.
  static let maximumPickupAgeSeconds: TimeInterval = 10 * 60
  /// ENGINEERING GUESS: a wider accuracy radius than this can put the pin on
  /// the wrong street.
  static let maximumPickupAccuracyMeters = 100.0

  static func availability(
    sharing: GuardianLocationSharingSnapshot?, now: Date = Date()
  ) -> GuardianPickupAvailability {
    guard let sharing, sharing.enabled, let location = sharing.latestLocation,
      let capturedAt = location.capturedDate,
      (-90...90).contains(location.latitude), (-180...180).contains(location.longitude)
    else { return .notShared }
    let point = GuardianPickupPoint(
      latitude: location.latitude,
      longitude: location.longitude,
      accuracyMeters: location.horizontalAccuracyMeters,
      capturedAt: capturedAt
    )
    let age = now.timeIntervalSince(capturedAt)
    let isCurrent = age <= maximumPickupAgeSeconds
      && location.horizontalAccuracyMeters >= 0
      && location.horizontalAccuracyMeters <= maximumPickupAccuracyMeters
    return isCurrent ? .current(point) : .needsConfirming(point)
  }

  /// Uber's documented universal link: `m.uber.com/looking` with the pickup
  /// as a JSON object (developer.uber.com, "Introduction to Deep Links",
  /// read 17 December 2026). The drop-off is left for the Guardian to set.
  /// Sent without a `client_id`, which Uber lists but Sober does not have;
  /// **not yet tapped on a phone.**
  static func uber(pickup: GuardianPickupPoint, personName: String) -> URL? {
    let location: [String: Any] = [
      "latitude": rounded(pickup.latitude),
      "longitude": rounded(pickup.longitude),
      "addressLine1": "\(personName)’s shared location",
    ]
    guard let json = try? JSONSerialization.data(withJSONObject: location, options: [.sortedKeys]),
      let text = String(data: json, encoding: .utf8)
    else { return nil }
    var components = URLComponents(string: "https://m.uber.com/looking")
    components?.queryItems = [URLQueryItem(name: "pickup", value: text)]
    return components?.url
  }

  /// Lyft's universal link with a pickup coordinate. **Written from memory:**
  /// Lyft's developer site could not be reached to confirm the format, so
  /// this must be tapped on a phone before anyone relies on it.
  static func lyft(pickup: GuardianPickupPoint) -> URL? {
    var components = URLComponents(string: "https://lyft.com/ride")
    components?.queryItems = [
      URLQueryItem(name: "id", value: "lyft"),
      URLQueryItem(name: "pickup[latitude]", value: coordinateText(pickup.latitude)),
      URLQueryItem(name: "pickup[longitude]", value: coordinateText(pickup.longitude)),
    ]
    return components?.url
  }

  /// Driving directions in Apple Maps from wherever the Guardian is.
  static func drivingDirections(to pickup: GuardianPickupPoint) -> URL? {
    var components = URLComponents(string: "https://maps.apple.com/")
    components?.queryItems = [
      URLQueryItem(
        name: "daddr",
        value: "\(coordinateText(pickup.latitude)),\(coordinateText(pickup.longitude))"),
      URLQueryItem(name: "dirflg", value: "d"),
    ]
    return components?.url
  }

  /// "3 minutes ago", for telling the Guardian how old the location is.
  static func ageText(of pickup: GuardianPickupPoint, now: Date = Date()) -> String {
    let seconds = max(0, now.timeIntervalSince(pickup.capturedAt))
    if seconds < 45 { return "just now" }
    if seconds < 120 { return "1 minute ago" }
    if seconds < 60 * 60 { return "\(Int(seconds / 60)) minutes ago" }
    if seconds < 2 * 60 * 60 { return "1 hour ago" }
    return "\(Int(seconds / 3600)) hours ago"
  }

  // Six decimal places is about 10 cm: more than the fix is worth, and a
  // fixed width whatever the phone's region settings.
  private static func coordinateText(_ value: Double) -> String {
    String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
  }

  private static func rounded(_ value: Double) -> Double {
    (value * 1_000_000).rounded() / 1_000_000
  }
}
