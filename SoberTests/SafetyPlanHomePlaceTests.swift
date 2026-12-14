import XCTest

@testable import Sober

/// The Apple Maps place is a picture of where the ride goes, so it must never
/// outlive the address it was found for, and older saved plans must still load.
final class SafetyPlanHomePlaceTests: XCTestCase {

  private let address = "123 Main Street, Chicago, IL"

  private func place(for lookedUp: String) -> HomePlace {
    HomePlace(
      latitude: 41.9214, longitude: -87.6513,
      matchedAddress: "123 Main St, Chicago, IL 60614", lookedUpAddress: lookedUp
    )
  }

  func testPlaceIsConfirmedForTheAddressItWasFoundFor() {
    let plan = SafetyPlan(homeAddress: "  \(address) ", homePlace: place(for: address))
    XCTAssertEqual(plan.confirmedHomePlace, place(for: address))
  }

  /// Editing the address after a lookup must drop the map, or Home would show
  /// one place while the ride button goes somewhere else.
  func testEditingTheAddressRetiresThePlace() {
    var plan = SafetyPlan(homeAddress: address, homePlace: place(for: address))
    plan.homeAddress = "500 Lake Shore Drive, Chicago, IL"
    XCTAssertNil(plan.confirmedHomePlace)
  }

  func testClearingTheAddressRetiresThePlace() {
    var plan = SafetyPlan(homeAddress: address, homePlace: place(for: address))
    plan.homeAddress = "   "
    XCTAssertNil(plan.confirmedHomePlace)
  }

  func testPlaceSurvivesSaving() throws {
    let plan = SafetyPlan(homeLabel: "Home", homeAddress: address, homePlace: place(for: address))
    let decoded = try JSONDecoder().decode(SafetyPlan.self, from: JSONEncoder().encode(plan))
    XCTAssertEqual(decoded, plan)
    XCTAssertEqual(decoded.confirmedHomePlace, place(for: address))
  }

  /// A plan saved before Apple Maps existed has no `homePlace` key.
  func testPlanSavedBeforeAppleMapsStillLoads() throws {
    let legacy = Data(#"{"homeAddress":"123 Main Street, Chicago, IL","preferredRide":"Uber"}"#.utf8)
    let decoded = try JSONDecoder().decode(SafetyPlan.self, from: legacy)
    XCTAssertEqual(decoded.trimmedHomeAddress, address)
    XCTAssertNil(decoded.homePlace)
    XCTAssertNil(decoded.confirmedHomePlace)
  }

  /// No lookup, no key: a plan that never used Apple Maps saves exactly as before.
  func testPlanWithoutPlaceWritesNoPlaceKey() throws {
    let data = try JSONEncoder().encode(SafetyPlan(homeAddress: address))
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertNil(object["homePlace"])
  }

  // MARK: Apple Maps match plausibility

  /// Real answer from Apple Maps for a real address.
  func testMatchingHouseNumberIsAccepted() {
    XCTAssertTrue(
      AppleMapsHomePlaceLocator.isPlausibleMatch(
        query: "2045 N Lincoln Park West, Chicago, IL",
        matchedAddress: "2045 N Lincoln Park W, Chicago, IL 60614, United States"))
  }

  /// Real answer from Apple Maps for nonsense input: a place near DFW airport.
  /// Showing it would put the wrong home on the map.
  func testFuzzyMatchElsewhereIsRejected() {
    XCTAssertFalse(
      AppleMapsHomePlaceLocator.isPlausibleMatch(
        query: "zzqx 99999 nowhere street qqq",
        matchedAddress: "Crossunder No 3 Rd, Grapevine, TX 75261, United States"))
  }

  func testDifferentHouseNumberIsRejected() {
    XCTAssertFalse(
      AppleMapsHomePlaceLocator.isPlausibleMatch(
        query: "123 Main Street, Chicago, IL",
        matchedAddress: "1230 S Main St, Chicago, IL 60605, United States"))
  }

  func testNamedPlaceWithoutNumberNeedsASharedWord() {
    XCTAssertTrue(
      AppleMapsHomePlaceLocator.isPlausibleMatch(
        query: "Wrigley Field, Chicago",
        matchedAddress: "Wrigley Field, 1060 W Addison St, Chicago, IL 60613"))
    XCTAssertFalse(
      AppleMapsHomePlaceLocator.isPlausibleMatch(
        query: "qqqq zzzz",
        matchedAddress: "Crossunder No 3 Rd, Grapevine, TX 75261"))
  }

  /// The ride link is unchanged by the place: it still carries the typed address.
  func testRideLinkStillUsesTheTypedAddress() throws {
    let plan = SafetyPlan(homeAddress: address, preferredRide: "Uber", homePlace: place(for: address))
    let text = try XCTUnwrap(plan.rideURL).absoluteString
    XCTAssertTrue(text.contains("123%20Main%20Street"), text)
  }
}
