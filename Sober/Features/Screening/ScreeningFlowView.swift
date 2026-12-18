import SwiftUI

enum ScreeningStep: Int, CaseIterable {
  case attestation
  case environment
  case reaction
  case tracking
  case timing
  case gaze
  case analyzing
  case result
  case baselineComplete

  /// The steps whose numbers come from the wall clock.
  ///
  /// Reaction latency is the gap between a target appearing and the tap; the
  /// timing and gaze tasks run on elapsed time. Time spent outside the
  /// foreground lands inside those measurements.
  static let timedTasks: [ScreeningStep] = [.reaction, .tracking, .timing, .gaze]

  /// Calibration, the self-report and the result screens have nothing running,
  /// so leaving the app there costs nothing and must not raise a recovery
  /// screen -- doing so would make a notification during setup feel like a
  /// crash.
  static func isTimedTask(_ step: ScreeningStep) -> Bool {
    switch step {
    case .reaction, .tracking, .timing, .gaze:
      return true
    case .attestation, .environment, .analyzing, .result, .baselineComplete:
      return false
    }
  }

  static func taskName(for step: ScreeningStep) -> String {
    switch step {
    case .reaction: "the reaction task"
    case .tracking: "the tracking task"
    case .timing: "the timing task"
    case .gaze: "the guided gaze task"
    default: "that task"
    }
  }
}

struct ScreeningFlowView: View {
  let configuration: ScreeningLaunch

  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @StateObject private var faceTracking = FaceTrackingService()
  @State private var step: ScreeningStep
  @State private var selfReport: SelfReport = .no
  @State private var reactionTime = 0.0
  @State private var reactionMisses = 0
  @State private var reactionMedian: Double?
  @State private var reactionIncorrectChoices: Int?
  @State private var reactionAnticipations: Int?
  @State private var reactionMissedResponses: Int?
  @State private var reactionVariability: Double?
  @State private var reactionTrialCount: Int?
  @State private var reactionSummary: ChoiceReactionSummary?
  @State private var trackingError: Double?
  @State private var trackingWasMeasured = true
  @State private var timingError = 0.0
  @State private var gazeSmoothness = 0.0
  @State private var qualityScore = 1.0
  @State private var ocularSummary: GazeCaptureSummary?
  @State private var outcome: ScreeningOutcome?
  @State private var showingExitAlert = false
  /// Set when analysis finishes while "Leave this check?" is up. The alert
  /// promises nothing is saved, so scoring waits for the person's answer.
  @State private var scoringDeferredByExitAlert = false
  @State private var sessionStartedAt = Date()
  @State private var baselineAccepted = false
  @State private var baselineCompletionState = BaselineCompletionState(reason: .ready)
  @State private var didSubmitCheckInCompletion = false
  /// Set when the app left the foreground during a timed task. Non-nil means the
  /// current task's reading has been discarded and the recovery screen is up.
  @State private var interruptedStep: ScreeningStep?
  /// Bumped to force a task view to be rebuilt from scratch on redo, so no
  /// partial state survives the interruption.
  @State private var taskAttempt = 0

  private let engine = ScreeningEngine()

  init(configuration: ScreeningLaunch) {
    self.configuration = configuration
    if configuration.scenario == .live {
      _step = State(initialValue: .attestation)
    } else {
      _step = State(initialValue: .result)
      #if INTERNAL_BUILD
      _outcome = State(
        initialValue: ScreeningEngine().evaluate(
          selfReport: .no,
          metrics: .demoClear,
          founderScenario: configuration.scenario
        ))
      #elseif DEBUG
      _outcome = State(
        initialValue: ScreeningEngine().uiTestPreview(for: configuration.scenario)
      )
      #else
      // Public Release has no non-live route. If a future caller constructs
      // one anyway, refuse to fabricate a result and fall back to the normal
      // measured-data evaluator.
      _outcome = State(
        initialValue: ScreeningEngine().evaluate(
          selfReport: .no,
          metrics: .demoClear
        ))
      #endif
    }
  }

  private var guardianAlertState: GuardianAlertPresentationState {
    #if INTERNAL_BUILD
    if configuration.scenario != .live {
      return configuration.scenario == .signals ? .preview : .notRequired
    }
    return model.guardianAlertState
    #else
    return .notRequired
    #endif
  }

  var body: some View {
    ZStack(alignment: .top) {
      Group {
        // Removing the task from the hierarchy is the cancellation boundary.
        // An overlay alone would leave its timers and callbacks running behind
        // the recovery screen, allowing an interrupted reading to finish.
        if interruptedStep == nil {
          switch step {
          case .attestation:
            if configuration.mode == .baseline {
              BaselineAttestationView { step = firstCaptureStep }
            } else {
              SelfReportView(runsWithoutEyeTask: usesNoCameraProtocol) { answer in
                handleSelfReport(answer)
              } onAccessibilityRoute: { answer in
                handleAccessibilityUnavailableRoute(answer)
              }
            }
          case .environment:
            CameraCalibrationView(service: faceTracking) {
              step = .reaction
            }
          case .reaction:
            ReactionTaskView { summary in
              guard interruptedStep == nil else { return }
              reactionSummary = summary
              reactionTime = summary.averageMilliseconds
              reactionMedian = summary.medianMilliseconds
              reactionMisses = summary.totalErrors
              reactionIncorrectChoices = summary.incorrectChoices
              reactionAnticipations = summary.anticipations
              reactionMissedResponses = summary.misses
              reactionVariability = summary.variabilityMilliseconds
              reactionTrialCount = summary.trials.count
              step = .tracking
            }
          case .tracking:
            MotorTrackingTaskView { result in
              guard interruptedStep == nil else { return }
              trackingError = result.wasMeasured ? result.error : nil
              trackingWasMeasured = result.wasMeasured
              step = .timing
            }
          case .timing:
            TimeEstimateTaskView { error in
              guard interruptedStep == nil else { return }
              timingError = error
              // No camera, no eye task: go straight to scoring rather than to a
              // screen that can only ever report "unsupported".
              step = usesNoCameraProtocol ? .analyzing : .gaze
            }
          case .gaze:
            OcularTaskView(
              service: faceTracking,
              onComplete: { summary in
                guard interruptedStep == nil else { return }
                ocularSummary = summary
                gazeSmoothness = summary.smoothnessRisk
                qualityScore = summary.qualityScore
                step = .analyzing
              },
              onRetryCalibration: {
                // Back to setup with a fresh attempt, so the abandoned capture
                // leaves nothing behind.
                taskAttempt += 1
                step = .environment
              },
              onEndCheck: { dismiss() }
            )
          case .analyzing:
            AnalyzingView {
              if showingExitAlert {
                scoringDeferredByExitAlert = true
              } else {
                finishScoring()
              }
            }
          case .result:
            if let outcome {
              DSIntegratedResultScreen(
                outcome: outcome,
                safetyPlan: model.safetyPlan,
                isSample: configuration.scenario != .live,
                guardianAlertState: guardianAlertState,
                onRetryGuardianAlert: {
                  #if INTERNAL_BUILD
                  beginGuardianAlert(for: outcome)
                  #endif
                }
              ) {
                dismiss()
              }
              .environment(\.colorScheme, systemColorScheme)
            }
          case .baselineComplete:
            BaselineCompleteView(
              sessions: model.baselineSessions,
              accepted: baselineAccepted,
              completionState: baselineCompletionState,
              onDone: { dismiss() }
            )
          }
        }
      }
      .id("\(step.rawValue)-\(taskAttempt)")
      .transition(
        reduceMotion
          ? .opacity
          : .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 10)),
            removal: .opacity.combined(with: .offset(x: -8))
          )
      )
      .animation(reduceMotion ? nil : SoberMotion.screen, value: step)

      if canExit {
        HStack {
          Spacer()
          Button {
            showingExitAlert = true
          } label: {
            Image(systemName: "xmark")
              .font(DSFont.subheadlineStrong)
              .foregroundStyle(Palette.textSecondary)
              .frame(width: 44, height: 44)
              .soberGlassCircle()
          }
          .accessibilityLabel("Exit check")
        }
        .padding(.horizontal, DSSpace.md)
        .padding(.top, DSSpace.xxs)
      }

      if let interruptedStep {
        InterruptedTaskView(
          taskName: ScreeningStep.taskName(for: interruptedStep),
          onRestartTask: restartInterruptedTask,
          onEndCheck: { dismiss() }
        )
        .transition(.opacity)
        .zIndex(2)
      }
    }
    // The whole flow is locked to the dark scheme. Screen brightness moves
    // the eye measurements, so the tasks must look the same in light mode as
    // they did when every stored baseline was recorded. The result is the one
    // step that follows the system setting; see `systemColorScheme`.
    .preferredColorScheme(.dark)
    // A timed task measured across a backgrounding records the interruption as
    // the person's reaction. Catch it at the moment focus is lost rather than on
    // return, so the task view is already torn down by the time it resumes.
    .onChange(of: scenePhase) { _, phase in
      guard phase != .active,
        interruptedStep == nil,
        configuration.scenario == .live,
        ScreeningStep.isTimedTask(step)
      else { return }
      interruptedStep = step
    }
    .task {
      if configuration.scenario == .live { model.prepareGuardianForNewCheck() }
    }
    .task(id: model.guardianAlertState) {
      guard step == .result,
        configuration.scenario == .live,
        outcome?.state == .signalsDetected,
        model.guardianAlertState == .requestingHelp
      else { return }
      while !Task.isCancelled, model.guardianAlertState == .requestingHelp {
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }
        await model.reconcileActiveGuardianAlert()
      }
    }
    .interactiveDismissDisabled()
    .alert("Leave this check?", isPresented: $showingExitAlert) {
      Button("Keep going", role: .cancel) {
        if scoringDeferredByExitAlert {
          scoringDeferredByExitAlert = false
          finishScoring()
        }
      }
      Button("Leave check", role: .destructive) {
        scoringDeferredByExitAlert = false
        dismiss()
      }
    } message: {
      Text("Progress from this check won’t be saved.")
    }
  }

  /// Light or dark as the person has their iPhone set, read from the screen
  /// because this flow's own environment is locked dark. Only the result uses
  /// it: its header covers the status bar, which the lock keeps white.
  private var systemColorScheme: ColorScheme {
    let screen = UIApplication.shared.connectedScenes
      .compactMap { ($0 as? UIWindowScene)?.screen }
      .first
    return screen?.traitCollection.userInterfaceStyle == .light ? .light : .dark
  }

  private var canExit: Bool {
    step != .result && step != .baselineComplete && step != .analyzing
      && configuration.scenario == .live
      && interruptedStep == nil
  }


  /// Rebuilds the task from scratch. Discarding the partial reading is what
  /// `taskAttempt` is for: the view's `id` changes, so no state survives.
  private func restartInterruptedTask() {
    guard let interruptedStep else { return }
    taskAttempt += 1
    step = interruptedStep
    self.interruptedStep = nil
  }

  private func handleSelfReport(_ answer: SelfReport) {
    selfReport = answer
    guard answer == .no else {
      let metrics = ScreeningMetrics(
        reactionTimeMilliseconds: 0,
        reactionMisses: 0,
        reactionWasMeasured: false,
        trackingError: nil,
        timeEstimateError: 0,
        timingWasMeasured: false,
        gazeSmoothness: nil,
        qualityScore: 0,
        completedAllTasks: false
      )
      let earlyOutcome = engine.evaluate(
        selfReport: answer, metrics: metrics, protocolVariant: activeProtocolVariant)
      presentOutcome(earlyOutcome)
      Task {
        await model.recordCompletedSession(
          mode: .check,
          selfReport: answer,
          metrics: metrics,
          reactionSummary: nil,
          ocularSummary: nil,
          startedAt: sessionStartedAt,
          outcome: earlyOutcome,
          protocolVariant: activeProtocolVariant
        )
      }
      return
    }
    step = firstCaptureStep
  }

  private func handleAccessibilityUnavailableRoute(_ answer: SelfReport) {
    selfReport = answer
    let metrics = ScreeningMetrics(
      reactionTimeMilliseconds: 0,
      reactionMisses: 0,
      reactionWasMeasured: false,
      trackingError: nil,
      timeEstimateError: 0,
      timingWasMeasured: false,
      gazeSmoothness: nil,
      qualityScore: 0,
      completedAllTasks: false
    )
    let unavailableOutcome = engine.evaluate(
      selfReport: answer, metrics: metrics, protocolVariant: activeProtocolVariant)
    presentOutcome(unavailableOutcome)
    Task {
      await model.recordCompletedSession(
        mode: .check,
        selfReport: answer,
        metrics: metrics,
        reactionSummary: nil,
        ocularSummary: nil,
        startedAt: sessionStartedAt,
        outcome: unavailableOutcome,
        protocolVariant: activeProtocolVariant
      )
    }
  }

  /// True on hardware with no TrueDepth camera -- every iPhone without Face ID,
  /// and every simulator. Never true for a *denied* camera: someone who can grant
  /// access gets the full check, so a denial is not a way to skip the eye task.
  /// Asked of the model so the check and baseline readiness cannot disagree.
  private var usesNoCameraProtocol: Bool { model.nextCheckVariant == .noCamera }

  private var firstCaptureStep: ScreeningStep {
    usesNoCameraProtocol ? .reaction : .environment
  }

  private var activeProtocolVariant: OcularProtocolVariant {
    usesNoCameraProtocol ? .noCamera : (ocularSummary?.protocolVariant ?? .full)
  }

  private func finishScoring() {
    let protocolVariant = activeProtocolVariant
    let metrics = ScreeningMetrics(
      reactionTimeMilliseconds: reactionTime,
      reactionMisses: reactionMisses,
      reactionMedianMilliseconds: reactionMedian,
      reactionIncorrectChoices: reactionIncorrectChoices,
      reactionAnticipations: reactionAnticipations,
      reactionMissedResponses: reactionMissedResponses,
      reactionVariabilityMilliseconds: reactionVariability,
      reactionTrialCount: reactionTrialCount,
      trackingError: trackingError,
      timeEstimateError: timingError,
      // `gazeSmoothness` and `qualityScore` start at values that describe a
      // camera run. Without a camera that run never happens and nothing
      // overwrites them, so storing them files a gaze figure of 0 and a
      // perfect capture score into a session that looked at neither. The
      // engine already treats a camera-free baseline as carrying no gaze
      // statistic; these are the values that make that true.
      gazeSmoothness: protocolVariant == .noCamera ? nil : gazeSmoothness,
      qualityScore: protocolVariant == .noCamera ? 0 : qualityScore,
      // A task the participant could not perform is not a completed task.
      completedAllTasks: trackingWasMeasured
    )

    if configuration.mode == .baseline {
      // Without a camera there is no capture quality to judge, so a session
      // counts when its three tasks were all measured. That mirrors
      // BaselineProfileEngine's noCamera eligibility rule.
      if protocolVariant == .noCamera {
        baselineAccepted =
          metrics.completedAllTasks && metrics.reactionWasMeasured && metrics.timingWasMeasured
        baselineCompletionState = BaselineCompletionState(
          reason: baselineAccepted ? .ready : .taskUnavailable)
      } else {
        baselineAccepted =
          metrics.completedAllTasks && metrics.qualityScore >= BaselineThresholds.minimumQuality
        baselineCompletionState = BaselineCompletionState(
          reason: baselineAccepted
            ? .ready : (trackingWasMeasured ? .captureQualityTooLow : .taskUnavailable)
        )
      }
      Task {
        await model.recordCompletedSession(
          mode: .baseline,
          selfReport: .no,
          metrics: metrics,
          reactionSummary: reactionSummary,
          ocularSummary: ocularSummary,
          startedAt: sessionStartedAt,
          protocolVariant: protocolVariant
        )
        // The write has finished by now, so the completion screen can tell the
        // truth instead of the optimistic state set before it started.
        if model.localDataError == .sessionNotSaved {
          baselineAccepted = false
          baselineCompletionState = BaselineCompletionState(reason: .notSaved)
        }
        step = .baselineComplete
      }
      return
    }

    let scoredOutcome = engine.evaluate(
      selfReport: selfReport,
      metrics: metrics,
      personalBaseline: model.personalBaseline(for: protocolVariant),
      protocolVariant: protocolVariant
    )
    presentOutcome(scoredOutcome)
    Task {
      await model.recordCompletedSession(
        mode: .check,
        selfReport: selfReport,
        metrics: metrics,
        reactionSummary: reactionSummary,
        ocularSummary: ocularSummary,
        startedAt: sessionStartedAt,
        outcome: scoredOutcome,
        protocolVariant: protocolVariant
      )
    }
  }

  private func presentOutcome(_ newOutcome: ScreeningOutcome) {
    outcome = newOutcome
    step = .result
    #if INTERNAL_BUILD
    beginGuardianAlert(for: newOutcome)
    submitScheduledCheckInCompletionIfNeeded()
    #else
    model.clearGuardianAlertPresentation()
    #endif
  }

  #if INTERNAL_BUILD
  private func submitScheduledCheckInCompletionIfNeeded() {
    guard !didSubmitCheckInCompletion,
      configuration.scenario == .live,
      let occurrenceID = configuration.guardianCheckInOccurrenceID
    else { return }
    didSubmitCheckInCompletion = true
    Task { await model.completeGuardianCheckIn(occurrenceID: occurrenceID) }
  }

  private func beginGuardianAlert(for outcome: ScreeningOutcome) {
    guard configuration.scenario == .live else {
      model.presentGuardianSample(for: outcome)
      return
    }
    guard outcome.state == .signalsDetected else {
      model.clearGuardianAlertPresentation()
      return
    }
    Task { await model.beginConcerningGuardianAlert() }
  }
  #endif
}

struct FlowContainer<Content: View>: View {
  let progress: Int?
  @ViewBuilder let content: Content

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DSSpace.lg) {
        if let progress {
          StepProgress(current: progress, total: 5)
            .padding(.trailing, DSSpace.xxl)
        }
        content
      }
      .soberEntrance()
      .padding(.horizontal, DSSpace.margin)
      .padding(.top, DSSpace.xxl)
      .padding(.bottom, DSSpace.lg)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .soberBackground()
  }
}

private struct BaselineAttestationView: View {
  let onContinue: () -> Void
  @State private var attested = false

  var body: some View {
    FlowContainer(progress: nil) {
      ScreenHeader(
        eyebrow: "Sober baseline",
        title: "Only record your normal.",
        detail:
          "A baseline is useful only when it reflects you sober, rested, and feeling like yourself."
      )

      SoberCard {
        Toggle(isOn: $attested) {
          Text(
            "I haven’t used alcohol, cannabis, stimulants, opioids, or other impairing substances in the last 4 hours, and I feel rested."
          )
          .font(DSFont.headline)
          .fixedSize(horizontal: false, vertical: true)
        }
        .tint(Palette.primary)
      }

      Button("Begin baseline session", action: onContinue)
        .buttonStyle(PrimaryActionButtonStyle())
        .disabled(!attested)

      Text("Don’t use a baseline session to decide whether to drive.")
        .font(DSFont.footnote)
        .foregroundStyle(Palette.textSecondary)
        .frame(maxWidth: .infinity, alignment: .center)
    }
  }
}

private struct SelfReportView: View {
  /// No TrueDepth camera, so the check will run without the eye task.
  let runsWithoutEyeTask: Bool
  let onContinue: (SelfReport) -> Void
  let onAccessibilityRoute: (SelfReport) -> Void
  @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
  @State private var selection: SelfReport?

  var body: some View {
    FlowContainer(progress: nil) {
      ScreenHeader(
        eyebrow: "Before the check",
        title: "Have you had anything to drink or taken anything in the last 4 hours?",
        detail:
          "Be honest with yourself. Your answer is stored in the app, is not uploaded to Sober, and overrides the task result."
      )

      VStack(spacing: DSSpace.xs) {
        answerButton("Yes", value: .yes)
        answerButton("I’m not sure", value: .unsure)
        answerButton("No", value: .no)
      }

      if let selection, selection != .no {
        SoberCard {
          HStack(alignment: .top, spacing: DSSpace.sm) {
            Image(systemName: "hand.raised.fill")
              .foregroundStyle(Palette.warning)
            Text(
              "We won’t run tasks to talk you out of what you already know. Safer options come next."
            )
            .font(DSFont.subheadlineStrong)
            .fixedSize(horizontal: false, vertical: true)
          }
        }
      }

      // Said before the tasks rather than after, while the person is still
      // deciding how much weight to give the result. A camera-free check has
      // one fewer signal, and "No changes detected" from it covers less.
      if runsWithoutEyeTask, selection == .no {
        Text(
          "This iPhone has no TrueDepth camera, so the check leaves out the eye task. It measures three things instead of four and can miss a change the eye task would catch."
        )
        .font(DSFont.subheadline)
        .foregroundStyle(Palette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
      }

      if isVoiceOverEnabled {
        SoberCard {
          VStack(alignment: .leading, spacing: DSSpace.xs) {
            Text("I can’t do the visual tasks")
              .font(DSFont.headline)
            Text("The visual tasks need sight and a steady drag. You can skip them and still get to the safer next step.")
              .font(DSFont.subheadline)
              .foregroundStyle(Palette.textSecondary)
          }
        }

        Button("Skip the visual tasks") {
          onAccessibilityRoute(selection ?? .no)
        }
        .buttonStyle(SecondaryActionButtonStyle(tint: Palette.warning))
      }

      Button(selection == .no ? "Continue to setup" : "See safer options") {
        if let selection { onContinue(selection) }
      }
      .buttonStyle(
        PrimaryActionButtonStyle(tint: selection == .no ? Palette.primary : Palette.warning)
      )
      .disabled(selection == nil)
      .opacity(selection == nil ? 0.42 : 1)

      Text("Sober never returns a no-signals result after reported use.")
        .font(DSFont.footnote)
        .foregroundStyle(Palette.textSecondary)
        .frame(maxWidth: .infinity, alignment: .center)
    }
  }

  private func answerButton(_ title: String, value: SelfReport) -> some View {
    // These are a radio group. The checkmark says which is chosen visually, but
    // VoiceOver announced every option as a plain button, so a blind person had
    // no way to hear their own answer back on the one screen that asks whether
    // they have been drinking.
    Button {
      selection = value
    } label: {
      HStack {
        Text(title).font(DSFont.headline)
        Spacer()
        Image(systemName: selection == value ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(selection == value ? Palette.primary : Palette.textSecondary)
      }
      .foregroundStyle(Palette.textPrimary)
      .padding(.horizontal, DSSpace.md)
      .frame(minHeight: DSHit.primary)
      .background(
        Palette.cardBackground, in: RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
          .stroke(
            selection == value ? Palette.primary : Palette.secondary.opacity(0.2), lineWidth: 1)
      }
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selection == value ? [.isButton, .isSelected] : .isButton)
    .accessibilityValue(selection == value ? "Selected" : "Not selected")
  }
}

private struct AnalyzingView: View {
  let onComplete: () -> Void

  var body: some View {
    VStack(spacing: DSSpace.lg) {
      SignalHalo(size: 238)
      VStack(spacing: DSSpace.xs) {
        Text("Comparing your signals")
          .font(DSFont.title)
          .dsTitleTracking()
        Text("Reaction · tracking · timing · guided gaze")
          .font(DSFont.footnote)
          .foregroundStyle(DSPalette.textSecondary)
      }
    }
    .soberEntrance()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .soberBackground()
    .task {
      try? await Task.sleep(for: .milliseconds(900))
      // A dismissed check cancels this task; `try?` swallows that, and
      // completing anyway recorded a session the person had abandoned.
      guard !Task.isCancelled else { return }
      onComplete()
    }
  }
}

private struct BaselineCompleteView: View {
  let sessions: Int
  let accepted: Bool
  let completionState: BaselineCompletionState
  let onDone: () -> Void

  var body: some View {
    VStack(spacing: DSSpace.lg) {
      Spacer()
      SignalHalo(tone: Palette.item0, size: 210, isActive: false)
        .soberEntrance(order: 0)
      VStack(spacing: DSSpace.xs) {
        Text(accepted ? "Baseline recorded" : completionState.title)
          .font(DSFont.hero)
          .dsHeroTracking()
        Text(
          accepted
            ? (sessions >= BaselineThresholds.requiredSessions
              ? "Your personal baseline is ready."
              : "\(BaselineThresholds.requiredSessions - sessions) sober session\(BaselineThresholds.requiredSessions - sessions == 1 ? "" : "s") still needed.")
            : completionState.message
        )
        .foregroundStyle(Palette.textSecondary)
        .multilineTextAlignment(.center)
      }
      .soberEntrance(order: 1)
      SoberCard {
        Text(
          "This was calibration, not a driving result. It does not mean you’re sober or safe to drive."
        )
        .font(DSFont.subheadlineStrong)
        .fixedSize(horizontal: false, vertical: true)
      }
      .soberEntrance(order: 2)
      Spacer()
      Button("Return home", action: onDone)
        .buttonStyle(PrimaryActionButtonStyle())
        .soberEntrance(order: 3)
    }
    .padding(DSSpace.margin)
    .soberBackground()
  }
}
