import SwiftUI

/// Which header a screen wears.
///
/// Orange is spent on two things only: Home, where the main action lives, and
/// a result that found changes. The other two results are graphite, and never
/// any colour that could read as "you're fine".
enum DSHeaderStyle: Equatable {
  /// Orange. Home, and "Changes detected".
  case attention
  /// Graphite with hatching. "No clear read": something is missing.
  case unclear
  /// Plain graphite. "No changes detected". Quiet, never reassuring.
  case quiet

  fileprivate var gradient: LinearGradient {
    switch self {
    case .attention:
      LinearGradient(
        stops: [
          .init(color: DSPalette.headerOrange[0], location: 0),
          .init(color: DSPalette.headerOrange[1], location: 0.58),
          .init(color: DSPalette.headerOrange[2], location: 1),
        ],
        startPoint: UnitPoint(x: 0.45, y: 0), endPoint: UnitPoint(x: 0.55, y: 1))
    case .unclear, .quiet:
      LinearGradient(
        colors: DSPalette.headerGraphite,
        startPoint: UnitPoint(x: 0.45, y: 0), endPoint: UnitPoint(x: 0.55, y: 1))
    }
  }

  /// The colour at the header's top edge: what shows when the page is pulled
  /// down past it.
  fileprivate var topColor: Color {
    self == .attention ? DSPalette.headerOrange[0] : DSPalette.headerGraphite[0]
  }

  /// The colour at its bottom edge: what stays under the status bar once the
  /// header has scrolled away.
  fileprivate var bottomColor: Color {
    self == .attention ? DSPalette.headerOrange[2] : DSPalette.headerGraphite[1]
  }
}

/// A scrolling page that opens with a header across the top.
///
/// The header runs up under the status bar and scrolls with the page. Once it
/// has gone, a strip in its colour stays under the status bar so the clock is
/// never left sitting on scrolling content.
struct DSHeaderPage<Header: View, Content: View>: View {
  let style: DSHeaderStyle
  @ViewBuilder var header: Header
  @ViewBuilder var content: Content

  @State private var headerHasScrolledAway = false
  /// The header has moved up under the status bar but is still on screen.
  @State private var headerIsUnderStatusBar = false

  var body: some View {
    GeometryReader { geometry in
      let topInset = geometry.safeAreaInsets.top
      ScrollView {
        VStack(spacing: 0) {
          DSHeader(style: style, topInset: topInset) { header }
            .onGeometryChange(for: Bool.self) { proxy in
              proxy.frame(in: .scrollView).maxY <= topInset + 2
            } action: { scrolledAway in
              headerHasScrolledAway = scrolledAway
            }
            .onGeometryChange(for: Bool.self) { proxy in
              proxy.frame(in: .scrollView).minY < -6
            } action: { under in
              headerIsUnderStatusBar = under
            }
          content
        }
      }
      .scrollIndicators(.hidden)
      .ignoresSafeArea(edges: .top)
      .overlay(alignment: .top) {
        ZStack(alignment: .top) {
          // While the header slides up, its words would pass behind the clock.
          // A band in the header's own colour, fading out at its lower edge,
          // keeps the status bar readable without drawing a line across it.
          LinearGradient(
            stops: [
              .init(color: style.topColor, location: 0),
              .init(color: style.topColor, location: 0.72),
              .init(color: style.topColor.opacity(0), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
          )
          .frame(height: topInset + 14)
          .opacity(headerIsUnderStatusBar && !headerHasScrolledAway ? 1 : 0)

          style.bottomColor
            .frame(height: topInset)
            .opacity(headerHasScrolledAway ? 1 : 0)
        }
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
    }
  }
}

/// The header itself: a gradient ground with a slow aura and a little grain,
/// white centred content, and rounded bottom corners. It sweeps down when the
/// screen opens; under Reduce Motion it fades in and nothing drifts.
struct DSHeader<Content: View>: View {
  let style: DSHeaderStyle
  /// The status bar's height, so content starts below it while the ground
  /// runs to the top of the screen.
  var topInset: CGFloat = 0
  @ViewBuilder var content: Content

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var revealed = false

  var body: some View {
    content
      .foregroundStyle(DSPalette.onHeader)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      .padding(.horizontal, DSSpace.margin)
      .padding(.top, topInset + 10)
      .padding(.bottom, DSSpace.lg)
      .background { DSHeaderGround(style: style, animated: !reduceMotion) }
      .clipShape(
        DSHeaderSweepShape(progress: revealed || reduceMotion ? 1 : 0, radius: DSRadius.header)
      )
      .opacity(revealed || !reduceMotion ? 1 : 0)
      // Pulling the page down shows more header, not the page behind it.
      .background(alignment: .top) {
        style.topColor
          .frame(height: 900)
          .offset(y: -899)
          .opacity(revealed ? 1 : 0)
      }
      .onAppear {
        guard !revealed else { return }
        withAnimation(reduceMotion ? DSMotion.reducedFade : DSMotion.sweep) { revealed = true }
      }
  }
}

/// The header's clip: a rectangle growing down from the top, keeping its
/// rounded bottom corners the whole way.
private struct DSHeaderSweepShape: Shape {
  var progress: CGFloat
  let radius: CGFloat

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let height = rect.height * max(0, min(1, progress))
    let corner = min(radius, height / 2)
    return UnevenRoundedRectangle(
      bottomLeadingRadius: corner, bottomTrailingRadius: corner, style: .continuous
    )
    .path(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: height))
  }
}

private struct DSHeaderGround: View {
  let style: DSHeaderStyle
  let animated: Bool

  @State private var drifted = false

  var body: some View {
    ZStack {
      style.gradient
      if style == .unclear { hatch }
      aura
      grain
    }
    .accessibilityHidden(true)
    .onAppear {
      guard animated, !drifted else { return }
      withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) {
        drifted = true
      }
    }
  }

  /// Two soft lights that drift a few points over fourteen seconds. Kept
  /// faint behind the text so it never costs the headline its contrast.
  private var aura: some View {
    GeometryReader { geometry in
      let width = geometry.size.width
      let height = geometry.size.height
      ZStack {
        light(warm, radius: width * 0.42)
          .position(x: width * 0.80, y: height * 0.16)
        light(deep, radius: width * 0.46)
          .position(x: width * 0.10, y: height * 0.72)
      }
      .offset(x: drifted ? -width * 0.06 : 0, y: drifted ? height * 0.05 : 0)
      .rotationEffect(.degrees(drifted ? 8 : 0))
    }
    .allowsHitTesting(false)
  }

  private func light(_ color: Color, radius: CGFloat) -> some View {
    Circle()
      .fill(
        RadialGradient(
          colors: [color, color.opacity(0)], center: .center, startRadius: 0, endRadius: radius)
      )
      .frame(width: radius * 2, height: radius * 2)
  }

  private var warm: Color {
    style == .attention
      ? Color(red: 1, green: 0.84, blue: 0.59).opacity(0.26) : Color.white.opacity(0.08)
  }

  private var deep: Color {
    style == .attention
      ? Color(red: 1, green: 0.24, blue: 0.16).opacity(0.29) : DSPalette.accent.opacity(0.07)
  }

  /// Diagonal stripes at 5% white: the mark of a reading that is not there.
  private var hatch: some View {
    Canvas { context, size in
      var path = Path()
      var x = -size.height
      while x < size.width {
        path.move(to: CGPoint(x: x, y: size.height))
        path.addLine(to: CGPoint(x: x + size.height, y: 0))
        x += 28.28
      }
      context.stroke(path, with: .color(.white.opacity(0.05)), lineWidth: 10)
    }
    .allowsHitTesting(false)
  }

  /// Fine static grain, so the gradient reads as a surface, not a fill.
  private var grain: some View {
    Canvas { context, size in
      var generator = DSGrainGenerator(seed: 0x5EED)
      let count = Int(size.width * size.height / 28)
      for _ in 0..<count {
        let point = CGPoint(
          x: CGFloat.random(in: 0..<max(size.width, 1), using: &generator),
          y: CGFloat.random(in: 0..<max(size.height, 1), using: &generator))
        let light = Bool.random(using: &generator)
        context.fill(
          Path(CGRect(x: point.x, y: point.y, width: 1, height: 1)),
          with: .color((light ? Color.white : Color.black).opacity(0.5)))
      }
    }
    .blendMode(.overlay)
    .opacity(0.10)
    .allowsHitTesting(false)
  }
}

/// A fixed-seed generator, so the grain is the same picture on every draw.
private struct DSGrainGenerator: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    var value = state
    value ^= value >> 33
    value = value &* 0xFF51_AFD7_ED55_8CCD
    value ^= value >> 33
    return value
  }
}

/// Sober's mark: the gaze orbit from the app icon, its dot circling slowly.
struct DSOrbitMark: View {
  var baseSize: CGFloat = 26
  var color: Color = DSPalette.onHeader

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Grows with the wordmark beside it at larger text sizes.
  @ScaledMetric(relativeTo: .headline) private var scale: CGFloat = 1
  @State private var turning = false

  private var size: CGFloat { baseSize * scale }

  var body: some View {
    ZStack {
      Circle()
        .strokeBorder(color, lineWidth: size * 0.085)
        .padding(size * 0.055)
      Circle()
        .fill(color)
        .frame(width: size * 0.25, height: size * 0.25)
      Circle()
        .fill(color)
        .frame(width: size * 0.2, height: size * 0.2)
        .offset(y: -size * 0.40)
        .rotationEffect(.degrees(turning ? 360 : 0))
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
    .onAppear {
      guard !reduceMotion, !turning else { return }
      withAnimation(.linear(duration: 7).repeatForever(autoreverses: false)) { turning = true }
    }
  }
}

/// A small translucent label on a header: "Sample result", "Founder build".
struct DSHeaderChip: View {
  let text: String

  var body: some View {
    Text(text)
      .font(DSFont.footnoteStrong)
      .foregroundStyle(DSPalette.onHeader)
      .padding(.horizontal, DSSpace.sm)
      .frame(minHeight: 28)
      .background(Capsule(style: .continuous).fill(Color.white.opacity(0.2)))
  }
}
