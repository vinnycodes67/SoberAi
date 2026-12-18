import MapKit
import SwiftUI

// 0.5s: the street the ride goes to, from Apple Maps, with the orange home pin.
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
  /// Zero when the map runs across the top of a card, which clips it.
  var cornerRadius: CGFloat = DSRadius.medium

  var body: some View {
    Map(initialPosition: .region(region), interactionModes: []) {
      Annotation(placeName, coordinate: coordinate, anchor: .center) {
        DSHomePin()
      }
      .annotationTitles(.hidden)
    }
    .mapStyle(.standard(pointsOfInterest: .excludingAll))
    .mapControlVisibility(.hidden)
    .frame(height: height)
    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Apple Maps view of \(placeName)")
    .accessibilityValue(place.matchedAddress)
  }

  private var coordinate: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
  }

  /// About four blocks across: enough street context to recognise the place.
  private var region: MKCoordinateRegion {
    MKCoordinateRegion(center: coordinate, latitudinalMeters: 700, longitudinalMeters: 700)
  }
}

/// The home pin: orange with a white ring, and a soft halo that breathes.
///
/// Orange because home is where the ride goes, which is the thing this card
/// wants noticed. Under Reduce Motion the halo is still.
struct DSHomePin: View {
  var size: CGFloat = 46

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var pulsing = false
  @State private var breathing = false

  var body: some View {
    ZStack {
      Circle()
        .fill(
          RadialGradient(
            colors: [DSPalette.accent.opacity(0.35), DSPalette.accent.opacity(0)],
            center: .center, startRadius: 0, endRadius: size * 0.75)
        )
        .frame(width: size * 2.1, height: size * 2.1)
        .scaleEffect(breathing ? 1.06 : 0.92)
        .opacity(breathing ? 1 : 0.55)

      if !reduceMotion {
        halo(delay: 0)
        halo(delay: 1.4)
      }

      Circle()
        .fill(
          RadialGradient(
            colors: [Color(dsHex: 0xFF9A55), DSPalette.accent, Color(dsHex: 0xE5501B)],
            center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.62)
        )
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(Color.white, lineWidth: 3).padding(-3))
        .shadow(color: .black.opacity(0.35), radius: 9, y: 8)
      Image(systemName: "house.fill")
        .font(.system(size: size * 0.42, weight: .semibold))
        .foregroundStyle(Color.white)
    }
    .accessibilityHidden(true)
    .onAppear {
      guard !reduceMotion else { return }
      withAnimation(.easeOut(duration: 2.8).repeatForever(autoreverses: false)) { pulsing = true }
      withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
        breathing = true
      }
    }
  }

  private func halo(delay: Double) -> some View {
    Circle()
      .fill(DSPalette.accent.opacity(0.35))
      .frame(width: size + 4, height: size + 4)
      .scaleEffect(pulsing ? 2.6 : 1)
      .opacity(pulsing ? 0 : 0.7)
      .animation(
        .easeOut(duration: 2.8).repeatForever(autoreverses: false).delay(delay), value: pulsing)
  }
}
