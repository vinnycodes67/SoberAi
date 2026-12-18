import SwiftUI

// 0.5s: an orange header that says what happens next and holds the one
// button, then two facts, then the way home.
// User: someone leaving a social setting who needs to check in or arrange a
// ride in under ten seconds.
// Emotional intent: protected and in control, never watched or judged.
struct DSIntegratedHomeScreen: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var onStartBaseline: () -> Void
  var onStartCheck: () -> Void
  var onStartScheduledCheckIn: () -> Void
  var onEvaluateCheckInLocation: () -> Void
  var onOpenMap: () -> Void
  var onOpenGuardian: () -> Void
  var onOpenPlan: () -> Void
  var onOpenHowResultsWork: () -> Void
  var onOpenAbout: () -> Void
  var onOpenResearch: () -> Void
  var onOpenFounderScenario: (FounderScenario) -> Void

  var body: some View {
    DSHeaderPage(style: .attention) {
      header
    } content: {
      VStack(alignment: .leading, spacing: DSSpace.md) {
        stats

        if !model.baselineReady, lastSessionNotAdded != nil || model.localDataError == .sessions {
          baselineNotice.dsSettle(delay: 0.74)
        }

        #if INTERNAL_BUILD
        if showsScheduledCheckIn {
          scheduledCheckInCard.dsSettle(delay: 0.76)
        }
        #endif

        rideCard.dsSettle(delay: 0.76)

        #if INTERNAL_BUILD
        connectedFeatures.dsSettle(delay: 0.82)
        #endif

        moreCard.dsSettle(delay: 0.82)

        #if INTERNAL_BUILD
        if model.isFounderPreview {
          founderTools.dsSettle(delay: 0.88)
        }
        #endif

        evidenceNote.dsSettle(delay: 0.88)
      }
      .padding(.horizontal, DSSpace.md)
      .padding(.top, DSSpace.md)
      .padding(.bottom, DSSpace.xxl)
    }
    // The one thing this screen exists to do has to be reachable without
    // scrolling at every text size. At AX5 the header is taller than the
    // display, which put "Record a baseline session" out of reach for exactly
    // the people most likely to need large text.
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if dynamicTypeSize.isAccessibilitySize {
        Button(primaryActionTitle, action: performPrimaryAction)
          .buttonStyle(DSPrimaryButtonStyle())
          .accessibilityHint(primaryActionHint)
          .padding(.horizontal, DSSpace.margin)
          .padding(.vertical, DSSpace.sm)
          .background(DSPalette.background)
      }
    }
    .dsPageBackground()
  }

  // MARK: - Header

  private var header: some View {
    VStack(spacing: 0) {
      HStack(spacing: DSSpace.xs + 1) {
        DSOrbitMark()
        Text("Sober")
          .font(.system(.headline, weight: .bold))
          .accessibilityAddTraits(.isHeader)
        #if INTERNAL_BUILD
        if model.isFounderPreview {
          DSHeaderChip(text: "Founder build")
        }
        #endif
      }
      .dsSettle(delay: 0.38, from: -16)

      Text(greeting)
        .font(DSFont.subheadlineStrong)
        .padding(.top, DSSpace.md + 2)
        .dsSettle(delay: 0.44)

      Text(readinessTitle)
        .dsDisplayFont(size: 36)
        .dsHeroTracking()
        .lineSpacing(-2)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, DSSpace.xs)
        .accessibilityAddTraits(.isHeader)
        .dsSettle(delay: 0.48)

      Text(readinessDetail)
        .font(DSFont.calloutStrong)
        .lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 340)
        .padding(.top, DSSpace.xs + 2)
        .dsSettle(delay: 0.53)

      if !model.baselineReady {
        DSStepMeter(
          filled: min(model.baselineSessions, BaselineThresholds.requiredSessions),
          total: BaselineThresholds.requiredSessions,
          onHeader: true
        )
        .frame(maxWidth: 220)
        .padding(.top, DSSpace.md)
        .dsSettle(delay: 0.56)
      }

      // At accessibility sizes the action is pinned to the bottom instead.
      if !dynamicTypeSize.isAccessibilitySize {
        Button(primaryActionTitle, action: performPrimaryAction)
          .buttonStyle(DSHeaderButtonStyle())
          .accessibilityHint(primaryActionHint)
          .padding(.top, DSSpace.margin)
          .dsSettle(delay: 0.58)
      }
    }
  }

  /// "Good evening, Alex", or without the name when none was given. The name
  /// is the one typed in onboarding and never leaves this iPhone.
  private var greeting: String {
    let hour = Calendar.current.component(.hour, from: Date())
    let part: String
    switch hour {
    case 5..<12: part = "Good morning"
    case 12..<17: part = "Good afternoon"
    default: part = "Good evening"
    }
    let name = model.userProfile.trimmedName
    return name.isEmpty ? part : "\(part), \(name)"
  }

  // MARK: - Stats

  private var stats: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: DSSpace.sm))
      : AnyLayout(HStackLayout(spacing: DSSpace.sm))
    return layout {
      statCard(label: "Baseline sessions") {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
          DSCountUp(
            value: min(model.baselineSessions, BaselineThresholds.requiredSessions), delay: 0.9)
          Text(" of \(BaselineThresholds.requiredSessions)")
        }
      }
      .accessibilityLabel(
        "\(model.baselineSessions) of \(BaselineThresholds.requiredSessions) baseline sessions recorded"
      )
      .dsSettle(delay: 0.64)

      statCard(label: "Last check") { Text(lastCheckText) }
        .accessibilityLabel("Last check, \(lastCheckText)")
        .dsSettle(delay: 0.70)
    }
  }

  private func statCard<Value: View>(label: String, @ViewBuilder value: () -> Value) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      value()
        .dsDisplayFont(size: 27, relativeTo: .title)
        .tracking(-0.5)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(label)
        .font(DSFont.subheadline)
    }
    .foregroundStyle(DSPalette.textPrimary)
    .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
    .padding(.horizontal, DSSpace.md)
    .dsCardSurface()
    .accessibilityElement(children: .ignore)
  }

  /// The date of the latest check. History sits behind Privacy Lock, so while
  /// that is locked this card says so instead of showing the date.
  private var lastCheckText: String {
    if model.privacyLockIsLocked { return "Locked" }
    guard
      let latest = model.checkHistory
        .filter({ $0.kind == .check })
        .max(by: { $0.startedAt < $1.startedAt })
    else { return "None yet" }
    return latest.startedAt.formatted(.dateTime.month(.abbreviated).day())
  }

  /// Why the count above is not moving, where the person is looking when it
  /// fails to move.
  private var baselineNotice: some View {
    DSCard(padding: DSSpace.md) {
      VStack(alignment: .leading, spacing: DSSpace.xs) {
        if let lastSessionNotAdded {
          notAddedNotice(lastSessionNotAdded)
        }
        // An unreadable archive is quarantined, so the count above drops to
        // zero. Without this line that reads as "your sessions are gone",
        // and the reasonable response is to record five more rather than to
        // recover the file.
        if model.localDataError == .sessions {
          Text(AppModel.LocalDataError.sessions.message)
            .font(DSFont.footnote)
            .foregroundStyle(DSPalette.accentInk)
            .dsReadingLine()
        }
      }
    }
  }

  /// The latest baseline session, when the engine left it out of the count.
  ///
  /// This is where the person is looking when the number fails to move. Without
  /// it they can record five times, see "0 of 5" each time, and reasonably
  /// conclude the app is broken. Only the latest session: once a newer one
  /// counts, the notice has nothing left to explain. Unknown marks nothing.
  private var lastSessionNotAdded: CheckHistoryEntry? {
    guard
      let latest = model.checkHistory
        .filter({ $0.kind == .baseline })
        .max(by: { $0.startedAt < $1.startedAt }),
      model.baselineSessionCounted(startedAt: latest.startedAt) == false
    else { return nil }
    return latest
  }

  /// Says the session didn't count and what to change. Never "failed": the
  /// session didn't count, the person did not fail.
  private func notAddedNotice(_ entry: CheckHistoryEntry) -> some View {
    VStack(alignment: .leading, spacing: DSSpace.xs) {
      DSStatusChip(text: "Last session not added", tone: .attention)
      Text(
        entry.completedAllTasks
          ? "The camera couldn’t get a clear enough read to use it. Next time, try more light, hold the phone at arm’s length, take off glasses if you can, and keep still."
          : "Not every task finished, so there was nothing complete to add. A session counts once all of its tasks are done."
      )
      .font(DSFont.footnote)
      .foregroundStyle(DSPalette.textPrimary)
      .dsReadingLine()
    }
    .accessibilityElement(children: .combine)
  }

  private var readinessTitle: String {
    if !model.baselineReady { return "Learn your steady." }
    return "Ready when you are."
  }

  private var readinessDetail: String {
    if !model.baselineReady {
      return
        "\(BaselineThresholds.requiredSessionsInWordsCapitalized) high-quality sessions while sober unlock your first check."
    }
    #if INTERNAL_BUILD
    if model.guardianRelationshipIsActive {
      return "A check takes about two minutes. A concerning result can send your Guardian a minimal help request, never camera data or scores."
    }
    #endif
    return "A private check takes about two minutes and works without an account, network, location, or notifications."
  }

  private var primaryActionTitle: String {
    if !model.baselineReady { return "Record a baseline session" }
    return "Start Sober check"
  }

  private var primaryActionHint: String {
    if !model.baselineReady { return "Starts a sober baseline session" }
    return "Starts the private personal-comparison flow"
  }

  private func performPrimaryAction() {
    if !model.baselineReady {
      onStartBaseline()
    } else {
      onStartCheck()
    }
  }

  private var connectedFeatures: some View {
    DSSection("Stay connected") {
      Group {
        if dynamicTypeSize.isAccessibilitySize {
          VStack(spacing: DSSpace.sm) {
            mapFeature
            guardianFeature
          }
        } else {
          HStack(alignment: .top, spacing: DSSpace.sm) {
            mapFeature
            guardianFeature
          }
        }
      }
    }
  }

  private var mapFeature: some View {
    featureButton(
      title: "Circle Map",
      detail: mapSummary,
      symbol: model.guardianLocationSharingIsEnabled ? "location.fill" : "map.fill",
      needsAttention: model.guardianRelationshipIsActive && !model.guardianLocationSharingIsEnabled,
      action: onOpenMap
    )
  }

  private var guardianFeature: some View {
    featureButton(
      title: "Guardian",
      detail: guardianSummary,
      symbol: model.guardianRelationshipIsActive
        ? "checkmark.shield.fill" : "person.badge.shield.checkmark",
      needsAttention: !model.guardianRelationshipIsActive,
      action: onOpenGuardian
    )
  }

  private func featureButton(
    title: String,
    detail: String,
    symbol: String,
    needsAttention: Bool,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: DSSpace.sm) {
        HStack {
          Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(needsAttention ? DSPalette.accentInk : DSPalette.textPrimary)
          Spacer()
          Image(systemName: "arrow.up.right")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(DSPalette.textPrimary)
            .accessibilityHidden(true)
        }
        Text(title)
          .font(DSFont.headline)
          .foregroundStyle(DSPalette.textPrimary)
        Text(detail)
          .font(DSFont.footnote)
          .foregroundStyle(DSPalette.textPrimary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, minHeight: 126, alignment: .topLeading)
      .padding(DSSpace.md)
      .dsCardSurface()
    }
    .buttonStyle(DSPressStyle())
    .accessibilityElement(children: .combine)
    .accessibilityHint("Opens \(title)")
  }

  // MARK: - Ride

  /// The way home: the Apple Maps view of the saved place when there is one,
  /// then the ride and who can be reached. The whole card opens the Safety
  /// Plan, where any of it can be changed.
  private var rideCard: some View {
    Button(action: onOpenPlan) {
      VStack(spacing: 0) {
        // Shown only once the person has found the address on Apple Maps, and
        // only while the address still reads the same.
        if let place = model.safetyPlan.confirmedHomePlace {
          DSHomePlaceMap(
            place: place,
            placeName: model.safetyPlan.destinationDisplayName,
            height: dynamicTypeSize.isAccessibilitySize ? 96 : 132,
            cornerRadius: 0
          )
        }
        HStack(spacing: DSSpace.sm) {
          VStack(alignment: .leading, spacing: 2) {
            Text(rideTitle)
              .font(DSFont.headline)
            Text(rideDetail)
              .font(DSFont.subheadline)
              .fixedSize(horizontal: false, vertical: true)
          }
          .foregroundStyle(DSPalette.textPrimary)
          .frame(maxWidth: .infinity, alignment: .leading)
          if !dynamicTypeSize.isAccessibilitySize {
            contactInitials
          }
        }
        .padding(.horizontal, DSSpace.md)
        .padding(.vertical, DSSpace.sm + 2)
        .frame(minHeight: DSHit.primary)
      }
      .dsCardSurface()
    }
    .buttonStyle(DSPressStyle())
    .accessibilityElement(children: .ignore)
    // Collapsing the card into one element drops the button trait with it.
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel("Safety Plan, \(safetyPlanSummary)")
    .accessibilityValue(contactSummary)
    .accessibilityHint("Opens your Safety Plan")
  }

  private var rideTitle: String {
    model.safetyPlan.hasRideDestination ? safetyPlanSummary : "Safety Plan"
  }

  private var rideDetail: String {
    model.safetyPlan.hasRideDestination
      ? model.safetyPlan.trimmedHomeAddress : safetyPlanSummary
  }

  /// Up to three reachable contacts as overlapping initials, lead first.
  private var contactInitials: some View {
    let contacts = Array(model.safetyPlan.reachableContacts.prefix(3))
    return HStack(spacing: -8) {
      ForEach(Array(contacts.enumerated()), id: \.element.id) { index, contact in
        Text(String(contact.displayName.prefix(1)).uppercased())
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(Color.white)
          .frame(width: 32, height: 32)
          .background(Circle().fill(DSPalette.avatarTints[index % DSPalette.avatarTints.count]))
          .overlay(Circle().strokeBorder(DSPalette.surface, lineWidth: 2.5).padding(-2.5))
          .zIndex(Double(contacts.count - index))
      }
    }
    .padding(.leading, DSSpace.xs)
  }

  private var contactSummary: String {
    guard let lead = model.safetyPlan.leadContact else { return "No contact added" }
    return "Contact: \(contactBadge(lead))"
  }

  // MARK: - More

  private var moreCard: some View {
    DSRows {
      if model.baselineReady {
        DSRow(
          "Add to your steady",
          detail: "Record another baseline session, only while sober and rested.",
          action: onStartBaseline
        )
        DSSeparator()
      }
      DSRow(
        "How results work",
        detail: "See all three possible states without using the camera or recording a session.",
        action: onOpenHowResultsWork
      )
      DSSeparator()
      DSRow("About Sober", detail: "What it can and cannot tell you.", action: onOpenAbout)
    }
    .padding(.horizontal, DSSpace.md)
    .dsCardSurface()
  }

  @ViewBuilder
  private var scheduledCheckInCard: some View {
    DSSection("Scheduled Sober test") {
      DSCard {
        VStack(alignment: .leading, spacing: DSSpace.md) {
          HStack(alignment: .top, spacing: DSSpace.sm) {
            Image(systemName: checkInIcon)
              .font(.system(size: 20, weight: .semibold))
              .foregroundStyle(checkInNeedsAttention ? DSPalette.accentInk : DSPalette.textPrimary)
              .frame(width: 28)
            VStack(alignment: .leading, spacing: DSSpace.xxs) {
              Text(checkInTitle)
                .font(DSFont.headline)
                .foregroundStyle(DSPalette.textPrimary)
              Text(checkInDetail)
                .font(DSFont.footnote)
                .foregroundStyle(DSPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            }
          }

          switch model.guardianCheckInEvaluation {
          case .due:
            Button("Take scheduled Sober test", action: onStartScheduledCheckIn)
              .buttonStyle(DSPrimaryButtonStyle())
          case .needsLocation, .locationUncertain:
            Button("Check whether I’m at Home", action: onEvaluateCheckInLocation)
              .buttonStyle(DSSecondaryButtonStyle())
              .disabled(model.guardianIsWorking)
          case .needsHome:
            Button("Save private Home location", action: onOpenGuardian)
              .buttonStyle(DSSecondaryButtonStyle())
          case .upcoming, .completed, .waivedAtHome, .inactive:
            Button("Manage schedule", action: onOpenGuardian)
              .buttonStyle(DSTertiaryButtonStyle())
          }

          if model.guardianCheckInPlan?.condition == .awayFromHome {
            Text("Location is checked once on this iPhone after your tap. Your Guardian never receives the coordinate or distance."
            )
            .font(DSFont.footnote)
            .foregroundStyle(DSPalette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    }
  }

  private var showsScheduledCheckIn: Bool {
    model.guardianSession?.role == .person && model.guardianCheckInPlan?.state == .active
  }

  private var checkInNeedsAttention: Bool {
    switch model.guardianCheckInEvaluation {
    case .due, .needsHome, .needsLocation, .locationUncertain: true
    case .upcoming, .completed, .waivedAtHome, .inactive: false
    }
  }

  private var checkInTitle: String {
    switch model.guardianCheckInEvaluation {
    case let .upcoming(occurrence):
      "Scheduled for \(occurrence.dueAt.formatted(date: .omitted, time: .shortened))"
    case let .due(occurrence):
      Date() > occurrence.graceEndsAt ? "Scheduled check-in overdue" : "Scheduled check-in ready"
    case .needsHome: "Home location needed"
    case .needsLocation: "Is tonight’s check-in required?"
    case .locationUncertain: "Location needs another look"
    case .completed: "Today’s check-in completed"
    case .waivedAtHome: "No check-in needed at Home"
    case .inactive: "Scheduled check-in"
    }
  }

  private var checkInDetail: String {
    switch model.guardianCheckInEvaluation {
    case .upcoming: "You accepted this daily reminder in Guardian Mode."
    case .due: "Complete the same private live test. Only completion, never the result, is shown to your Guardian."
    case .needsHome: "Stand at Home and save that location before Sober can evaluate this condition."
    case .needsLocation: "Tap below for a one-time, on-device distance check."
    case .locationUncertain: "The previous reading was too close to the 200-meter boundary. Move into open sky and retry."
    case .completed: "Your Guardian can see completion, but not the result or measurements."
    case .waivedAtHome: "The on-device check placed you within 200 meters of your saved Home."
    case .inactive: "Open Guardian Mode to review the plan."
    }
  }

  private var checkInIcon: String {
    switch model.guardianCheckInEvaluation {
    case .completed: "checkmark.circle.fill"
    case .waivedAtHome: "house.fill"
    case .due: "exclamationmark.circle.fill"
    case .needsHome, .needsLocation, .locationUncertain: "location.circle.fill"
    case .upcoming, .inactive: "calendar.badge.clock"
    }
  }

  private var mapSummary: String {
    guard model.guardianRelationshipIsActive else { return "Connect a Guardian to begin" }
    if model.guardianLocationSharingIsEnabled {
      if let captured = model.guardianLocationSharing?.latestLocation?.capturedDate {
        return "Updated \(captured.formatted(.relative(presentation: .named)))"
      }
      return "Sharing on, waiting for an update"
    }
    return "Open the private family map"
  }

  private var guardianSummary: String {
    if model.guardianRelationshipIsActive {
      return model.guardianSession?.role == .guardian
        ? "Ready to respond to help" : "Connected for help requests"
    }
    if model.guardianInviteCode != nil { return "Invite ready to share" }
    return "Pair a parent or trusted person"
  }

  private func contactBadge(_ lead: GuardianContact) -> String {
    let others = model.safetyPlan.otherReachableContacts.count
    return others == 0 ? lead.displayName : "\(lead.displayName) +\(others)"
  }

  private var safetyPlanSummary: String {
    if model.safetyPlan.hasRideDestination {
      return model.safetyPlan.rideCarriesDestination
        ? "\(model.safetyPlan.preferredRide) to \(model.safetyPlan.destinationDisplayName)"
        : "\(model.safetyPlan.preferredRide) · add the destination in the app"
    }
    return "Add a named destination, ride, and direct contact"
  }

  private var founderTools: some View {
    DSSection("Founder tools") {
      DSRows {
        DSRow(
          "Research Center",
          detail: "Consent, local sessions, export, and deletion",
          action: onOpenResearch
        )
        DSSeparator()
        DSRow(
          "Preview concerning result",
          detail: "Uses labeled sample data and never sends an alert",
          action: { onOpenFounderScenario(.signals) }
        )
        DSSeparator()
        DSRow(
          "Preview inconclusive result",
          detail: "Shows the capture-quality refusal path",
          action: { onOpenFounderScenario(.inconclusive) }
        )
        DSSeparator()
        DSRow(
          "Preview no-signals result",
          detail: "Still does not say safe to drive",
          action: { onOpenFounderScenario(.noSignals) }
        )
      }
      .padding(.horizontal, DSSpace.md)
      .dsCardSurface()
    }
  }

  private var evidenceNote: some View {
    HStack(alignment: .top, spacing: DSSpace.sm) {
      Image(systemName: "exclamationmark.shield")
        .foregroundStyle(DSPalette.accentInk)
      Text("Sober is not clinically validated and must not be used to decide whether to drive.")
        .font(DSFont.footnote)
        .foregroundStyle(DSPalette.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.horizontal, DSSpace.xxs)
  }
}
