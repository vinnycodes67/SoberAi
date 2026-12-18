import SwiftUI

/// The type scale.
///
/// ## The typeface
///
/// SF Pro, the system face. Every token is a system text style with a weight,
/// so Dynamic Type, Bold Text and the system's optical sizes all work without
/// any code here.
///
/// ## The scale
///
/// Apple's own ramp (34 / 22 / 17 / 16 / 15 / 13 / 12 / 11).
///
/// Each token is defined by **role**, not appearance. A row title is
/// `headline` on every screen; a group heading is `caption` on every screen.
/// The same job always draws the same token, so nothing drifts screen to
/// screen.
///
/// ## Hierarchy
///
/// All text is full ink. What separates a headline from its supporting line is
/// size and weight: heavy for the sentence a screen exists to say, semibold
/// for anything that titles something, medium or regular for what explains it.
enum DSFont {

  // MARK: - Display
  // One per screen at most. Two things in display type means neither is the
  // focus.

  /// 56 heavy, tabular. The one figure that *is* the content.
  static let figureLarge = Font.system(size: 56, weight: .heavy).monospacedDigit()
  /// 34 heavy. The sentence a screen exists to say.
  static let hero = Font.system(.largeTitle, weight: .heavy)
  /// 22 bold. A section that opens a new idea.
  static let title = Font.system(.title2, weight: .bold)

  // MARK: - Content

  /// 17 semibold. A row title, a button, a nav title.
  static let headline = Font.system(.headline, weight: .semibold)
  /// 17 regular. Running copy.
  static let body = Font.system(.body)
  /// 16 medium. Supporting copy under a headline or inside a card.
  static let callout = Font.system(.callout, weight: .medium)
  /// 16 semibold. Supporting copy on the header, where white on orange needs
  /// the extra weight to stay readable.
  static let calloutStrong = Font.system(.callout, weight: .semibold)
  /// 15 medium. The second line beneath a row title.
  static let subheadline = Font.system(.subheadline, weight: .medium)
  /// 15 semibold. A small label that titles something, where `headline` would
  /// be too heavy for its place in the page.
  static let subheadlineStrong = Font.system(.subheadline, weight: .semibold)

  // MARK: - Metadata
  // Genuinely peripheral text. A screen set mostly in these has its hierarchy
  // upside down.

  /// 13 regular. Timestamps, footnotes, limitations.
  static let footnote = Font.system(.footnote)
  /// 13 semibold. A footnote carrying weight, such as a tag or a chip.
  static let footnoteStrong = Font.system(.footnote, weight: .semibold)
  /// 12 regular. Dense sentence-case labels.
  static let caption2 = Font.system(.caption)
  /// 11 semibold, uppercase. Group headings, via `DSEyebrow`.
  static let caption = Font.system(.caption2, weight: .semibold)

}

extension View {
  /// Display type needs tightening; SF sets loose at large heavy sizes. Body
  /// text is left alone, because tracking hurts reading.
  func dsHeroTracking() -> some View { tracking(-0.8) }
  func dsTitleTracking() -> some View { tracking(-0.35) }

  /// Leading for running copy, read by someone tired.
  func dsReadingLine() -> some View {
    lineSpacing(3).fixedSize(horizontal: false, vertical: true)
  }

  /// A system font at a size the text styles do not offer, still scaled by
  /// Dynamic Type. For the header headline and the stat figures only; every
  /// other piece of text uses a `DSFont` token.
  func dsDisplayFont(
    size: CGFloat, weight: Font.Weight = .heavy, relativeTo style: Font.TextStyle = .largeTitle
  ) -> some View {
    modifier(DSDisplayFontModifier(size: size, weight: weight, style: style))
  }
}

private struct DSDisplayFontModifier: ViewModifier {
  @ScaledMetric private var size: CGFloat
  private let weight: Font.Weight

  init(size: CGFloat, weight: Font.Weight, style: Font.TextStyle) {
    _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    self.weight = weight
  }

  func body(content: Content) -> some View {
    content.font(.system(size: size, weight: weight))
  }
}

/// An uppercase group heading. The only uppercase text in the system, used at
/// most once or twice per screen: set everywhere, it stops being structure and
/// becomes a tic.
struct DSEyebrow: View {
  let text: String
  var tint: Color = DSPalette.textPrimary

  init(_ text: String, tint: Color = DSPalette.textPrimary) {
    self.text = text
    self.tint = tint
  }

  var body: some View {
    Text(text.uppercased())
      .font(DSFont.caption)
      .tracking(0.7)
      .foregroundStyle(tint)
  }
}
