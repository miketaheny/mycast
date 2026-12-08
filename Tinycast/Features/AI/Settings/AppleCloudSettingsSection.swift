import SwiftUI

struct AppleCloudSettingsSection: View {
    @Environment(AISettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Section {
            Toggle(isOn: $settings.privateCloudEnabled) {
                SettingsRowTitle(.aiPrivateCloud, "Allow Private Cloud Compute")
            }
            Text("Automatic can send longer text and recording notes to Apple's Private Cloud Compute.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(settings.privateCloudStatus().message)
                .font(.caption)
                .foregroundStyle(.secondary)
            if settings.privateCloudEnabled {
                Button {
                    settings.verifyPrivateCloud { try await PrivateCloudComputeProvider.verifyAccess() }
                } label: {
                    if settings.isVerifyingPrivateCloud {
                        Text("Verifying…")
                    } else {
                        SettingsRowTitle(.aiPrivateCloud, "Verify PCC Access")
                    }
                }
                .disabled(settings.isVerifyingPrivateCloud || !settings.privateCloudStatus().isAvailable)
                if let message = settings.privateCloudVerificationMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            SettingsSectionHeader(.aiPrivateCloud)
        } footer: {
            Text(
                "Verification sends a fixed test sentence, never your notes. Verify again after restarting My Launcher."
            )
        }
    }
}
