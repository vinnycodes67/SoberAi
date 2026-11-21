#if INTERNAL_BUILD
import SwiftUI

/// Device QA: walks the real-iPhone checks in HANDOFF section 1 one step at
/// a time, with live readouts from the camera, and keeps what the tester saw.
/// Internal builds only. Results are saved on this iPhone and added to the
/// research export (HANDOFF 2.6e).
///
/// The readouts stay pinned above the scrolling step, not inside it: nothing
/// that updates continuously sits in a scrolling card (DESIGN.md, Motion).
struct DeviceQAView: View {
  @EnvironmentObject private var model: AppModel
  @StateObject private var service = FaceTrackingService()
  @State private var report: DeviceQAReport
  @State private var index: Int
  @State private var liveNoise: OcularNoiseFloor?
  @State private var saveError: String?
  @State private var confirmingReset = false

  private let directory: URL
  private let steps = DeviceQAChecklist.steps

  init(directory: URL = ResearchSessionStore.defaultDirectoryURL) {
    self.directory = directory
    let saved = DeviceQAStore.load(from: directory) ?? DeviceQAReport.forThisDevice()
    _report = State(initialValue: saved)
    _index = State(initialValue: saved.firstUnrecordedIndex ?? 0)
  }

  private var step: DeviceQAStep { steps[min(max(index, 0), steps.count - 1)] }
  private var result: DeviceQAStepResult { report.result(for: step.id) }

  var body: some View {
    VStack(spacing: 0) {
      readoutPanel
      DSSeparator()

      ScrollView {
        VStack(alignment: .leading, spacing: DSSpace.lg) {
          progress
          stepCard
          notes
          footer
        }
        .padding(.horizontal, DSSpace.margin)
        .padding(.vertical, DSSpace.lg)
      }
      .scrollDismissesKeyboard(.interactively)

      DSSeparator()
      actionBar
    }
    .background(DSPalette.background.ignoresSafeArea())
    .navigationTitle("Device QA")
    .navigationBarTitleDisplayMode(.inline)
    .task {
      // Camera setup mode: tracking runs, nothing is scored or stored.
      service.startCalibration()
      while !Task.isCancelled {
        liveNoise = service.liveSteadyNoise()
        try? await Task.sleep(for: .milliseconds(500))
      }
    }
    .onDisappear {
      service.pause()
      persist()
    }
    .confirmationDialog(
      "Start the checklist again?", isPresented: $confirmingReset, titleVisibility: .visible
    ) {
      Button("Clear outcomes and notes", role: .destructive) { reset() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This removes the recorded outcomes and notes from this iPhone.")
    }
  }

  // MARK: - Live readouts (pinned)

  private var readoutPanel: some View {
    VStack(alignment: .leading, spacing: DSSpace.sm) {
      HStack(alignment: .top, spacing: DSSpace.md) {
        if service.isSupported {
          FaceCameraPreview(service: service)
            .frame(width: 66, height: 88)
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous))
            .accessibilityLabel("Camera preview")
        }
        Grid(alignment: .leading, horizontalSpacing: DSSpace.md, verticalSpacing: DSSpace.xxs + 2) {
          GridRow {
            readout("Faces in view", facesText)
            readout("Distance", distanceText)
          }
          GridRow {
            readout("Head position", headPositionText)
            readout("Frame rate", frameRateText)
          }
          GridRow {
            readout("Gaze noise, live", degrees(liveNoise?.positionRMSDegrees, suffix: " a frame"))
            readout("Threshold it sets", degreesPerSecond(liveNoise?.saccadeVelocityThreshold))
          }
          GridRow {
            readout("Noise, last eye task", degrees(latestDetailed?.noiseFloor?.positionRMSDegrees, suffix: " a frame"))
            readout("Calibration residual", degrees(latestDetailed?.calibration?.residualRMSDegrees))
          }
        }
      }
      Text(
        service.isSupported
          ? "Live gaze noise is steady only while you look at one point and hold still."
          : "This device has no TrueDepth camera, so nothing here can be measured."
      )
      .font(DSFont.caption2)
      .foregroundStyle(DSPalette.textMuted)
      .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.horizontal, DSSpace.margin)
    .padding(.vertical, DSSpace.sm)
    .frame(maxWidth: .infinity, alignment: .leading)
    // The pinned panel must leave room for the step at the largest sizes.
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
  }

  /// `value` nil means not measured, shown in the unmeasured grey.
  private func readout(_ label: String, _ value: String?) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(label)
        .font(DSFont.caption2)
        .foregroundStyle(DSPalette.textMuted)
      Text(value ?? "Not measured")
        .font(DSFont.footnoteStrong)
        .monospacedDigit()
        .foregroundStyle(value == nil ? DSPalette.unmeasured : DSPalette.textPrimary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  /// Tracking on this screen, as opposed to the last frame it happened to see.
  private var isTracking: Bool { service.isSupported && service.measurement?.facePresent == true }

  private var facesText: String? {
    guard service.isSupported, service.measurement != nil else { return nil }
    return isTracking ? "\(service.trackedFaceCount)" : "0"
  }

  private var distanceText: String? {
    guard isTracking, let metres = service.measurement?.distanceMetres else { return nil }
    return "\(Int((metres * 100).rounded())) cm"
  }

  private var headPositionText: String? {
    service.isSupported && service.measurement != nil ? service.headPosition.deviceQALabel : nil
  }

  private var frameRateText: String? {
    guard isTracking, let rate = service.measurement?.frameRate, rate > 0 else { return nil }
    return "\(Int(rate.rounded())) fps"
  }

  private var latestDetailed: OcularDetailedMetrics? {
    model.researchSessions
      .filter { $0.ocularSummary?.detailed != nil }
      .max { $0.startedAt < $1.startedAt }?
      .ocularSummary?.detailed
  }

  private func degrees(_ value: Double?, suffix: String = "") -> String? {
    value.map { String(format: "%.2f°", $0) + suffix }
  }

  private func degreesPerSecond(_ value: Double?) -> String? {
    value.map { String(format: "%.0f°/s", $0) }
  }

  /// What is written down beside an outcome.
  private var currentReadouts: DeviceQAReadouts {
    DeviceQAReadouts(
      facesInView: isTracking ? service.trackedFaceCount : nil,
      distanceMetres: isTracking ? service.measurement?.distanceMetres : nil,
      headPosition: headPositionText,
      frameRate: isTracking ? service.measurement?.frameRate : nil,
      liveGazeNoiseDegrees: liveNoise?.positionRMSDegrees,
      liveSaccadeThreshold: liveNoise?.saccadeVelocityThreshold,
      latestCaptureNoiseDegrees: latestDetailed?.noiseFloor?.positionRMSDegrees,
      latestCalibrationResidualDegrees: latestDetailed?.calibration?.residualRMSDegrees)
  }

  // MARK: - The step (scrolls)

  private var progress: some View {
    VStack(alignment: .leading, spacing: DSSpace.xs) {
      DSStepMeter(filled: report.recordedCount, total: steps.count)
      Text(progressText)
        .font(DSFont.footnote)
        .monospacedDigit()
        .foregroundStyle(DSPalette.textSecondary)
    }
  }

  private var progressText: String {
    let failed = report.failedCount
    let recorded = "\(report.recordedCount) of \(steps.count) recorded"
    return failed == 0 ? recorded : "\(recorded), \(failed) failed"
  }

  private var stepCard: some View {
    DSSection("Step \(index + 1) of \(steps.count) · HANDOFF \(step.id)") {
      // On the page, not the card: a settled chip is the card's own grey.
      outcomeChip
      DSCard {
        VStack(alignment: .leading, spacing: DSSpace.md) {
          Text(step.title)
            .font(DSFont.title)
            .foregroundStyle(DSPalette.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
          block("Do this", step.instruction)
          block("Expect", step.expected)
          block("If it is wrong", step.ifWrong)
        }
      }
    }
  }

  @ViewBuilder
  private var outcomeChip: some View {
    switch result.outcome {
    case .pass: DSStatusChip(text: "Recorded: pass")
    // The one place this screen spends the accent: a check that failed.
    case .fail: DSStatusChip(text: "Recorded: fail", tone: .attention)
    case nil: DSStatusChip(text: "Not recorded")
    }
  }

  private func block(_ label: String, _ text: String) -> some View {
    VStack(alignment: .leading, spacing: DSSpace.xxs) {
      DSEyebrow(label)
      Text(text)
        .font(DSFont.body)
        .foregroundStyle(DSPalette.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var notes: some View {
    DSSection("Notes") {
      TextField(
        "What you saw", text: Binding(
          get: { result.notes },
          set: { report.setNotes($0, for: step.id) }),
        axis: .vertical
      )
      .lineLimit(3...8)
      .font(DSFont.body)
      .foregroundStyle(DSPalette.textPrimary)
      .padding(DSSpace.md)
      .frame(minHeight: DSHit.minimum)
      .background(
        RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DSPalette.surface))
    }
  }

  private var footer: some View {
    VStack(alignment: .leading, spacing: DSSpace.sm) {
      Text(
        "Outcomes, notes and the readouts above at the moment you record are saved on this iPhone and added to the research export. No camera image is kept."
      )
      .font(DSFont.footnote)
      .foregroundStyle(DSPalette.textSecondary)
      .fixedSize(horizontal: false, vertical: true)

      if let saveError {
        Text(saveError)
          .font(DSFont.footnote)
          .foregroundStyle(DSPalette.accent)
          .fixedSize(horizontal: false, vertical: true)
      }

      Button("Start again") { confirmingReset = true }
        .buttonStyle(DSTertiaryButtonStyle(tint: DSPalette.textSecondary))
    }
  }

  // MARK: - Actions (pinned)

  private var actionBar: some View {
    VStack(spacing: DSSpace.xs) {
      // Two outcomes of equal weight, so neither is the primary action.
      HStack(spacing: DSSpace.sm) {
        Button("Pass") { record(.pass) }
          .buttonStyle(DSSecondaryButtonStyle())
        Button("Fail") { record(.fail) }
          .buttonStyle(DSSecondaryButtonStyle())
      }
      HStack {
        Button("Previous") { move(by: -1) }
          .buttonStyle(DSTertiaryButtonStyle(tint: DSPalette.textSecondary))
          .disabled(index == 0)
          .opacity(index == 0 ? 0.4 : 1)
        Spacer()
        Button("Next") { move(by: 1) }
          .buttonStyle(DSTertiaryButtonStyle(tint: DSPalette.textSecondary))
          .disabled(index >= steps.count - 1)
          .opacity(index >= steps.count - 1 ? 0.4 : 1)
      }
    }
    .padding(.horizontal, DSSpace.margin)
    .padding(.top, DSSpace.sm)
    .padding(.bottom, DSSpace.xs)
  }

  private func record(_ outcome: DeviceQAOutcome) {
    report.record(outcome, for: step.id, readouts: currentReadouts)
    persist()
    // On to the next step, if there is one.
    if index < steps.count - 1 { index += 1 }
  }

  private func move(by offset: Int) {
    persist()
    index = min(max(index + offset, 0), steps.count - 1)
  }

  private func persist() {
    do {
      try DeviceQAStore.save(report, to: directory)
      saveError = nil
    } catch {
      saveError = "These results could not be saved: \(error.localizedDescription)"
    }
  }

  private func reset() {
    DeviceQAStore.delete(from: directory)
    report = DeviceQAReport.forThisDevice()
    index = 0
    saveError = nil
  }
}
#endif
