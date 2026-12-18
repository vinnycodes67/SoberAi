import SwiftUI

// 0.5s: where they are, then three ways to get them home.
// User: a Guardian who has just been asked for help.
// Emotional intent: able to act in one tap, and told no more than the person
// chose to share.
struct GuardianHelpActionsView: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.openURL) private var openURL

  var body: some View {
    VStack(alignment: .leading, spacing: DSSpace.xl) {
      getThemHome
      replies
    }
  }

  private var personName: String {
    model.guardianRelationship?.personDisplayName ?? "Your person"
  }

  private var availability: GuardianPickupAvailability {
    GuardianRideLinks.availability(sharing: model.guardianLocationSharing)
  }

  // MARK: - Ride and directions

  private var getThemHome: some View {
    DSSection("Get them home") {
      VStack(alignment: .leading, spacing: DSSpace.sm) {
        locationNote

        if let pickup {
          if let url = GuardianRideLinks.uber(pickup: pickup, personName: personName) {
            linkButton("Request an Uber to them", symbol: "car.side.fill", url: url)
          }
          if let url = GuardianRideLinks.lyft(pickup: pickup) {
            linkButton("Request a Lyft to them", symbol: "car.side.fill", url: url)
          }
          if let url = GuardianRideLinks.drivingDirections(to: pickup) {
            linkButton("Directions to pick them up", symbol: "arrow.triangle.turn.up.right.diamond.fill", url: url)
          }

          Text("These open Uber, Lyft or Maps on your phone with their location as the pickup. You choose the drop-off and pay from your own account.")
            .font(DSFont.footnote)
            .foregroundStyle(DSPalette.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  private var pickup: GuardianPickupPoint? {
    switch availability {
    case let .current(point), let .needsConfirming(point): point
    case .notShared: nil
    }
  }

  private var locationNote: some View {
    HStack(alignment: .top, spacing: DSSpace.sm) {
      Image(systemName: locationSymbol)
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(locationNeedsAttention ? DSPalette.accent : DSPalette.textSecondary)
        .frame(width: 24)
        .accessibilityHidden(true)
      Text(locationText)
        .font(DSFont.subheadline)
        .monospacedDigit()
        .foregroundStyle(DSPalette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DSSpace.md)
    .background(
      RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous)
        .fill(DSPalette.surface)
    )
    .accessibilityElement(children: .combine)
  }

  private var locationNeedsAttention: Bool {
    if case .current = availability { return false }
    return true
  }

  private var locationSymbol: String {
    switch availability {
    case .current: "location.fill"
    case .needsConfirming: "location.slash.fill"
    case .notShared: "location.slash"
    }
  }

  private var locationText: String {
    switch availability {
    case let .current(point):
      "\(personName) is sharing their location with you. Updated \(GuardianRideLinks.ageText(of: point)), accurate to about \(Int(point.accuracyMeters.rounded())) meters."
    case let .needsConfirming(point):
      "\(personName)’s last shared location is from \(GuardianRideLinks.ageText(of: point)), accurate to about \(Int(max(point.accuracyMeters, 0).rounded())) meters. Call them to confirm where they are before you send a car."
    case .notShared:
      "\(personName) isn’t sharing their location with you, so Sober can’t fill in a pickup spot. Call or message them to ask where they are."
    }
  }

  private func linkButton(_ title: String, symbol: String, url: URL) -> some View {
    Button {
      openURL(url)
    } label: {
      Label(title, systemImage: symbol)
    }
    .buttonStyle(DSSecondaryButtonStyle())
    .accessibilityHint("Opens another app")
  }

  // MARK: - Replies

  private var replies: some View {
    DSSection("Tell them what you’re doing") {
      VStack(alignment: .leading, spacing: DSSpace.sm) {
        ForEach(GuardianHelpResponse.choices, id: \.self) { choice in
          let isSent = model.guardianActiveAlert?.guardian.response == choice
          Button {
            Task { await model.acknowledgeGuardianAlert(response: choice) }
          } label: {
            Label(choice.guardianLabel, systemImage: isSent ? "checkmark" : choice.symbol)
              .contentTransition(.symbolEffect(.replace))
          }
          .buttonStyle(DSSecondaryButtonStyle())
          .disabled(model.guardianIsWorking)
          .accessibilityAddTraits(isSent ? .isSelected : [])
          .accessibilityValue(isSent ? "Sent" : "")
        }

        Text("They see only the reply you pick, and you can change it. Choosing one also confirms that you’re helping.")
          .font(DSFont.footnote)
          .foregroundStyle(DSPalette.textMuted)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
