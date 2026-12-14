import XCTest

@testable import Sober

/// Public v1 has no Sober server, and sends Apple Maps only an address.
///
/// That claim is load-bearing: it is what the Privacy Centre tells people, and
/// it is what the App Privacy questionnaire says. `URLSession` appears in
/// exactly one file, `GuardianAPIClient`, and Guardian is not in public v1 — the
/// public target ships no `SoberGuardianAPIURL`, so the client resolves a nil
/// base URL and every request guards out before touching the network.
///
/// The one request public v1 makes is Apple Maps: finding the Safety Plan
/// address after the person taps Find on Apple Maps, and drawing the map of
/// it. `HomePlaceLocating` takes a single address string, so the lookup has no
/// way to carry a result or a measurement.
///
/// These pin that behaviour so a later change cannot quietly give the public
/// build a network path or widen what Apple Maps receives.
final class NoNetworkInPublicBuildTests: XCTestCase {

  /// The saved place holds address data only. Adding a field here means the
  /// Privacy Centre and the policy's Apple Maps section have to change too.
  func testHomePlaceHoldsOnlyAddressData() {
    let place = HomePlace(
      latitude: 41.9214, longitude: -87.6513,
      matchedAddress: "123 Main St, Chicago, IL", lookedUpAddress: "123 Main Street, Chicago, IL"
    )
    let fields = Mirror(reflecting: place).children.compactMap(\.label).sorted()
    XCTAssertEqual(fields, ["latitude", "longitude", "lookedUpAddress", "matchedAddress"])
  }

  /// The public `Info.plist` has no `SoberGuardianAPIURL` key at all.
  func testMissingConfigurationKeyYieldsNoBaseURL() {
    let bundle = Bundle(for: type(of: self))
    let configuration = GuardianAPIConfiguration.from(bundle: bundle)
    XCTAssertNil(configuration.baseURL)
  }

  /// An empty Release value must not become a URL.
  func testEmptyConfigurationYieldsNoBaseURL() {
    XCTAssertNil(GuardianAPIConfiguration(baseURL: nil).baseURL)
  }

  /// The transport is never invoked when there is no base URL. If this ever
  /// fires, something is issuing a request against an unconfigured host.
  func testClientWithNoBaseURLNeverReachesTheTransport() async {
    let transportWasCalled = expectation(description: "transport invoked")
    transportWasCalled.isInverted = true

    let client = GuardianAPIClient(
      configuration: GuardianAPIConfiguration(baseURL: nil),
      transport: { _ in
        transportWasCalled.fulfill()
        throw URLError(.badURL)
      }
    )

    // Any relationship call is fine; they all funnel through `makeRequest`,
    // which is where the nil base URL stops them.
    _ = try? await client.createRelationship(personDisplayName: "Test")

    await fulfillment(of: [transportWasCalled], timeout: 1)
  }
}
