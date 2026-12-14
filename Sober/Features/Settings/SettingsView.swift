import SwiftUI
import UIKit

/// Settings and the Privacy Center.
///
/// One screen rather than a tree, because almost everything here is something a
/// person checks once and needs to find again under stress. The order is what
/// they are most likely to want: the way home first, then what the app knows
/// about them, then how to get rid of it.
struct SettingsView: View {
  @EnvironmentObject private var model: AppModel

  @State private var showingPlan = false
  @State private var showingAbout = false
  @State private var showingPrivacy = false
  @State private var showingPrivacyPolicy = false
  @State private var showingHowResultsWork = false
  @State private var showingReset = false
  #if INTERNAL_BUILD
  @State private var showingCurfew = false
  #endif

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DSSpace.xl) {
        header
        safety
        #if INTERNAL_BUILD
        curfew
        #endif
        privacy
        about
        danger
      }
      .padding(.horizontal, DSSpace.margin)
      .padding(.bottom, DSSpace.xxl)
    }
    .background(DSPalette.background.ignoresSafeArea())
    .sheet(isPresented: $showingPlan) {
      SafetyPlanView(plan: $model.safetyPlan)
        .preferredColorScheme(.dark)
    }
    .sheet(isPresented: $showingAbout) {
      AboutSoberView()
        .environmentObject(model)
        .preferredColorScheme(.dark)
    }
    .sheet(isPresented: $showingPrivacy) {
      PrivacyCenterView()
        .environmentObject(model)
        .preferredColorScheme(.dark)
    }
    .sheet(isPresented: $showingPrivacyPolicy) {
      PrivacyPolicyView()
        .preferredColorScheme(.dark)
    }
    .sheet(isPresented: $showingHowResultsWork) {
      HowResultsWorkView()
        .preferredColorScheme(.dark)
    }
    #if INTERNAL_BUILD
    .sheet(isPresented: $showingCurfew) {
      CurfewSetupView()
        .environmentObject(model)
        .preferredColorScheme(.dark)
    }
    #endif
    .alert("Delete everything on this iPhone?", isPresented: $showingReset) {
      Button("Cancel", role: .cancel) {}
      Button("Delete", role: .destructive) { model.resetPrototype() }
    } message: {
      Text(
        "This removes your Safety Plan, recorded sessions, and measured baseline from this installation. "
          + "You would start a new baseline from zero. Older device backups are managed separately "
          + "in Apple settings."
      )
    }
    .onChange(of: model.privacyShieldIsVisible) { _, isShielded in
      // Sheets are separate presentation layers. Close every Settings sheet
      // before iOS captures the app-switcher snapshot.
      guard isShielded else { return }
      showingPlan = false
      showingAbout = false
      showingPrivacy = false
      showingPrivacyPolicy = false
      showingReset = false
      #if INTERNAL_BUILD
      showingCurfew = false
      #endif
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: DSSpace.sm) {
      DSEyebrow("Settings")
      Text("Sober")
        .font(DSFont.hero)
        .dsHeroTracking()
        .foregroundStyle(DSPalette.textPrimary)
        .accessibilityAddTraits(.isHeader)
    }
    .padding(.top, DSSpace.lg)
  }

  private var safety: some View {
    DSSection("Getting home") {
      DSRows {
        DSRow(
          "Safety Plan",
          detail: safetyPlanDetail,
          action: { showingPlan = true }
        )
      }
    }
  }

  private var safetyPlanDetail: String {
    if model.safetyPlan.hasRideDestination {
      return model.safetyPlan.rideCarriesDestination
        ? "\(model.safetyPlan.preferredRide) to \(model.safetyPlan.destinationDisplayName)"
        : "\(model.safetyPlan.preferredRide) · add the destination in the app"
    }
    return "Add a destination, a ride app, and someone to contact"
  }

  #if INTERNAL_BUILD
  private var curfew: some View {
    DSSection("Curfew") {
      DSRows {
        DSRow(
          "Curfew",
          detail: "Schedule, paused apps, check-in",
          action: { showingCurfew = true }
        )
      }
    }
  }
  #endif

  private var privacy: some View {
    DSSection("Privacy") {
      DSRows {
        DSRow(
          "Privacy Lock",
          detail: model.privacyLockEnabled
            ? "On · protects History, Your Steady, and Settings"
            : "Off · optional device-owner protection",
          action: { showingPrivacy = true }
        )
        DSSeparator()
        DSRow(
          "What Sober stores",
          detail: "Every kind of data, where it lives, and when it goes",
          action: { showingPrivacy = true }
        )
        DSSeparator()
        DSRow(
          "Privacy policy",
          detail: "How Sober handles face data, camera processing, and local data",
          action: { showingPrivacyPolicy = true }
        )
        .accessibilityIdentifier("privacy-policy-row")
      }
    }
  }

  private var about: some View {
    DSSection("About") {
      DSRows {
        DSRow(
          "How results work",
          detail: "The three answers a check can give, with examples",
          action: { showingHowResultsWork = true }
        )
        DSSeparator()
        DSRow(
          "What this app can and cannot tell you",
          detail: "The limits of a check",
          action: { showingAbout = true }
        )
        DSSeparator()
        DSValueRow(label: "Version", value: versionString)
      }
    }
  }

  private var danger: some View {
    DSSection("Data") {
      DSCard {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
          Text("Delete all local data")
            .font(DSFont.headline)
            .foregroundStyle(DSPalette.textPrimary)
          Text(
            "This removes Sober's data from this installation. Sober has no account or server copy, "
              + "but an older iCloud or computer backup may retain app data until that backup is "
              + "replaced or deleted in Apple settings."
          )
          .font(DSFont.footnote)
          .foregroundStyle(DSPalette.textSecondary)
          .dsReadingLine()
          Button("Delete all local data") { showingReset = true }
            .buttonStyle(DSTertiaryButtonStyle())
            .padding(.top, DSSpace.xxs)
        }
      }
    }
  }

  private var versionString: String {
    let bundle = Bundle.main
    let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    return "\(short) (\(build))"
  }
}

/// The plain-language data inventory.
///
/// Written to match the data classification table in the release plan, because
/// a privacy screen that disagrees with the App Privacy answers is worse than
/// no privacy screen. Anything added to one has to be added to the other.
struct PrivacyCenterView: View {
  @EnvironmentObject private var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @State private var isChangingPrivacyLock = false

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DSSpace.xl) {
          VStack(alignment: .leading, spacing: DSSpace.sm) {
            Text("No Sober account or data server.")
              .font(DSFont.title)
              .dsTitleTracking()
              .foregroundStyle(DSPalette.textPrimary)
              .fixedSize(horizontal: false, vertical: true)
            Text(
              "Sober has no account or server of its own. The list below explains what the app "
                + "stores on this iPhone, the one thing it can ask Apple Maps, and what removes it."
            )
            .font(DSFont.callout)
            .foregroundStyle(DSPalette.textSecondary)
            .dsReadingLine()
          }

          privacyLock

          DSSection("Never stored") {
            DSCard {
              VStack(alignment: .leading, spacing: DSSpace.xs) {
                item(
                  "Camera frames",
                  "Used for face and eye landmarks while a task runs, then gone. Never written "
                    + "to disk, never uploaded."
                )
                item(
                  "Per-frame face data",
                  "Eye direction, blink, and head position are held in memory during the eye task "
                    + "and discarded when it ends. Only summary numbers are kept."
                )
                item("Video or audio", "Sober records neither.")
              }
            }
          }

          DSSection("Kept on this iPhone") {
            DSCard {
              VStack(alignment: .leading, spacing: DSSpace.xs) {
                item("Your steady", "The range your checks compare against. Removed by deleting all local data.")
                item(
                  "History",
                  "When you checked, how well the capture went, and which of the three results came "
                    + "out. Entries older than \(CheckHistoryStore.retentionDays) days are removed "
                    + "automatically, and only the most recent \(CheckHistoryStore.maximumEntries) are kept."
                )
                item("Session summaries", "Numbers only — no imagery. Removed by deleting all local data.")
                item("Safety Plan", "Your destination and, if you found it on Apple Maps, where Apple Maps placed it. Also your ride app, trusted contacts, and your own number if you add it. Removed by deleting all local data.")
                item("Your optional name and age", "Used only to address you and to check you are old enough.")
                item(
                  "Device backups",
                  "Depending on your Apple settings, iOS may include Sober's app data in an iCloud "
                    + "or computer backup. Sober does not receive or control those backups."
                )
              }
            }
          }

          DSSection("Apple Maps") {
            DSCard {
              VStack(alignment: .leading, spacing: DSSpace.xs) {
                item(
                  "Your destination, only when you ask",
                  "When you tap Find on Apple Maps in your Safety Plan, Sober sends that address to "
                    + "Apple Maps to find it. Nothing goes with it: not your name, contacts, results, "
                    + "or measurements."
                )
                item(
                  "The map of that place",
                  "Home and your Safety Plan then show that area with Apple Maps, which loads the "
                    + "map from Apple. Apple handles these requests under its own privacy policy. "
                    + "Sober never shows or reads where your iPhone is."
                )
                item(
                  "Turning it off",
                  "If you never tap Find on Apple Maps, Sober never contacts Apple Maps. Change or "
                    + "clear the address, or delete all local data, and the map goes away."
                )
              }
            }
          }

          DSSection("Permissions") {
            DSRows {
              DSValueRow(label: "Camera", value: cameraPermissionLabel)
              DSSeparator()
              DSValueRow(label: "Location", value: "Not used", tint: DSPalette.textMuted)
              DSSeparator()
              DSValueRow(label: "Notifications", value: "Not used", tint: DSPalette.textMuted)
              DSSeparator()
              // The system picker hands back only the person chosen; Sober
              // never reads the address book, so there is no permission.
              DSValueRow(label: "Contacts", value: "Only people you choose", tint: DSPalette.textMuted)
            }

            if cameraPermissionNeedsSettings {
              Button("Open iPhone Settings", action: openSystemSettings)
                .buttonStyle(DSTertiaryButtonStyle())
                .padding(.top, DSSpace.xs)
            }
          }

          DSSection("Results are yours alone") {
            DSCard {
              Text(
                "A result is not proof of anything and cannot be shared from the app as though it "
                  + "were. If someone asks you to run a check and show them, you are under no "
                  + "obligation, and the result would not tell them what they think it does."
              )
              .font(DSFont.body)
              .foregroundStyle(DSPalette.textSecondary)
              .dsReadingLine()
            }
          }
        }
        .padding(DSSpace.margin)
      }
      .background(DSPalette.background.ignoresSafeArea())
      .navigationTitle("Privacy")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }

  private var privacyLock: some View {
    DSSection("Privacy Lock") {
      DSCard(highlighted: model.privacyLockEnabled) {
        VStack(alignment: .leading, spacing: DSSpace.sm) {
          Toggle(isOn: privacyLockBinding) {
            VStack(alignment: .leading, spacing: DSSpace.xxs) {
              Text("Lock private screens")
                .font(DSFont.headline)
                .foregroundStyle(DSPalette.textPrimary)
              Text(model.privacyLockEnabled ? "On" : "Off")
                .font(DSFont.footnoteStrong)
                .foregroundStyle(DSPalette.textSecondary)
            }
          }
          .tint(DSPalette.accent)
          .disabled(
            isChangingPrivacyLock
              || (!model.privacyLockEnabled && !model.privacyLockIsAvailable)
          )

          Text(
            "After Sober has been away for 30 seconds, iOS protects History, Your Steady, and Settings with Face ID, Touch ID, or your device passcode. Home, Ride, Call, and Message stay available."
          )
          .font(DSFont.footnote)
          .foregroundStyle(DSPalette.textSecondary)
          .dsReadingLine()

          if isChangingPrivacyLock {
            HStack(spacing: DSSpace.xs) {
              ProgressView().tint(DSPalette.textSecondary)
              Text("Waiting for iOS verification")
                .font(DSFont.footnote)
                .foregroundStyle(DSPalette.textMuted)
            }
            .accessibilityElement(children: .combine)
          } else if !model.privacyLockIsAvailable && !model.privacyLockEnabled {
            Text("Set up a device passcode, Face ID, or Touch ID in iPhone Settings to turn this on.")
              .font(DSFont.footnote)
              .foregroundStyle(DSPalette.textMuted)
              .dsReadingLine()
          }

          if let error = model.privacyLockError {
            Text(error)
              .font(DSFont.footnote)
              .foregroundStyle(DSPalette.textSecondary)
              .dsReadingLine()
          }
        }
      }
    }
  }

  private var privacyLockBinding: Binding<Bool> {
    Binding(
      get: { model.privacyLockEnabled },
      set: { isEnabled in
        guard !isChangingPrivacyLock else { return }
        isChangingPrivacyLock = true
        Task {
          _ = await model.setPrivacyLockEnabled(isEnabled)
          isChangingPrivacyLock = false
        }
      }
    )
  }

  private var cameraPermissionLabel: String {
    switch model.cameraPermissionState {
    case .notDetermined: "Asked when you start a check"
    case .restricted: "Restricted by iPhone settings"
    case .denied: "Off"
    case .authorized: "On · used only during a check"
    }
  }

  private var cameraPermissionNeedsSettings: Bool {
    switch model.cameraPermissionState {
    case .restricted, .denied: true
    case .notDetermined, .authorized: false
    }
  }

  private func openSystemSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    openURL(url)
  }

  private func item(_ title: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: DSSpace.xxs) {
      Text(title)
        .font(DSFont.subheadlineStrong)
        .foregroundStyle(DSPalette.textPrimary)
      Text(detail)
        .font(DSFont.footnote)
        .foregroundStyle(DSPalette.textSecondary)
        .dsReadingLine()
    }
    .padding(.vertical, DSSpace.xxs)
  }
}

/// The policy for the public, local-only App Store build. It intentionally
/// excludes Guardian and research tooling, which are reachable only in
/// SoberInternal.
struct PrivacyPolicyView: View {
  @Environment(\.dismiss) private var dismiss
  private let hostedPolicyURL = URL(
    string: "https://vinnycodes67.github.io/SoberSupport/privacy.html"
  )

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DSSpace.xl) {
          VStack(alignment: .leading, spacing: DSSpace.sm) {
            DSEyebrow("Effective November 24, 2026")
            Text("Privacy policy")
              .font(DSFont.hero)
              .dsHeroTracking()
              .foregroundStyle(DSPalette.textPrimary)
              .accessibilityAddTraits(.isHeader)
            Text(
              "This policy covers the Sober iPhone app. Sober has no account, advertising, "
                + "analytics, or server of its own. It uses Apple Maps only to find and show the "
                + "destination in your Safety Plan, and only after you ask."
            )
            .font(DSFont.callout)
            .foregroundStyle(DSPalette.textSecondary)
            .dsReadingLine()
          }

          policySection(
            "Face data (TrueDepth camera)",
            "Sober uses Apple’s ARKit face tracking with the TrueDepth camera only while you run a "
              + "check or a baseline session and the camera preview is on screen. During the eye "
              + "task it reads the position and direction of each eye, how closed each eye is "
              + "(blink), your head position and steadiness relative to the camera, whether more "
              + "than one face is in view, and simple image brightness for a lighting check. It does "
              + "not create a face print or other identifier and does not save camera images, video, "
              + "depth maps, or audio."
          )
          policySection(
            "How face data is used",
            "Face data is used only to check that the capture is usable and guide you if it is "
              + "not, and to calculate eye-movement measures such as fixation steadiness, how "
              + "closely your eyes follow the moving dot, saccade accuracy, left–right differences, "
              + "and blink rate. These produce that check’s result and, for baseline sessions, your "
              + "personal baseline. Face data is never used for advertising, tracking, "
              + "identification, authentication, or model training, and is never sold."
          )
          policySection(
            "Face data storage, sharing, and deletion",
            "Per-frame face data stays in memory and is discarded when the eye task ends. Sober "
              + "saves only derived numbers on this iPhone: the eye-movement and capture-quality "
              + "measures from baseline sessions, kept until you delete all local data, and each "
              + "check’s date, result, and quality score in History. Face data and these numbers are "
              + "never sent off this iPhone or shared with Sober’s developers or any third party. "
              + "Delete all local data in Settings, or deleting the app, removes them. You can turn "
              + "off camera access in iPhone Settings; Sober then uses its no-camera path and "
              + "collects no face data."
          )
          policySection(
            "Data kept on this iPhone",
            "Sober keeps your optional name, age, Safety Plan (including where Apple Maps placed "
              + "your destination, if you looked it up), baseline session summaries, preferences, "
              + "and check History in the app’s private container. History is limited "
              + "to the newest 100 entries and entries are removed after 90 days. Baseline sessions "
              + "remain until you delete all local data. Depending on your Apple settings, iOS may "
              + "include this app data in an iCloud or computer backup. Sober does not receive or "
              + "control those backups."
          )
          policySection(
            "Apple Maps",
            "If you tap Find on Apple Maps in your Safety Plan, Sober sends the destination "
              + "address you typed to Apple Maps to find it, and saves the matched place on this "
              + "iPhone. Home and the Safety Plan then show a map of that area, which Apple Maps "
              + "loads from Apple. Apple receives the address and the map area it draws, and "
              + "handles them under Apple’s privacy policy. Sober sends nothing else with them: not "
              + "your name, contacts, check results, measurements, or face data. Sober does not "
              + "read your iPhone’s location. If you never tap Find on Apple Maps, Sober does not "
              + "contact Apple Maps. Changing or clearing the address, or deleting all local data, "
              + "removes the saved place."
          )
          policySection(
            "Data collection and sharing",
            "Sober does not upload personal data or measurements to a server or a remote "
              + "result feed. Apart from the Apple Maps requests described above, Sober itself "
              + "sends nothing off this iPhone. It does not track you, sell data, show ads, or share results with a "
              + "parent, employer, insurer, school, law-enforcement agency, or other third party. "
              + "Ride, call, and message actions happen only after you tap them and open the relevant "
              + "system or third-party app, which operates under its own privacy policy. Sober does "
              + "not attach your check result."
          )
          policySection(
            "Your choices",
            "Camera processing and local retention require your agreement during onboarding. You "
              + "can review permissions in Privacy, remove camera access in iPhone Settings, or use "
              + "Delete all local data in Sober Settings. Deletion removes onboarding, the Safety "
              + "Plan, History, session summaries, and your measured baseline from the current "
              + "installation. It does not delete older device backups managed through Apple settings."
          )
          policySection(
            "Age and changes",
            "Sober is not available to children under 13. If this policy changes, the effective date and the in-app policy will be updated before new data practices take effect."
          )
          policySection(
            "Contact",
            "For privacy or support questions, email pulavarthyvinay@gmail.com. Do not send camera images, health information, or sensitive measurements."
          )

          if let hostedPolicyURL {
            Link(destination: hostedPolicyURL) {
              DSCard {
                HStack(spacing: DSSpace.sm) {
                  VStack(alignment: .leading, spacing: DSSpace.xxs) {
                    Text("Privacy policy on the web")
                      .font(DSFont.subheadlineStrong)
                      .foregroundStyle(DSPalette.textPrimary)
                    Text("View the public copy used by the App Store listing")
                      .font(DSFont.footnote)
                      .foregroundStyle(DSPalette.textSecondary)
                      .dsReadingLine()
                  }
                  Spacer(minLength: DSSpace.sm)
                  Image(systemName: "arrow.up.right")
                    .font(DSFont.subheadlineStrong)
                    .foregroundStyle(DSPalette.accent)
                    .accessibilityHidden(true)
                }
              }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("privacy-policy-web-link")
            .accessibilityHint("Opens the Sober privacy policy in your browser")
          }
        }
        .padding(DSSpace.margin)
      }
      .background(DSPalette.background.ignoresSafeArea())
      .navigationTitle("Privacy policy")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }

  private func policySection(_ title: String, _ detail: String) -> some View {
    DSSection(title) {
      DSCard {
        Text(detail)
          .font(DSFont.body)
          .foregroundStyle(DSPalette.textSecondary)
          .dsReadingLine()
      }
    }
  }
}
