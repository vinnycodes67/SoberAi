import SwiftUI

// DesignKit
// =========
//
// The visual system for Sober. Every type here is prefixed `DS`.
//
// The rules it encodes, in short (the full set is in DESIGN.md):
//
//   1. Warm paper in light mode, near-black in dark, and full-ink type.
//      Hierarchy is size and weight, never grey.
//   2. One orange that means "attention": the header on Home and on a
//      "Changes detected" result, an out-of-range measure, the home pin.
//      Never green.
//   3. Every dimension comes from `DSSpace` or `DSRadius`.
//   4. Type is chosen by *role*, not by look. A row title is
//      `DSFont.headline` on every screen, so nothing drifts.
//   5. Cards are white (or raised graphite) with one soft shadow. Glass is
//      for the floating tab bar only.

/// Spacing. These are the only legal values; a layout needing something
/// between two of them is usually solving the wrong problem.
enum DSSpace {
  /// 4. Between a label and the value it names.
  static let xxs: CGFloat = 4
  /// 8. Inside a tightly related pair.
  static let xs: CGFloat = 8
  /// 12. Between rows in a group.
  static let sm: CGFloat = 12
  /// 16. Standard internal padding.
  static let md: CGFloat = 16
  /// 20. The screen margin.
  static let margin: CGFloat = 20
  /// 24. Card padding, and the gap between blocks of one idea.
  static let lg: CGFloat = 24
  /// 32. Between distinct sections.
  static let xl: CGFloat = 32
  /// 48. Between unrelated regions.
  static let xxl: CGFloat = 48
  /// Bottom clearance for content sitting under the floating tab bar.
  static let tabBarClearance: CGFloat = 116
}

/// Corner radii, chosen by the size of the thing being drawn.
enum DSRadius {
  /// 10. Chips and badges.
  static let small: CGFloat = 10
  /// 14. Buttons and inline controls.
  static let medium: CGFloat = 14
  /// 22. Cards and sheets.
  static let large: CGFloat = 22
  /// 36. The bottom corners of the header.
  static let header: CGFloat = 36
}

/// Touch targets. 44 is Apple's floor. The primary action is larger because
/// it is pressed by someone tired, in poor light, in a hurry.
enum DSHit {
  static let minimum: CGFloat = 44
  static let control: CGFloat = 52
  static let primary: CGFloat = 56
}

/// Motion. It confirms that something happened and shows where things came
/// from; it never celebrates a result. Every use checks Reduce Motion and
/// falls back to a short fade.
enum DSMotion {
  /// 0.18s. A press, a toggle.
  static let quick = Animation.easeOut(duration: 0.18)
  /// 0.28s. A value changing, a section appearing.
  static let standard = Animation.easeInOut(duration: 0.28)
  /// 0.2s. What every movement becomes under Reduce Motion.
  static let reducedFade = Animation.linear(duration: 0.2)
  /// 0.8s. The header sweeping down when a screen opens.
  static let sweep = Animation.timingCurve(0.7, 0, 0.25, 1, duration: 0.8)
  /// The tab pill gliding, a segment filling: a little overshoot, then rest.
  static let glide = Animation.spring(duration: 0.38, bounce: 0.24)

  /// Content settling into place after the header: fast in, long landing.
  static func settle(delay: Double = 0) -> Animation {
    Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.6).delay(delay)
  }

  /// Staggered fade for a screen's blocks, capped so a long screen never
  /// makes someone wait on choreography.
  static func entrance(_ order: Int) -> Animation {
    standard.delay(min(Double(order) * 0.04, 0.16))
  }
}
