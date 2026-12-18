import SwiftUI
import UIKit

// The verdict fills the header; the way home is the first card under it.
// Guardian delivery appears only in the internal build.
// User: someone who has just finished a check and needs a safe next action,
// not a score or a false clearance signal.
// Emotional intent: protected, informed, and able to get help immediately.
//
// The header is orange only when the check found changes. "No clear read" is
// hatched graphite and "No changes detected" is plain graphite: no result is
// ever green, and none is dressed as good news.
struct DSIntegratedResultScreen: View {
  let outcome: ScreeningOutcome
  let safetyPlan: SafetyPlan
  let isSample: Bool
  let guardianAlertState: GuardianAlertPresentationState
  let onRetryGuardianAlert: () -> Void
  let onDone: () -> Void

  @Environment(\.openURL) private var openURL
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var acknowledged = false
  @State private var secondsRemaining = 4
  @State private var showsMoreContacts = false
  @State private var segmentsShown = false
  @State private var warningTick = 0

  var body: some View {
    DSHeaderPage(style: headerStyle) {
      verdict
    } content: {
      VStack(alignment: .leading, spacing: DSSpace.md) {
        #if INTERNAL_BUILD
        if outcome.state == .signalsDetected {
          guardianAlertCard.dsSettle(delay: 0.5, from: 70)
        }
        #endif

        getHome.dsSettle(delay: 0.56, from: 70)
        measurements.dsSettle(delay: 0.66, from: 70)
        privateContext.dsSettle(delay: 0.72, from: 70)
        acknowledgement.dsSettle(delay: 0.78, from: 70)

        Button("Return home", action: onDone)
          .buttonStyle(DSSecondaryButtonStyle())
          .disabled(!canLeave)
          .opacity(canLeave ? 1 : 0.42)
          .accessibilityValue(returnHomeAccessibilityValue)
          .accessibilityHint(
            canLeave ? "Closes this result" : "Read and acknowledge the safety message first"
          )
          .dsSettle(delay: 0.84, from: 70)
      }
      .padding(.horizontal, DSSpace.md)
      .padding(.top, DSSpace.md)
      .padding(.bottom, DSSpace.xl)
    }
    .dsPageBackground()
    // A warning tap when the check found changes. Nothing on the two quiet
    // results: a buzz there would be the phone making a point it cannot make.
    .sensoryFeedback(.warning, trigger: warningTick)
    .task {
      if outcome.state == .signalsDetected {
        try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 450))
        warningTick += 1
      }
      while secondsRemaining > 0 {
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled else { return }
        secondsRemaining -= 1
      }
      UIAccessibility.post(
        notification: .announcement,
        argument: "Safety hold complete. Acknowledge the message to enable Return home."
      )
    }
  }

  // MARK: - Header

  private var headerStyle: DSHeaderStyle {
    switch outcome.state {
    case .signalsDetected: .attention
    case .inconclusive: .unclear
    case .noSignalsDetected: .quiet
    }
  }

  private var verdict: some View {
    VStack(spacing: 0) {
      if isSample {
        DSHeaderChip(text: "Sample result")
          .dsSettle(delay: 0.3, from: -16)
          .padding(.bottom, DSSpace.sm + 2)
      }

      Text(outcome.title)
        .dsDisplayFont(size: 40)
        .dsHeroTracking()
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .dsSettle(delay: 0.36)

      Text(outcome.message)
        .font(.system(.body, weight: .semibold))
        .lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 330)
        .padding(.top, DSSpace.xs + 2)
        .dsSettle(delay: 0.42)

      if !outcome.details.isEmpty {
        readingSegments
          .padding(.top, DSSpace.md + 2)
      }

      if let countLine {
        countLine
          .font(DSFont.calloutStrong)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, DSSpace.xs + 1)
          .dsSettle(delay: 0.52, from: 0)
      }
    }
    .padding(.top, DSSpace.xs)
  }

  /// One mark per reading, in the order of the rows below: solid for outside
  /// the usual range, faint for within it, an outline for not measured. A
  /// picture of the rows, not a score.
  private var readingSegments: some View {
    HStack(spacing: 5) {
      ForEach(Array(outcome.details.enumerated()), id: \.element.id) { index, detail in
        segment(detail)
          .frame(height: 7)
          .scaleEffect(
            x: segmentsShown || reduceMotion || !isOutside(detail) ? 1 : 0.2, anchor: .leading
          )
          .opacity(segmentsShown ? 1 : 0)
          .animation(
            reduceMotion
              ? DSMotion.reducedFade
              : DSMotion.glide.delay(0.6 + Double(index) * 0.12),
            value: segmentsShown)
      }
    }
    .onAppear { segmentsShown = true }
    .accessibilityHidden(true)
  }

  @ViewBuilder
  private func segment(_ detail: SignalDetail) -> some View {
    if !detail.wasMeasured {
      Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5)
    } else if detail.concern {
      Capsule().fill(Color.white)
    } else {
      Capsule().fill(Color.white.opacity(0.28))
    }
  }

  private func isOutside(_ detail: SignalDetail) -> Bool {
    detail.wasMeasured && detail.concern
  }

  /// The sentence under the marks. It counts readings and nothing else: there
  /// is no composite number anywhere on this screen.
  private var countLine: DSCountUp? {
    let measured = measuredDetails.count
    let moved = measuredDetails.filter(\.concern).count
    switch outcome.state {
    case .signalsDetected, .noSignalsDetected:
      guard measured > 0 else {
        return outcome.state == .signalsDetected
          ? DSCountUp(value: 0) { _ in "No tasks measured. Your report determined this result." }
          : nil
      }
      let noun = moved == 1 ? "reading" : "readings"
      return DSCountUp(value: moved, delay: 0.7) {
        "\($0) of \(measured) measured \(noun) outside your usual range"
      }
    case .inconclusive:
      let total = outcome.details.count
      let missing = total - measured
      guard missing > 0 else { return nil }
      let noun = total == 1 ? "reading" : "readings"
      return DSCountUp(value: missing, delay: 0.7) {
        "\($0) of \(total) \(noun) couldn’t be measured"
      }
    }
  }

  private var sampleDisclosure: String {
    #if INTERNAL_BUILD
    "Sample result. No live measurement or Guardian request was used."
    #else
    "Sample result. No live measurement was used."
    #endif
  }

  #if INTERNAL_BUILD
  private var guardianAlertCard: some View {
    VStack(alignment: .leading, spacing: DSSpace.md) {
      HStack(alignment: .top, spacing: DSSpace.sm) {
        Image(systemName: guardianAlertSystemImage)
          .font(.system(size: 21, weight: .semibold))
          .foregroundStyle(guardianNeedsAttention ? DSPalette.accentInk : DSPalette.textPrimary)
          .symbolEffect(
            .pulse,
            options: reduceMotion || guardianAlertState != .requestingHelp ? .nonRepeating : .repeating
          )
          .frame(width: 28)

        VStack(alignment: .leading, spacing: DSSpace.xxs) {
          Text(guardianAlertTitle)
            .font(DSFont.headline)
            .foregroundStyle(DSPalette.textPrimary)
          Text(guardianAlertMessage)
            .font(DSFont.footnote)
            .foregroundStyle(DSPalette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }

      // Only `.actNow`. Retrying from `.notConfigured` calls
      // `beginConcerningGuardianAlert`, whose guard deterministically re-sets
      // `.notConfigured` when no Guardian relationship exists — a button that
      // can never succeed, on the screen where someone is least able to absorb
      // a dead end. That state's own message already points at calling or
      // messaging directly.
      //
      // Fixed once on the legacy `ResultView` in d3eaeea (origin/main); this
      // DesignKit replacement was written from the pre-fix version and
      // reintroduced it.
      if guardianAlertState == .actNow {
        Button("Try Guardian request again", action: onRetryGuardianAlert)
          .buttonStyle(DSSecondaryButtonStyle())
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DSSpace.md)
    .dsCardSurface()
  }

  private var guardianNeedsAttention: Bool {
    switch guardianAlertState {
    case .actNow, .notConfigured, .requestingHelp: true
    case .guardianConfirmed, .preview, .notRequired: false
    }
  }

  private var guardianAlertSystemImage: String {
    switch guardianAlertState {
    case .guardianConfirmed: "hand.raised.fill"
    case .actNow, .notConfigured: "exclamationmark.message.fill"
    case .preview: "eye.fill"
    case .requestingHelp: "paperplane.fill"
    case .notRequired: "message"
    }
  }

  private var guardianAlertTitle: String {
    switch guardianAlertState {
    case .requestingHelp: "Requesting help"
    case .guardianConfirmed: "Your Guardian is helping"
    case .actNow: "Contact someone now"
    case .notConfigured: "Guardian Mode isn’t connected"
    case .preview: "Guardian request preview"
    case .notRequired: "Guardian request"
    }
  }

  private var guardianAlertMessage: String {
    switch guardianAlertState {
    case .requestingHelp:
      "A minimal in-app help request is active. Camera data, measurements, and scores stay on this iPhone."
    case .guardianConfirmed:
      "A signed response confirms your Guardian is helping. Camera data, measurements, and scores were not shared."
    case .actNow:
      "Automatic delivery could not be confirmed. Call or message someone now and arrange a ride without driving."
    case .notConfigured:
      "No Guardian relationship is active. Call or message someone below now."
    case .preview:
      "Sample only. A live concerning result would create a minimal in-app help request."
    case .notRequired:
      "No Guardian request was required for this result."
    }
  }
  #endif

  // MARK: - Get home

  /// The way home, first under the header on every result: the map of the
  /// saved place when there is one, the ride, then the people.
  private var getHome: some View {
    VStack(spacing: 0) {
      if let place = safetyPlan.confirmedHomePlace {
        DSHomePlaceMap(
          place: place,
          placeName: safetyPlan.destinationDisplayName,
          height: dynamicTypeSize.isAccessibilitySize ? 84 : 104,
          cornerRadius: 0
        )
      }

      VStack(spacing: DSSpace.sm) {
        VStack(spacing: 3) {
          Text("Get home without driving")
            .font(.system(.title3, weight: .heavy))
            .tracking(-0.2)
            .accessibilityAddTraits(.isHeader)
          if safetyPlan.hasRideDestination {
            Text("\(safetyPlan.destinationDisplayName), \(safetyPlan.trimmedHomeAddress)")
              .font(DSFont.subheadline)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .foregroundStyle(DSPalette.textPrimary)
        .multilineTextAlignment(.center)

        Button("Open \(safetyPlan.preferredRide)", action: openRide)
          .buttonStyle(DSPrimaryButtonStyle())
          .padding(.top, DSSpace.xxs)

        if let lead = safetyPlan.leadContact {
          Group {
            if dynamicTypeSize.isAccessibilitySize {
              VStack(spacing: DSSpace.sm) { contactActions(for: lead) }
            } else {
              HStack(spacing: DSSpace.sm) { contactActions(for: lead) }
            }
          }
          if !safetyPlan.otherReachableContacts.isEmpty {
            moreContacts
          }
        } else {
          Text("Add a trusted contact in your Safety Plan to call or message from here.")
            .font(DSFont.footnote)
            .foregroundStyle(DSPalette.textPrimary)
            .multilineTextAlignment(.center)
        }

        Text(interventionDisclosure)
          .font(DSFont.footnote)
          .foregroundStyle(DSPalette.textPrimary)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(DSSpace.md)
    }
    .frame(maxWidth: .infinity)
    .dsCardSurface()
  }

  /// The lead contact's actions, sized as today. Only the actions the user
  /// allowed for this person appear.
  @ViewBuilder
  private func contactActions(for contact: GuardianContact) -> some View {
    if contact.canCall {
      Button("Call \(contact.displayName)") { call(contact) }
        .buttonStyle(DSSecondaryButtonStyle())
    }
    if contact.canText {
      Button("Message") { message(contact) }
        .buttonStyle(DSSecondaryButtonStyle())
        .accessibilityLabel("Message \(contact.displayName)")
    }
  }

  /// Everyone after the lead, collapsed by default.
  ///
  /// Open, five people's buttons would sit level with the ride action and the
  /// screen would stop having one obvious next step. Collapsed, it is one quiet
  /// line under the lead contact.
  private var moreContacts: some View {
    let others = safetyPlan.otherReachableContacts
    return VStack(alignment: .leading, spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : DSMotion.standard) { showsMoreContacts.toggle() }
      } label: {
        HStack(spacing: DSSpace.xs) {
          Text("More contacts (\(others.count))")
          Image(systemName: showsMoreContacts ? "chevron.up" : "chevron.down")
            .font(DSFont.footnoteStrong)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(DSTertiaryButtonStyle(tint: DSPalette.textPrimary))
      .accessibilityLabel("More contacts, \(others.count)")
      .accessibilityValue(showsMoreContacts ? "Expanded" : "Collapsed")

      if showsMoreContacts {
        DSRows {
          ForEach(Array(others.enumerated()), id: \.element.id) { index, contact in
            if index > 0 { DSSeparator() }
            otherContactRow(contact)
          }
        }
        .transition(.opacity)
      }
    }
  }

  /// Plain text, not filled: the ride stays the one filled action on the card.
  private func otherContactRow(_ contact: GuardianContact) -> some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: DSSpace.xs))
      : AnyLayout(HStackLayout(spacing: DSSpace.sm))
    return layout {
      Text(contact.displayName)
        .font(DSFont.body)
        .foregroundStyle(DSPalette.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: DSSpace.md) {
        if contact.canCall {
          Button("Call") { call(contact) }
            .buttonStyle(DSTertiaryButtonStyle(tint: DSPalette.textPrimary))
            .accessibilityLabel("Call \(contact.displayName)")
        }
        if contact.canText {
          Button("Message") { message(contact) }
            .buttonStyle(DSTertiaryButtonStyle(tint: DSPalette.textPrimary))
            .accessibilityLabel("Message \(contact.displayName)")
        }
      }
    }
    .padding(.vertical, DSSpace.xs)
  }

  private var interventionDisclosure: String {
    #if INTERNAL_BUILD
    if outcome.state == .signalsDetected && !isSample {
      return "The Guardian request starts automatically. Your ride, call, and message actions remain under your control."
    }
    #endif
    return "Ride, call, and message actions only happen when you tap them."
  }

  // MARK: - Measurements

  private var measurements: some View {
    VStack(alignment: .leading, spacing: 0) {
      // No eye task ran (no TrueDepth camera, or the check ended at the
      // self-report question), so there is no percentage to print. 0% reads
      // as a ruined capture and 100% as a perfect one; both describe a
      // recording that never happened.
      measureRow(
        label: "Capture quality",
        value: outcome.measuredCapture ? "\(Int(outcome.qualityScore * 100))%" : nil,
        tag: outcome.measuredCapture ? nil : .notMeasured
      )

      ForEach(outcome.details) { detail in
        DSSeparator()
        measureRow(label: detail.label, value: detail.value, tag: tag(for: detail))
      }

      VStack(alignment: .leading, spacing: DSSpace.xs) {
        // A quiet headline can sit above an orange row: the engine allows
        // fewer than half the measures to move before it says changes were
        // detected. Say so here, beside the rows, rather than leave the two
        // to disagree.
        if outcome.state == .noSignalsDetected, quietMovedCount > 0 {
          Text(quietMovedNote)
        }
        if isSample {
          Text(sampleDisclosure)
        }
        Text("These measurements explain what contributed. They are not clinical readings.")
      }
      .font(DSFont.footnote)
      .foregroundStyle(DSPalette.textPrimary)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.vertical, DSSpace.sm)
    }
    .padding(.horizontal, DSSpace.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .dsCardSurface()
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Measurements")
  }

  /// The three things a reading can be. Told apart by shape as well as
  /// colour: an orange wash, a soft fill, an outline.
  private enum ReadingTag {
    case outside, usual, notMeasured

    var short: String {
      switch self {
      case .outside: "Outside usual"
      case .usual: "Usual range"
      case .notMeasured: "Not measured"
      }
    }

    /// What VoiceOver says, and what the row used to print in full.
    var spoken: String {
      switch self {
      case .outside: "Outside usual range"
      case .usual: "Within usual range"
      case .notMeasured: "Not measured"
      }
    }
  }

  private func tag(for detail: SignalDetail) -> ReadingTag {
    if !detail.wasMeasured { return .notMeasured }
    return detail.concern ? .outside : .usual
  }

  private func measureRow(label: String, value: String?, tag: ReadingTag?) -> some View {
    let name = Text(label)
      .font(DSFont.subheadlineStrong)
      .foregroundStyle(DSPalette.textPrimary)
      .fixedSize(horizontal: false, vertical: true)
    // A reading that was not taken has no value to print; its tag says so.
    let shownValue = tag == .notMeasured ? nil : value
    let figure = shownValue.map {
      Text($0)
        .font(DSFont.subheadlineStrong)
        .monospacedDigit()
        .foregroundStyle(DSPalette.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
    }
    let marker = tag.map(tagView)

    return Group {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: DSSpace.xxs) {
          name
          figure
          marker
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: DSSpace.xs + 2) {
            name.lineLimit(1)
            Spacer(minLength: DSSpace.xs)
            figure.lineLimit(1)
            marker
          }
          VStack(alignment: .leading, spacing: DSSpace.xxs + 2) {
            HStack(spacing: DSSpace.xs) {
              name
              Spacer(minLength: DSSpace.xs)
              marker
            }
            figure
          }
        }
      }
    }
    .frame(minHeight: DSHit.minimum)
    .padding(.vertical, DSSpace.xs)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
    .accessibilityValue([shownValue, tag?.spoken].compactMap { $0 }.joined(separator: ", "))
  }

  private func tagView(_ tag: ReadingTag) -> some View {
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    return Text(tag.short)
      .font(.system(.caption, weight: .bold))
      .foregroundStyle(tag == .outside ? DSPalette.accentInk : DSPalette.textPrimary)
      .padding(.horizontal, 9)
      .padding(.vertical, 4)
      .background {
        switch tag {
        case .outside: shape.fill(DSPalette.accentWash)
        case .usual: shape.fill(DSPalette.surfaceRaised)
        case .notMeasured: shape.strokeBorder(DSPalette.separator, lineWidth: 1)
        }
      }
      .fixedSize()
  }

  private var privateContext: some View {
    DSCard(padding: DSSpace.md) {
      VStack(alignment: .leading, spacing: DSSpace.xs) {
        Text("Private to you")
          .font(DSFont.headline)
          .accessibilityAddTraits(.isHeader)
        Text(
          "This result is private context for you. It is not evidence for a parent, partner, employer, school, insurer, or authority."
        )
        .font(DSFont.subheadline)
        .dsReadingLine()

        Text(
          "You do not owe anyone this screen. No Sober result can prove sobriety, impairment, honesty, or fitness to drive."
        )
        .font(DSFont.footnote)
        .dsReadingLine()
      }
      .foregroundStyle(DSPalette.textPrimary)
    }
  }

  private var acknowledgement: some View {
    DSCard(padding: DSSpace.md) {
      VStack(alignment: .leading, spacing: DSSpace.sm) {
        Toggle(isOn: $acknowledged) {
          Text("I understand this result does not mean I’m sober or safe to drive.")
            .font(DSFont.subheadlineStrong)
            .foregroundStyle(DSPalette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .tint(DSPalette.accent)

        if secondsRemaining > 0 {
          Text("Safety message remains on screen for \(secondsRemaining) more second\(secondsRemaining == 1 ? "" : "s").")
            .font(DSFont.footnote)
            .monospacedDigit()
            .foregroundStyle(DSPalette.textPrimary)
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : DSMotion.standard, value: secondsRemaining)
        }
      }
    }
  }

  private var canLeave: Bool { acknowledged && secondsRemaining == 0 }

  private var returnHomeAccessibilityValue: String {
    if secondsRemaining > 0 {
      return "Available in \(secondsRemaining) second\(secondsRemaining == 1 ? "" : "s")"
    }
    return acknowledged ? "Available" : "Waiting for safety acknowledgement"
  }

  private var quietMovedCount: Int { measuredDetails.filter(\.concern).count }

  private var quietMovedNote: String {
    let moved = quietMovedCount
    let total = measuredDetails.count
    let verb = moved == 1 ? "was" : "were"
    return "\(moved) of \(total) measures \(verb) outside the usual range. On its own "
      + "that is not enough change to say changes were detected, and it is not a "
      + "sign that you are fine."
  }

  private var measuredDetails: [SignalDetail] {
    outcome.details.filter(\.wasMeasured)
  }

  private func openRide() {
    if let url = safetyPlan.rideURL { openURL(url) }
  }

  private func call(_ contact: GuardianContact) {
    if let url = contact.callURL { openURL(url) }
  }

  private func message(_ contact: GuardianContact) {
    let body = SafeRideMessage.body(destinationName: safetyPlan.destinationDisplayName)
    if let url = contact.messageURL(body: body) { openURL(url) }
  }
}
