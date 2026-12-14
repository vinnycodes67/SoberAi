import CoreLocation
import MapKit

/// Finds the Safety Plan's drop-off address on Apple Maps.
///
/// This is the public build's only network request, and it runs only after the
/// person taps Find on Apple Maps. The input is the address string and nothing
/// else, so the lookup cannot carry a name, a contact, a result, or a
/// measurement. It never reads the device's location and needs no permission.
@MainActor
protocol HomePlaceLocating {
  func locate(address: String) async throws -> HomePlace?
}

enum HomePlaceLookupError: Error, Equatable {
  /// Apple Maps answered, but found no address that matches.
  case notFound
  /// Apple Maps could not be reached or refused the request.
  case unavailable
}

@MainActor
struct AppleMapsHomePlaceLocator: HomePlaceLocating {
  func locate(address: String) async throws -> HomePlace? {
    let query = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return nil }

    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = query
    request.resultTypes = .address

    let response: MKLocalSearch.Response
    do {
      response = try await MKLocalSearch(request: request).start()
    } catch let error as MKError where error.code == .placemarkNotFound {
      throw HomePlaceLookupError.notFound
    } catch {
      throw HomePlaceLookupError.unavailable
    }

    guard let item = response.mapItems.first,
      let matched = Self.matchedAddress(of: item),
      Self.isPlausibleMatch(query: query, matchedAddress: matched)
    else { throw HomePlaceLookupError.notFound }
    let coordinate = Self.coordinate(of: item)
    guard CLLocationCoordinate2DIsValid(coordinate) else { throw HomePlaceLookupError.notFound }

    return HomePlace(
      latitude: coordinate.latitude,
      longitude: coordinate.longitude,
      matchedAddress: matched,
      lookedUpAddress: query
    )
  }

  /// Apple Maps search is fuzzy: given nonsense, it still returns somewhere.
  /// A map is only useful if it shows the place the ride goes, so a result
  /// that does not share the typed house number counts as not found. With no
  /// number, it must share at least one real word, such as the street name.
  nonisolated static func isPlausibleMatch(query: String, matchedAddress: String) -> Bool {
    let matchedTokens = Set(tokens(in: matchedAddress))
    let queryTokens = tokens(in: query)
    if let houseNumber = queryTokens.first(where: { $0.first?.isNumber == true }) {
      return matchedTokens.contains(houseNumber)
    }
    return queryTokens.contains { $0.count >= 4 && matchedTokens.contains($0) }
  }

  private nonisolated static func tokens(in text: String) -> [String] {
    text.lowercased()
      .components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { !$0.isEmpty }
  }

  private static func coordinate(of item: MKMapItem) -> CLLocationCoordinate2D {
    if #available(iOS 26.0, *) {
      return item.location.coordinate
    }
    return item.placemark.coordinate
  }

  private static func matchedAddress(of item: MKMapItem) -> String? {
    let address: String?
    if #available(iOS 26.0, *) {
      address = item.address?.fullAddress
    } else {
      address = item.placemark.title
    }
    let trimmed = address?
      .replacingOccurrences(of: "\n", with: ", ")
      .split(separator: " ", omittingEmptySubsequences: true)
      .joined(separator: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return (trimmed?.isEmpty ?? true) ? nil : trimmed
  }
}
