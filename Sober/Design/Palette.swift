import SwiftUI

/// Compatibility shim mapping the original palette onto `DSPalette`.
///
/// Every name here resolves to a DesignKit value, so screens written against
/// the old vocabulary inherit the canonical colour without being rewritten.
/// The three attention names map to `accentInk`, the orange that stays
/// readable as text in light mode; in dark mode it is the same orange as
/// before.
///
/// New code should reference `DSPalette` directly. This exists to retire, and
/// it shrinks every time a screen is properly migrated.
enum Palette {

  /// Was cyan, and named the primary *action*. In DesignKit that role is the
  /// single orange, which means attention and nothing else.
  static let primary = DSPalette.accentInk
  /// Was a desaturated cyan used for inactive rules and dim text.
  static let secondary = DSPalette.textMuted
  /// Was magenta. Collapses onto the same orange: this system has exactly one
  /// attention colour, and two competing accents is the thing it forbids.
  static let accent = DSPalette.accentInk

  static let cardBackground = DSPalette.surface
  static let surface = DSPalette.background
  static let textPrimary = DSPalette.textPrimary
  static let textSecondary = DSPalette.textSecondary

  /// Decorative hues from the old chart/item ramp. Nothing in the system may
  /// carry meaning through colour except the accent, so these are now grey.
  static let item0 = DSPalette.textMuted
  static let item2 = DSPalette.textSecondary
  static let item3 = DSPalette.textMuted

  /// There is no separate warning colour. A caution and a primary action are
  /// both "look here", and the palette has one way to say that.
  static let warning = DSPalette.accentInk

  /// Flat. The gradient it replaces was three cyan stops; DesignKit's ground is
  /// a single colour.
  static let backgroundGradient = LinearGradient(
    colors: [DSPalette.background, DSPalette.background],
    startPoint: .top,
    endPoint: .bottom
  )
}
