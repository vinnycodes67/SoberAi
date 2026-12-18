#if INTERNAL_BUILD
import SwiftUI

struct ResearchModeView: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var exportURL: URL?
  @State private var preparingExport = false
  @State private var showingDeleteConfirmation = false
  /// Lateral hold (exploratory). Off unless turned on here.
  @AppStorage(LateralHoldSetting.key) private var lateralHoldEnabled = false

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          ScreenHeader(
            eyebrow: "Research Center",
            title: "Build evidence, not confidence theater.",
            detail:
              "Sober stores structured task data locally. It does not train itself, upload raw face video, or claim clinical accuracy."
          )

          consentCard
          baselineCard
          captureBenchmarkCard
          eyeMeasuresCard
          calibratedGazeCard
          lateralHoldCard
          deviceQACard
          contextCard
          dataCard

          if let error = model.researchDataError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
              .font(DSFont.footnote)
              .foregroundStyle(Palette.warning)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .padding(22)
      }
      .soberBackground()
      .navigationTitle("Research Mode")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    .task { await model.reloadResearchData() }
    .alert("Delete all local research data?", isPresented: $showingDeleteConfirmation) {
      Button("Cancel", role: .cancel) {}
      Button("Delete", role: .destructive) {
        Task {
          await model.deleteAllResearchData()
          exportURL = nil
        }
      }
    } message: {
      Text(
        "This deletes stored sessions, the measured baseline, and any export file from this "
          + "installation. Older device backups are managed separately in Apple settings."
      )
    }
  }

  private var consentCard: some View {
    SoberCard {
      VStack(alignment: .leading, spacing: 14) {
        Toggle(isOn: $model.researchConsent) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Record checks for research")
              .font(DSFont.headline)
            Text("Store completed check sessions locally for export and future offline analysis")
              .font(DSFont.footnote)
              .foregroundStyle(Palette.textSecondary)
          }
        }
        .tint(Palette.primary)

        Divider().overlay(Palette.secondary.opacity(0.2))

        Label(
          "Baseline sessions are stored locally for your personal reference. If you enable research later, earlier baselines are included in the export; this switch also adds ordinary checks.",
          systemImage: "lock.iphone"
        )
        .font(DSFont.footnote)
        .foregroundStyle(Palette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var baselineCard: some View {
    SoberCard {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          VStack(alignment: .leading, spacing: 3) {
            Text("Measured sober baseline")
              .font(DSFont.headline)
            Text("Only complete sessions with camera quality ≥72% count")
              .font(DSFont.footnote)
              .foregroundStyle(Palette.textSecondary)
          }
          Spacer()
          Text("\(eligibleBaselineCount)/5")
            .font(DSFont.title.monospacedDigit())
            .foregroundStyle(Palette.primary)
        }

        HStack(spacing: 7) {
          ForEach(0..<5, id: \.self) { index in
            Capsule()
              .fill(index < eligibleBaselineCount ? Palette.primary : Palette.secondary.opacity(0.22))
              .frame(height: 7)
          }
        }

        if let profile = model.baselineProfile, profile.excludedSessionCount > 0 {
          Text("\(profile.excludedSessionCount) session\(profile.excludedSessionCount == 1 ? " was" : "s were") excluded for incomplete or low-quality capture.")
            .font(DSFont.footnote)
            .foregroundStyle(Palette.warning)
        }

        let fullCount = model.baselineVariantBreakdown[.full]?.eligibleSessionCount ?? 0
        let reducedCount = model.baselineVariantBreakdown[.reducedMotion]?.eligibleSessionCount ?? 0
        Text("Full-protocol baseline: \(fullCount)/5 • Reduced-motion baseline: \(reducedCount)/5")
          .font(DSFont.footnote)
          .foregroundStyle(Palette.primary)

        Text("Median and median absolute deviation are calculated locally. These values are research features and do not change the prototype scorer.")
          .font(DSFont.footnote)
          .foregroundStyle(Palette.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  /// Vision performance from real captures on this phone (HANDOFF 2.12). It
  /// says nothing until a capture with telemetry exists, so no figure here is
  /// ever a placeholder.
  private var captureBenchmarkCard: some View {
    SoberCard {
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Capture benchmark")
            .font(DSFont.headline)
          Text("Measured from eye-task captures on this iPhone. Stays on the device.")
            .font(DSFont.footnote)
            .foregroundStyle(Palette.textSecondary)
        }

        if let report = CaptureBenchmarkReport(
          model.researchSessions.compactMap { $0.ocularSummary?.telemetry })
        {
          benchmarkRow("Captures", "\(report.captures)")
          benchmarkRow("Face found (median)", "\(Int((report.medianDetectionRate * 100).rounded()))% of frames")
          benchmarkRow("Captures that lost tracking", "\(report.capturesWithTrackingLoss)")
          benchmarkRow("Recovery after a loss (median)", milliseconds(report.medianRecoveryMilliseconds))
          benchmarkRow("Processing delay (median)", milliseconds(report.medianLatencyMilliseconds))
          benchmarkRow("Processing delay (worst p95)", milliseconds(report.worstP95LatencyMilliseconds))
          benchmarkRow("Captures with another face", "\(report.capturesWithAnotherFace)")
          benchmarkRow(
            "Clear / marginal / unusable",
            "\(report.verdicts[.valid, default: 0]) / \(report.verdicts[.degraded, default: 0]) / \(report.verdicts[.invalid, default: 0])")
        } else {
          Text("No eye-task capture has recorded telemetry yet.")
            .font(DSFont.footnote)
            .foregroundStyle(Palette.textSecondary)
        }
      }
    }
  }

  /// Detailed eye measures from the most recent capture that recorded them
  /// (HANDOFF 2.5). Recorded, not scored. Each phase shows its coverage
  /// beside its values, and anything not measured says so.
  private var eyeMeasuresCard: some View {
    SoberCard {
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Eye measures (latest capture)")
            .font(DSFont.headline)
          Text("Engineering measures from ARKit eye angles. Recorded for research, not used in the result.")
            .font(DSFont.footnote)
            .foregroundStyle(Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }

        if let metrics = latestEyeMeasures {
          benchmarkRow("Valid samples", percent(metrics.validity.valid))
          benchmarkRow(
            "Closed / head moved / low confidence",
            "\(percent(metrics.validity.eyesClosed)) / \(percent(metrics.validity.headMoved)) / \(percent(metrics.validity.lowConfidence))")
          noiseRows(metrics.noiseFloor)
          if let screen = metrics.screenGaze {
            benchmarkRow("Gaze on screen", percent(screen.onScreenFraction))
            benchmarkRow("Viewing distance (median)", centimetres(screen.medianViewingDistanceMetres))
          }
          if let calibration = metrics.calibration {
            benchmarkRow(
              "Calibration points used", "\(calibration.pointsUsed) of \(calibration.pointsScheduled)")
            benchmarkRow("Calibration residual (RMS)", degrees(calibration.residualRMSDegrees))
            benchmarkRow("Calibration met its quality bar", calibration.passed ? "Yes" : "No")
          }
          benchmarkRow("Fixation coverage", percent(metrics.coverage.fixation))
          benchmarkRow("Fixation spread (RMS)", degrees(metrics.fixation?.dispersionRMSDegrees))
          benchmarkRow("Longest steady fixation", milliseconds(metrics.fixation?.longestStableMilliseconds))
          benchmarkRow("Saccades during fixation", count(metrics.fixation?.intrusiveSaccadeCount))
          if metrics.coverage.horizontalPursuit != nil {
            pursuitRows("Side to side", metrics.coverage.horizontalPursuit, metrics.horizontalPursuit)
            pursuitRows("Up and down", metrics.coverage.verticalPursuit, metrics.verticalPursuit)
            if let screen = metrics.screenGaze {
              // Correlation with the dot, head-free screen gaze first. A
              // negative screen value means a screen axis is backwards.
              benchmarkRow(
                "Side to side follows dot (screen / head-relative)",
                "\(ratio(screen.horizontalScreenCorrelation)) / \(ratio(screen.horizontalEyeInHeadCorrelation))")
              benchmarkRow(
                "Up and down follows dot (screen / head-relative)",
                "\(ratio(screen.verticalScreenCorrelation)) / \(ratio(screen.verticalEyeInHeadCorrelation))")
            }
          }
          benchmarkRow("Jump coverage", percent(metrics.coverage.saccades))
          benchmarkRow("Jumps with a response", percent(metrics.saccades?.respondedFraction))
          benchmarkRow("Jump latency (median)", milliseconds(metrics.saccades?.medianLatencyMilliseconds))
          benchmarkRow("First-saccade gain (median)", ratio(metrics.saccades?.medianPrimaryGain))
          benchmarkRow("Corrective saccades", count(metrics.saccades?.correctiveSaccadeCount))
          benchmarkRow("Left/right agreement", ratio(metrics.binocular?.leftRightCorrelation))
          benchmarkRow("Blinks", count(metrics.blinkCount))
        } else {
          Text("No eye-task capture has recorded these yet.")
            .font(DSFont.footnote)
            .foregroundStyle(Palette.textSecondary)
        }
      }
    }
  }

  /// Pursuit and fixation on calibrated, head-free gaze, with smoothness
  /// risk v1 beside v2 (HANDOFF 2.6b). v2 is recorded only.
  private var calibratedGazeCard: some View {
    SoberCard {
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Calibrated gaze (latest capture)")
            .font(DSFont.headline)
          Text(
            "Engineering measures from calibrated gaze on the screen, in degrees. Recorded for research. The result uses smoothness risk v1 only; v2 and its weights are untested guesses."
          )
          .font(DSFont.footnote)
          .foregroundStyle(Palette.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
        }

        if let summary = latestEyeSummary {
          benchmarkRow("Smoothness risk v1 (used in the result)", ratio(summary.smoothnessRisk))
          benchmarkRow(
            "Smoothness risk v2 (recorded only)", ratio(summary.detailed?.calibratedGaze?.smoothnessRiskV2))
          if let gaze = summary.detailed?.calibratedGaze {
            benchmarkRow("Viewing distance used", centimetres(gaze.viewingDistanceMetres))
            noiseRows(gaze.noiseFloor)
            benchmarkRow("Fixation area (BCEA)", squareDegrees(gaze.fixation?.bceaSquareDegrees))
            benchmarkRow("Saccades during fixation", perSecond(gaze.fixation?.intrusiveSaccadesPerSecond))
            if summary.protocolVariant == .full {
              calibratedPursuitRows("Side to side", gaze.horizontalPursuit)
              calibratedPursuitRows("Up and down", gaze.verticalPursuit)
            }
          } else {
            Text("Not measured: this capture had no calibration that met its quality bar.")
              .font(DSFont.footnote)
              .foregroundStyle(Palette.textSecondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        } else {
          Text("No eye-task capture has recorded these yet.")
            .font(DSFont.footnote)
            .foregroundStyle(Palette.textSecondary)
        }
      }
    }
  }

  /// The way into Device QA (HANDOFF 2.6e).
  private var deviceQACard: some View {
    SoberCard {
      NavigationLink {
        DeviceQAView()
      } label: {
        HStack(alignment: .center, spacing: 12) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Device QA")
              .font(DSFont.headline)
              .foregroundStyle(Palette.textPrimary)
            Text(
              "Walk the real-iPhone checks one step at a time, with live readouts. Results are saved on this iPhone and added to the export."
            )
            .font(DSFont.footnote)
            .foregroundStyle(Palette.textSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 8)
          Image(systemName: "chevron.right")
            .font(DSFont.footnoteStrong)
            .foregroundStyle(Palette.textSecondary)
            .accessibilityHidden(true)
        }
        .frame(minHeight: DSHit.minimum)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
  }

  /// Lateral hold (exploratory): the toggle, off by default, and the latest
  /// capture's measures (HANDOFF 2.6d). Recorded only, never scored.
  private var lateralHoldCard: some View {
    SoberCard {
      VStack(alignment: .leading, spacing: 12) {
        Toggle(isOn: $lateralHoldEnabled) {
          VStack(alignment: .leading, spacing: 4) {
            Text(OcularLateralHoldSchedule.label)
              .font(DSFont.headline)
            Text("Adds 6 seconds after the eye task: the dot holds at the far left, then the far right, 3 seconds each.")
              .font(DSFont.footnote)
              .foregroundStyle(Palette.textSecondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .tint(Palette.primary)

        Text(
          "Recorded only. It is not scored and does not change the result. On a phone the dot sits only a few degrees to each side, so this is an engineering measure and is not comparable to any roadside or clinical test."
        )
        .font(DSFont.footnote)
        .foregroundStyle(Palette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)

        if let hold = latestEyeMeasures?.lateralHold {
          benchmarkRow("Measured on", hold.gazeSource == .calibrated ? "Calibrated gaze" : "Eye-in-head angles")
          benchmarkRow("Saccade threshold used", degreesPerSecond(hold.saccadeVelocityThreshold))
          lateralHoldRows("Left", hold.left)
          lateralHoldRows("Right", hold.right)
        } else {
          Text("The latest capture did not record a lateral hold.")
            .font(DSFont.footnote)
            .foregroundStyle(Palette.textSecondary)
        }
      }
    }
  }

  @ViewBuilder
  private func lateralHoldRows(_ name: String, _ side: OcularLateralHoldSide?) -> some View {
    benchmarkRow("\(name) dot from centre", degrees(side?.eccentricityDegrees))
    benchmarkRow("\(name) coverage", percent(side?.coverage))
    benchmarkRow("\(name) saccades", count(side?.saccadeCount))
    benchmarkRow("\(name) velocity reversals", count(side?.velocitySignReversals))
    benchmarkRow("\(name) drift (RMS)", degrees(side?.driftRMSDegrees))
  }

  /// The capture's measured noise floor and what it lets the saccade detector
  /// see (HANDOFF 2.6c). "Degraded" here is about these recorded measures
  /// only; it does not change the capture's verdict or the result.
  @ViewBuilder
  private func noiseRows(_ floor: OcularNoiseFloor?) -> some View {
    benchmarkRow("Gaze noise per frame (RMS)", degrees(floor?.positionRMSDegrees))
    benchmarkRow("Gaze noise speed (RMS)", degreesPerSecond(floor?.velocityRMSDegreesPerSecond))
    benchmarkRow("Saccade threshold used", degreesPerSecond(floor?.saccadeVelocityThreshold))
    benchmarkRow("Smallest saccade it can see", degrees(floor?.smallestResolvableSaccadeDegrees))
    benchmarkRow(
      "Saccade measures",
      floor.map { $0.resolvesSubDegreeSaccades ? "Usable" : "Degraded: too noisy" } ?? "Noise not measured")
  }

  @ViewBuilder
  private func calibratedPursuitRows(_ name: String, _ pursuit: OcularCalibratedPursuitMetrics?) -> some View {
    benchmarkRow("\(name) gain", ratio(pursuit?.gain))
    benchmarkRow("\(name) lag", milliseconds(pursuit?.lagMilliseconds))
    benchmarkRow("\(name) position error (RMS)", degrees(pursuit?.positionErrorRMSDegrees))
    benchmarkRow("\(name) catch-up saccades", perSecond(pursuit?.catchUpSaccadesPerSecond))
    benchmarkRow("\(name) time in smooth pursuit", percent(pursuit?.smoothPursuitFraction))
  }

  @ViewBuilder
  private func pursuitRows(_ name: String, _ coverage: Double?, _ pursuit: OcularPursuitMetrics?) -> some View {
    benchmarkRow("\(name) coverage", percent(coverage))
    benchmarkRow("\(name) gain", ratio(pursuit?.gain))
    benchmarkRow("\(name) gain scale from", scaleSource(pursuit?.gainScaleSource))
    benchmarkRow("\(name) lag", milliseconds(pursuit?.lagMilliseconds))
    benchmarkRow("\(name) catch-up saccades", count(pursuit?.catchUpSaccadeCount))
  }

  private var latestEyeMeasures: OcularDetailedMetrics? { latestEyeSummary?.detailed }

  private var latestEyeSummary: GazeCaptureSummary? {
    model.researchSessions
      .filter { $0.ocularSummary?.detailed != nil }
      .max { $0.startedAt < $1.startedAt }?
      .ocularSummary
  }

  private func squareDegrees(_ value: Double?) -> String {
    value.map { String(format: "%.2f deg²", $0) } ?? "Not measured"
  }

  private func degreesPerSecond(_ value: Double?) -> String {
    value.map { String(format: "%.0f°/s", $0) } ?? "Not measured"
  }

  private func perSecond(_ value: Double?) -> String {
    value.map { String(format: "%.1f per s", $0) } ?? "Not measured"
  }

  private func percent(_ value: Double?) -> String {
    value.map { "\(Int(($0 * 100).rounded()))%" } ?? "Not measured"
  }

  private func degrees(_ value: Double?) -> String {
    value.map { String(format: "%.2f°", $0) } ?? "Not measured"
  }

  private func ratio(_ value: Double?) -> String {
    value.map { String(format: "%.2f", $0) } ?? "Not measured"
  }

  private func scaleSource(_ source: OcularGainScaleSource?) -> String {
    switch source {
    case .calibration: "Calibration"
    case .saccadePhase: "Jump phase"
    case nil: "Not measured"
    }
  }

  private func centimetres(_ metres: Double?) -> String {
    metres.map { "\(Int(($0 * 100).rounded())) cm" } ?? "Not measured"
  }

  private func count(_ value: Int?) -> String {
    value.map(String.init) ?? "Not measured"
  }

  private func benchmarkRow(_ label: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label)
        .font(DSFont.footnote)
        .foregroundStyle(Palette.textSecondary)
      Spacer(minLength: 8)
      Text(value)
        .font(DSFont.footnote)
        .monospacedDigit()
    }
    .accessibilityElement(children: .combine)
  }

  private func milliseconds(_ value: Double?) -> String {
    value.map { "\(Int($0.rounded())) ms" } ?? "Not measured"
  }

  private var contextCard: some View {
    SoberCard {
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Session context")
            .font(DSFont.headline)
          Text("These factors can change performance without alcohol.")
            .font(DSFont.footnote)
            .foregroundStyle(Palette.textSecondary)
        }

        Stepper(value: $model.researchPreferences.sleepHours, in: 0...14, step: 0.5) {
          HStack {
            Text("Sleep last night")
            Spacer()
            Text("\(model.researchPreferences.sleepHours, specifier: "%.1f") h")
              .monospacedDigit()
              .foregroundStyle(Palette.primary)
          }
        }

        Divider().overlay(Palette.secondary.opacity(0.2))
        contextToggle("Caffeine within 6 hours", isOn: $model.researchPreferences.caffeineWithinSixHours)
        contextToggle("Medication may affect performance", isOn: $model.researchPreferences.medicationMayAffectPerformance)
        contextToggle("Illness or injury may affect performance", isOn: $model.researchPreferences.illnessOrInjuryMayAffectPerformance)
        contextToggle("Strenuous exercise within 2 hours", isOn: $model.researchPreferences.strenuousExerciseWithinTwoHours)

        Picker("Vision correction", selection: $model.researchPreferences.visionCorrection) {
          Text("None").tag(ResearchVisionCorrection.none)
          Text("Glasses").tag(ResearchVisionCorrection.glasses)
          Text("Contacts").tag(ResearchVisionCorrection.contactLenses)
          Text("Not set").tag(ResearchVisionCorrection.unknown)
        }
      }
    }
  }

  private var dataCard: some View {
    SoberCard {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          VStack(alignment: .leading, spacing: 3) {
            Text("Local dataset")
              .font(DSFont.headline)
            Text("\(model.researchSessions.count) versioned session\(model.researchSessions.count == 1 ? "" : "s")")
              .font(DSFont.footnote)
              .foregroundStyle(Palette.textSecondary)
          }
          Spacer()
          Image(systemName: "externaldrive.fill")
            .foregroundStyle(Palette.primary)
        }

        Text("Participant key: \(shortParticipantID)")
          .font(DSFont.footnote.monospaced())
          .foregroundStyle(Palette.textSecondary)

        if let exportURL {
          ShareLink(item: exportURL) {
            Label("Share JSON export", systemImage: "square.and.arrow.up")
          }
          .buttonStyle(PrimaryActionButtonStyle())
        } else {
          Button {
            preparingExport = true
            Task {
              exportURL = await model.prepareResearchExport()
              preparingExport = false
            }
          } label: {
            if preparingExport {
              ProgressView().tint(Palette.textPrimary)
            } else {
              Label("Prepare JSON export", systemImage: "doc.badge.arrow.up")
            }
          }
          .buttonStyle(PrimaryActionButtonStyle())
          .disabled(!model.researchConsent || model.researchSessions.isEmpty || preparingExport)
        }

        Button("Delete local research data", role: .destructive) {
          showingDeleteConfirmation = true
        }
        .frame(maxWidth: .infinity)
        .disabled(model.researchSessions.isEmpty)
      }
    }
  }

  private var eligibleBaselineCount: Int {
    model.baselineProfile?.eligibleSessionCount ?? (model.isFounderPreview ? 5 : 0)
  }

  private var shortParticipantID: String {
    String(model.participantID.rawValue.suffix(12))
  }

  private func contextToggle(_ title: String, isOn: Binding<Bool>) -> some View {
    Toggle(title, isOn: isOn)
      .font(DSFont.subheadline)
      .tint(Palette.primary)
  }
}
#endif
