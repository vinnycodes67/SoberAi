import SwiftUI

// MARK: - Buttons
//
// One main button per screen. It is ink (black on paper, white on near-black);
// on the orange header it is white instead, via `DSHeaderButtonStyle`. Every
// filled button gives a light tap when pressed.

/// The single most important action on a screen.
struct DSPrimaryButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> StyleContent {
    StyleContent(configuration: configuration)
  }

  struct StyleContent: View {
    let configuration: ButtonStyle.Configuration

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
      configuration.label
        .font(DSFont.headline)
        // A label that wraps at accessibility sizes stays centered like one line.
        .multilineTextAlignment(.center)
        .padding(.horizontal, DSSpace.sm)
        .frame(maxWidth: .infinity)
        .frame(minHeight: DSHit.primary)
        .foregroundStyle(DSPalette.onPrimary)
        .background(
          RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
            .fill(DSPalette.primaryFill)
        )
        .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1) : 0.4)
        .dsPressFeel(configuration.isPressed, reduceMotion: reduceMotion)
    }
  }
}

/// The main action when it sits on the orange or graphite header: white, with
/// an orange-red label on orange and an ink label on graphite.
struct DSHeaderButtonStyle: ButtonStyle {
  var style: DSHeaderStyle = .attention

  func makeBody(configuration: Configuration) -> StyleContent {
    StyleContent(configuration: configuration, style: style)
  }

  struct StyleContent: View {
    let configuration: ButtonStyle.Configuration
    let style: DSHeaderStyle

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
      configuration.label
        .font(DSFont.headline)
        .multilineTextAlignment(.center)
        .padding(.horizontal, DSSpace.sm)
        .frame(maxWidth: .infinity)
        .frame(minHeight: DSHit.primary)
        .foregroundStyle(style == .attention ? DSPalette.headerButtonLabel : Color(dsHex: 0x16151A))
        .background(
          RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
            .fill(Color.white)
            .shadow(color: Color(dsHex: 0x501400).opacity(0.28), radius: 12, y: 10)
        )
        .opacity(isEnabled ? (configuration.isPressed ? 0.92 : 1) : 0.5)
        .dsPressFeel(configuration.isPressed, reduceMotion: reduceMotion)
    }
  }
}

/// A supporting action.
struct DSSecondaryButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> StyleContent {
    StyleContent(configuration: configuration)
  }

  struct StyleContent: View {
    let configuration: ButtonStyle.Configuration

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
      configuration.label
        .font(DSFont.headline)
        .multilineTextAlignment(.center)
        .padding(.horizontal, DSSpace.sm)
        .frame(maxWidth: .infinity)
        .frame(minHeight: DSHit.control)
        .foregroundStyle(DSPalette.textPrimary)
        .background(
          RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
            .fill(DSPalette.surfaceRaised)
        )
        .opacity(configuration.isPressed ? 0.7 : 1)
        .dsPressFeel(configuration.isPressed, reduceMotion: reduceMotion)
    }
  }
}

/// Low emphasis. Text only.
struct DSTertiaryButtonStyle: ButtonStyle {
  var tint: Color = DSPalette.accentInk

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(DSFont.headline)
      .frame(minHeight: DSHit.minimum)
      .foregroundStyle(tint)
      .opacity(configuration.isPressed ? 0.6 : 1)
      .animation(reduceMotion ? nil : DSMotion.quick, value: configuration.isPressed)
  }
}

/// Whole-row and custom-shaped controls.
struct DSPressStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.55 : 1)
      .animation(reduceMotion ? nil : DSMotion.quick, value: configuration.isPressed)
  }
}

extension View {
  /// What a filled button does under a finger: it gives slightly, and the
  /// phone answers with a light tap. Reduce Motion keeps the tap and drops the
  /// movement.
  fileprivate func dsPressFeel(_ pressed: Bool, reduceMotion: Bool) -> some View {
    scaleEffect(pressed && !reduceMotion ? 0.965 : 1)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: pressed)
      .sensoryFeedback(.impact(weight: .light), trigger: pressed) { _, isPressed in isPressed }
  }
}

// MARK: - Structure

/// A group heading over content, drawing nothing itself.
///
/// This is the default container. A framed card is the exception: a page of
/// identical rounded boxes is the clearest sign that nobody decided what
/// mattered.
struct DSSection<Content: View>: View {
  let title: String?
  var action: (label: String, perform: () -> Void)?
  @ViewBuilder var content: Content

  init(
    _ title: String? = nil,
    action: (label: String, perform: () -> Void)? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.action = action
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DSSpace.sm) {
      if title != nil || action != nil {
        HStack(alignment: .firstTextBaseline) {
          if let title {
            DSEyebrow(title).accessibilityAddTraits(.isHeader)
          }
          Spacer(minLength: DSSpace.xs)
          if let action {
            Button(action.label, action: action.perform)
              .font(DSFont.footnoteStrong)
              .foregroundStyle(DSPalette.accentInk)
          }
        }
      }
      content
    }
  }
}

/// A hairline. Almost invisible by design.
struct DSSeparator: View {
  var body: some View {
    Rectangle().fill(DSPalette.separator).frame(height: 0.5)
  }
}

/// A card: a white (or raised graphite) surface with a large radius and one
/// soft shadow.
struct DSCard<Content: View>: View {
  var padding: CGFloat = DSSpace.lg
  /// A fine ink edge. Reserve it for a screen's one emphasised surface;
  /// applied to every card it stops being emphasis and becomes texture.
  var highlighted: Bool = false
  @ViewBuilder var content: Content

  var body: some View {
    content
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(padding)
      .dsCardSurface()
      .overlay {
        if highlighted {
          RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
            .strokeBorder(DSPalette.textPrimary.opacity(0.16), lineWidth: 1)
        }
      }
  }
}

extension View {
  /// The card ground on its own, for a card whose content runs edge to edge
  /// (a map across the top, rows with hairlines).
  func dsCardSurface(radius: CGFloat = DSRadius.large) -> some View {
    modifier(DSCardSurfaceModifier(radius: radius))
  }
}

private struct DSCardSurfaceModifier: ViewModifier {
  let radius: CGFloat
  @Environment(\.colorScheme) private var colorScheme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    content
      .background {
        if colorScheme == .dark {
          // A shadow does nothing on near-black; a faint rim does its job.
          shape.fill(DSPalette.surface)
            .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 15, y: 14)
        } else {
          shape.fill(DSPalette.surface)
            .shadow(color: Color(dsHex: 0x16151A).opacity(0.05), radius: 1, y: 1)
            .shadow(color: Color(dsHex: 0x16151A).opacity(0.08), radius: 15, y: 12)
        }
      }
      .clipShape(shape)
  }
}

/// A list of rows separated by hairlines, sitting directly on the page.
struct DSRows<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    VStack(spacing: 0) { content }
  }
}

/// A row: title, optional secondary line, optional accessory.
///
/// At accessibility sizes the accessory moves under the text, as `DSValueRow`
/// does. Beside it, a badge or chip takes half the width and the title wraps a
/// word per line.
struct DSRow<Trailing: View>: View {
  let title: String
  var detail: String?
  var showsChevron = true
  @ViewBuilder var trailing: Trailing
  var action: (() -> Void)?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  init(
    _ title: String,
    detail: String? = nil,
    showsChevron: Bool = true,
    @ViewBuilder trailing: () -> Trailing = { EmptyView() },
    action: (() -> Void)? = nil
  ) {
    self.title = title
    self.detail = detail
    self.showsChevron = showsChevron
    self.trailing = trailing()
    self.action = action
  }

  var body: some View {
    let content = HStack(spacing: DSSpace.sm) {
      VStack(alignment: .leading, spacing: DSSpace.xxs) {
        Text(title)
          .font(DSFont.headline)
          .foregroundStyle(DSPalette.textPrimary)
        if let detail {
          Text(detail)
            .font(DSFont.subheadline)
            .foregroundStyle(DSPalette.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
        if dynamicTypeSize.isAccessibilitySize {
          trailing.padding(.top, DSSpace.xxs)
        }
      }
      Spacer(minLength: DSSpace.xs)
      if !dynamicTypeSize.isAccessibilitySize {
        trailing
      }
      if showsChevron {
        Image(systemName: "chevron.right")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(DSPalette.idle)
          .accessibilityHidden(true)
      }
    }
    .frame(minHeight: DSHit.minimum)
    .padding(.vertical, DSSpace.sm)
    .contentShape(Rectangle())

    if let action {
      Button(action: action) { content }.buttonStyle(DSPressStyle())
    } else {
      content
    }
  }
}

/// A label and value on one line.
struct DSValueRow: View {
  let label: String
  let value: String
  var tint: Color = DSPalette.textPrimary
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: DSSpace.xxs) {
          labelText
          valueText
        }
      } else {
        HStack(alignment: .firstTextBaseline) {
          labelText
          Spacer(minLength: DSSpace.sm)
          valueText
        }
      }
    }
    .frame(minHeight: DSHit.minimum)
    .accessibilityElement(children: .combine)
  }

  private var labelText: some View {
    Text(label)
      .font(DSFont.body)
      .foregroundStyle(DSPalette.textSecondary)
  }

  private var valueText: some View {
    Text(value)
      .font(DSFont.headline)
      .monospacedDigit()
      .foregroundStyle(tint)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// A quiet state marker.
struct DSBadge: View {
  let text: String
  var tint: Color = DSPalette.textPrimary

  var body: some View {
    Text(text)
      .font(DSFont.footnoteStrong)
      .foregroundStyle(tint)
      .padding(.horizontal, DSSpace.sm)
      .padding(.vertical, DSSpace.xxs + 1)
      .background(
        RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
          .fill(tint.opacity(0.10))
      )
  }
}

/// Segmented progress. Pair it with a sentence: a bare row of marks is a
/// diagram without a caption.
struct DSStepMeter: View {
  let filled: Int
  let total: Int
  /// On the orange header the marks are white, not orange.
  var onHeader = false

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: DSSpace.xxs + 1) {
      ForEach(0..<total, id: \.self) { index in
        Capsule()
          .fill(fill(index < filled))
          .frame(height: onHeader ? 7 : 6)
          .animation(reduceMotion ? nil : DSMotion.standard, value: filled)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(filled) of \(total) complete")
  }

  private func fill(_ on: Bool) -> Color {
    if onHeader { return on ? DSPalette.onHeader : DSPalette.onHeader.opacity(0.28) }
    return on ? DSPalette.accent : DSPalette.surfaceRaised
  }
}

/// An empty state: a sentence and, where one exists, a way out of it. No
/// illustration, no icon, no encouragement.
struct DSEmptyState: View {
  let title: String
  let message: String
  var action: (label: String, perform: () -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: DSSpace.sm) {
      Text(title)
        .font(DSFont.title)
        .dsTitleTracking()
        .foregroundStyle(DSPalette.textPrimary)
      Text(message)
        .font(DSFont.body)
        .foregroundStyle(DSPalette.textSecondary)
        .dsReadingLine()
      if let action {
        Button(action.label, action: action.perform)
          .buttonStyle(DSTertiaryButtonStyle())
          .padding(.top, DSSpace.xs)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, DSSpace.xxl)
  }
}

// MARK: - Page

extension View {
  /// The page ground.
  func dsPageBackground() -> some View {
    background(DSPalette.background.ignoresSafeArea())
  }

  /// Staggered fade-in for a screen's blocks. A fade only: the eye tasks use
  /// it, and nothing there should travel.
  func dsAppear(_ order: Int = 0) -> some View {
    modifier(DSAppearModifier(order: order))
  }

  /// Content settling into place after the header has swept down: it fades in
  /// while rising (or dropping, for a negative `from`) a short way. Reduce
  /// Motion makes it a fade.
  func dsSettle(delay: Double = 0, from offset: CGFloat = 24) -> some View {
    modifier(DSSettleModifier(delay: delay, offset: offset))
  }
}

private struct DSAppearModifier: ViewModifier {
  let order: Int

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var visible = false

  func body(content: Content) -> some View {
    content
      .opacity(visible ? 1 : 0)
      .onAppear {
        guard !visible else { return }
        if reduceMotion {
          visible = true
        } else {
          withAnimation(DSMotion.entrance(order)) { visible = true }
        }
      }
  }
}

private struct DSSettleModifier: ViewModifier {
  let delay: Double
  let offset: CGFloat

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var visible = false

  func body(content: Content) -> some View {
    content
      .opacity(visible ? 1 : 0)
      .offset(y: visible || reduceMotion ? 0 : offset)
      .onAppear {
        guard !visible else { return }
        withAnimation(reduceMotion ? DSMotion.reducedFade : DSMotion.settle(delay: delay)) {
          visible = true
        }
      }
  }
}

/// A whole number that counts up to its value once, when it appears, inside
/// whatever sentence `text` builds around it. Under Reduce Motion, and to
/// VoiceOver always, it is simply the finished sentence.
struct DSCountUp: View {
  let value: Int
  var delay: Double = 0.5
  var text: (Int) -> String = { "\($0)" }

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var shown: Int?

  var body: some View {
    Text(text(shown ?? (reduceMotion ? value : 0)))
      .monospacedDigit()
      .contentTransition(.numericText())
      .accessibilityLabel(text(value))
      .task(id: value) {
        guard !reduceMotion, value > 0 else {
          shown = value
          return
        }
        shown = 0
        try? await Task.sleep(for: .seconds(delay))
        for step in 1...value {
          guard !Task.isCancelled else { return }
          withAnimation(DSMotion.quick) { shown = step }
          try? await Task.sleep(for: .milliseconds(110))
        }
      }
  }
}
