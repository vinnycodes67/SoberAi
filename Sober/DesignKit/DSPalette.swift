import SwiftUI
import UIKit

/// Warm paper or near-black, full-ink type, and one orange.
///
/// Light and dark both, following the system setting. Every colour here is a
/// pair, and the pair is chosen against its own ground.
///
/// The orange still carries one meaning: **attention**. It fills the header on
/// Home and on a "Changes detected" result, it marks a measure that fell
/// outside someone's usual range, and it is the home pin. Nothing else is
/// coloured. There is no green anywhere, because the product never signals
/// that anyone is clear to drive.
///
/// Type is full ink. Hierarchy comes from size and weight, never from grey:
/// the only grey text in the app is an unselected tab.
///
/// The eye tasks stay on the dark ground whatever the system setting. Screen
/// brightness moves the measurement, so `ScreeningFlowView` locks the dark
/// scheme and the dark `background` below is unchanged from the value every
/// stored baseline was recorded on.
///
/// Contrast, measured: ink on paper 16.1:1, ink on a card 18.2:1, orange ink
/// 5.2:1 on paper and 4.6:1 on its own wash. White on the orange header is
/// 3.0:1 at its lightest point, the large-text minimum, so nothing smaller
/// than 16 pt semibold sits on it. The header is a shade deeper than the
/// approved prototype (which measured 2.5:1 at the top) for that reason.
enum DSPalette {

  // MARK: - Grounds

  /// The page. Dark is the ground the eye tasks were recorded on: do not
  /// change it without treating it as a change to the measurement.
  static let background = Color(dsLight: 0xF3F1ED, dark: 0x0B0B0C)
  /// A card, a grouped row, a field.
  static let surface = Color(dsLight: 0xFFFFFF, dark: 0x1A1A20)
  /// A soft fill that reads on the page and on a card alike: a secondary
  /// button, an empty meter segment, a pressed row. Translucent on purpose, so
  /// one value works on both grounds.
  static let surfaceRaised = Color(
    dsLight: 0x16151A, lightAlpha: 0.065, dark: 0xFFFFFF, darkAlpha: 0.09)

  // MARK: - Text

  /// Ink. Every label in the app.
  static let textPrimary = Color(dsLight: 0x16151A, dark: 0xF5F4F1)
  /// Ink. Kept as a name so supporting copy still says what it is; it no
  /// longer has a colour of its own. Set it lighter in weight or smaller.
  static let textSecondary = textPrimary
  /// Ink, as above.
  static let textMuted = textPrimary
  /// An unselected tab. The only grey text in the app, and too low in
  /// contrast for anything a person has to read.
  static let idle = Color(dsLight: 0x9A97A0, dark: 0x77757E)

  // MARK: - Lines

  static let separator = Color(
    dsLight: 0x16151A, lightAlpha: 0.10, dark: 0xF5F4F1, darkAlpha: 0.11)

  // MARK: - Attention

  /// The orange, as a fill: header, pin, progress, a filled meter segment.
  /// Never text on a light ground; use `accentInk` for that.
  static let accent = Color(dsHex: 0xFF6B1F)
  /// Orange you can read: text and icons that mean attention. A deeper shade
  /// on paper; on the dark ground it is the same orange as ever, so the eye
  /// tasks' chrome did not change when light mode arrived.
  static let accentInk = Color(dsLight: 0xB53A08, dark: 0xFF6B1F)
  /// Content placed on a filled accent surface that is not the header.
  static let onAccent = Color(dsHex: 0x0B0B0C)
  /// A wash for a block or a tag that needs lifting without a border.
  static let accentWash = Color(
    dsLight: 0xFF6B1F, lightAlpha: 0.13, dark: 0xFF6B1F, darkAlpha: 0.18)

  // MARK: - Primary action
  //
  // The main button is ink, not orange: black on paper, white on near-black.
  // On the orange header it is white with an orange-red label instead, via
  // `DSHeaderButtonStyle`.

  static let primaryFill = Color(dsLight: 0x16151A, dark: 0xFFFFFF)
  static let onPrimary = Color(dsLight: 0xFFFFFF, dark: 0x16151A)

  // MARK: - Header

  /// Text and marks on a header, orange or graphite.
  static let onHeader = Color.white
  /// The label of the white button on the orange header.
  static let headerButtonLabel = Color(dsHex: 0xE5501B)
  /// Top, 58%, bottom.
  static let headerOrange: [Color] = [
    Color(dsLight: 0xF86524, dark: 0xEE6A28),
    Color(dsLight: 0xF45A1E, dark: 0xE8571F),
    Color(dsLight: 0xE2481A, dark: 0xCF4418),
  ]
  static let headerGraphite: [Color] = [
    Color(dsLight: 0x3B3A44, dark: 0x2E2D36),
    Color(dsLight: 0x25242B, dark: 0x1B1A20),
  ]

  // MARK: - Navigation layer

  /// The tab bar's tint over its material.
  static let glass = Color(
    dsLight: 0xFFFFFF, lightAlpha: 0.72, dark: 0x1C1C22, darkAlpha: 0.70)
  /// The pill behind the selected tab.
  static let tabSelection = Color(
    dsLight: 0x16151A, lightAlpha: 0.08, dark: 0xFFFFFF, darkAlpha: 0.12)

  // MARK: - Measurement state
  //
  // Only "outside usual" is coloured. The other two states are told apart by
  // their tag's shape (soft fill or outline), not by a colour.

  static let withinRange = textPrimary
  /// Could not be read. Never orange, because an absent reading is not a
  /// finding.
  static let unmeasured = textPrimary

  // MARK: - People
  //
  // Initials on the ride card. Told apart by hue only; none is green.

  static let avatarTints: [Color] = [
    Color(dsHex: 0x3D7DF0), Color(dsHex: 0xE8457B), Color(dsHex: 0x7A5AF0),
  ]
}

extension Color {
  /// Local hex initialiser, named so it cannot clash with any other the app
  /// may already define.
  init(dsHex hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255)
  }

  /// A colour that follows light and dark mode.
  init(dsLight light: UInt32, lightAlpha: CGFloat = 1, dark: UInt32, darkAlpha: CGFloat = 1) {
    self.init(
      uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
          ? UIColor(dsHex: dark, alpha: darkAlpha)
          : UIColor(dsHex: light, alpha: lightAlpha)
      })
  }
}

extension UIColor {
  fileprivate convenience init(dsHex hex: UInt32, alpha: CGFloat) {
    self.init(
      red: CGFloat((hex >> 16) & 0xFF) / 255,
      green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255,
      alpha: alpha)
  }
}
