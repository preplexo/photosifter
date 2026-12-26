import Photos
import SwiftUI

enum AppLinks {
    static let privacyPolicy = URL(string: "https://preplexo.github.io/photosifter/privacy-policy.html")!
}

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryViewModel.self) private var library
    @Environment(AppNavigator.self) private var navigator

    var body: some View {
        @Bindable var settings = settings
        ZStack {
            GlassBackdrop()
            Form {
                Section {
                    Toggle("Sounds", isOn: $settings.soundEnabled)
                        .accessibilityIdentifier(SettingsID.sound)
                    Toggle("Haptics", isOn: $settings.hapticsEnabled)
                        .accessibilityIdentifier(SettingsID.haptics)
                } header: {
                    Text("Feedback")
                } footer: {
                    Text("Sounds follow the Ring/Silent switch.")
                }
                .listRowBackground(GlassPanelFill())

                Section {
                    Toggle("Download from iCloud", isOn: $settings.allowCloudDownload)
                        .accessibilityIdentifier(SettingsID.cloud)
                } header: {
                    Text("Photos")
                } footer: {
                    Text("Photos stored only in iCloud are skipped unless this is on.")
                }
                .listRowBackground(GlassPanelFill())

                if library.authStatus == .limited {
                    Section {
                        LimitedAccessManageButton()
                    } header: {
                        Text("Photo Access")
                    } footer: {
                        Text("FlickPic can only see the photos you selected.")
                    }
                    .listRowBackground(GlassPanelFill())
                }

                Section("About") {
                    Link(destination: AppLinks.privacyPolicy) {
                        HStack {
                            Text("Privacy Policy")
                                .foregroundStyle(.appForeground)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.appTextSecondary)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityIdentifier(SettingsID.privacyPolicy)
                }
                .listRowBackground(GlassPanelFill())
            }
            .tint(.appKeep)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .sideMenuToolbar()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { navigator.path = [] }
                    .accessibilityIdentifier(SettingsID.done)
            }
        }
    }
}

enum SettingsID {
    static let sound = "soundToggle"
    static let haptics = "hapticsToggle"
    static let cloud = "cloudToggle"
    static let done = "settingsDone"
    static let privacyPolicy = "privacyPolicyLink"
}
