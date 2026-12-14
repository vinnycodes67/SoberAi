import MapKit
import SwiftUI

// 0.5s: the street the ride goes to, from Apple Maps, with one quiet home pin.
// User: someone about to get home, or setting up where home is.
// Emotional intent: "that's my place" recognition. Not tracking: it never shows
// where the phone is, only the address the person saved.
/// A still Apple Maps view of the Safety Plan's confirmed place.
///
/// It is not interactive, so it never captures a scroll gesture, and it shows
/// no user location, so it needs no permission. MapKit draws its own Apple Maps
/// attribution and Legal link, which must stay visible: do not cover the
/// bottom-left corner.
struct DSHomePlaceMap: View {
  let place: HomePlace
  let placeName: String
  var height: CGFloat = 132

  var body: some View {
    Map(initialPosition: .region(region), interactionModes: []) {
      Annotation(placeName, coordinate: coordinate, anchor: .center) {
        pin
      }
      .annotationTitles(.hidden)
    }
    .mapStyle(.standard(pointsOfInterest: .excludingAll))
    .mapControlVisibility(.hidden)
    .frame(height: height)
    .clipShape(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
        .strokeBorder(DSPalette.separator, lineWidth: 1)
    )
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Apple Maps view of \(placeName)")
    .accessibilityValue(place.matchedAddress)
  }

  /// White, not orange: the pin marks a place, not attention or an action.
  private var pin: some View {
    ZStack {
      Circle()
        .fill(DSPalette.textPrimary)
        .frame(width: 34, height: 34)
        .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
      Image(systemName: "house.fill")
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(DSPalette.background)
    }
    .overlay(Circle().strokeBorder(DSPalette.background.opacity(0.9), lineWidth: 2.5))
  }

  private var coordinate: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
  }

  /// About four blocks across: enough street context to recognise the place.
  private var region: MKCoordinateRegion {
    MKCoordinateRegion(center: coordinate, latitudinalMeters: 700, longitudinalMeters: 700)
  }
}
