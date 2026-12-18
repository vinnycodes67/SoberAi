import SwiftUI

/// A tab in the floating bar.
///
/// Deliberately generic: the bar takes whatever cases you give it, so wiring
/// it to the app's real sections is a matter of editing this enum rather than
/// touching the bar itself.
enum DSTab: String, CaseIterable, Identifiable {
  case home
  case history
  case circle
  case settings

  /// The destinations a build actually has.
  ///
  /// Circle is Guardian, which is not in public v1. The bar iterates this
  /// rather than `allCases` so a public build cannot render a tab that leads
  /// nowhere — the plan's rule is to ship fewer real destinations rather than
  /// a placeholder one.
  static var available: [DSTab] {
    #if INTERNAL_BUILD
    return [.home, .history, .circle, .settings]
    #else
    return [.home, .history, .settings]
    #endif
  }

  var id: String { rawValue }

  var title: String {
    switch self {
    case .home: "Home"
    case .history: "History"
    case .circle: "Circle"
    case .settings: "Settings"
    }
  }

  /// Filled symbols throughout: selection is shown by ink and the pill, not
  /// by swapping the glyph.
  var icon: String {
    switch self {
    case .home: "house.fill"
    case .history: "clock.arrow.circlepath"
    case .circle: "person.2.fill"
    case .settings: "slider.horizontal.3"
    }
  }

  /// Privacy Lock protects stored personal context, never the safety route.
  /// Home contains the live check, result, Ride, Call, and Message actions.
  var requiresPrivacyLock: Bool {
    switch self {
    case .history, .settings:
      return true
    case .home, .circle:
      return false
    }
  }
}

/// A floating tab bar.
///
/// ## Usage
///
/// Attach it as a bottom safe-area inset, not as an overlay. As an inset SwiftUI
/// both keeps the bar clear of the home indicator and insets scrolling content
/// behind it, so no page needs to reserve clearance by hand:
///
/// ```swift
/// content.safeAreaInset(edge: .bottom, spacing: 0) {
///   DSTabBar(selection: $tab).padding(.top, DSSpace.xs)
/// }
/// ```
struct DSTabBar: View {
  @Binding var selection: DSTab

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Namespace private var pill

  var body: some View {
    bar
      .padding(.horizontal, DSSpace.lg)
      .sensoryFeedback(.selection, trigger: selection)
  }

  private var bar: some View {
    HStack(spacing: DSSpace.xxs) {
      ForEach(DSTab.available) { item($0) }
    }
    .padding(6)
    .background { surface }
  }

  private func item(_ tab: DSTab) -> some View {
    let selected = tab == selection
    return Button {
      if reduceMotion {
        selection = tab
      } else {
        withAnimation(DSMotion.glide) { selection = tab }
      }
    } label: {
      VStack(spacing: 3) {
        Image(systemName: tab.icon)
          .font(.system(size: 19, weight: .semibold))
          .frame(height: 22)
          .accessibilityHidden(true)
        // Labels are dropped at accessibility sizes. Three scaled words cannot
        // share one bar: they wrapped mid-word, overlapped the selection pill,
        // and left the bar unusable. The icon plus the element's accessibility
        // label still names every destination.
        if !dynamicTypeSize.isAccessibilitySize {
          Text(tab.title).font(DSFont.caption)
        }
      }
      // The one grey in the app: a tab you are not on.
      .foregroundStyle(selected ? DSPalette.textPrimary : DSPalette.idle)
      .frame(maxWidth: .infinity)
      // minHeight, not height: the label scales with Dynamic Type and a fixed
      // box clips it at accessibility sizes.
      .frame(minHeight: 52)
      .background { selectionPill(selected) }
      .contentShape(Capsule())
    }
    // The label is dropped at accessibility sizes; long-press shows it large.
    .accessibilityShowsLargeContentViewer {
      Label(tab.title, systemImage: tab.icon)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(tab.title)
    .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
  }

  /// A soft ink pill that glides between tabs. Never tinted: orange here
  /// would put the attention colour on the one control that is always on
  /// screen.
  @ViewBuilder
  private func selectionPill(_ selected: Bool) -> some View {
    if selected {
      Capsule()
        .fill(DSPalette.tabSelection)
        .matchedGeometryEffect(id: "dsTabSelection", in: pill)
    }
  }

  /// Glass, kept readable.
  ///
  /// A bare material sampled whatever scrolled behind it and smeared it across
  /// the bar until the labels were unreadable. So the material sits under a
  /// 70% tint of the card colour: enough shows through to read as glass, never
  /// enough to change the labels' contrast. Reduce Transparency makes it the
  /// plain card colour.
  private var surface: some View {
    Capsule()
      .fill(reduceTransparency ? AnyShapeStyle(DSPalette.surface) : AnyShapeStyle(.ultraThinMaterial))
      .overlay {
        if !reduceTransparency { Capsule().fill(DSPalette.glass) }
      }
      .overlay { Capsule().strokeBorder(DSPalette.separator, lineWidth: 0.5) }
      .shadow(color: .black.opacity(0.18), radius: 15, y: 12)
  }
}
