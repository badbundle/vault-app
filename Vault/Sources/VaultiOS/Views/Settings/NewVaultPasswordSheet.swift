import SwiftUI
import VaultFeed

/// Offered when the app creates a new vault. Setting a password uses the same confirmation and device
/// authentication as Settings. Dismissing the sheet leaves both App Lock and the password off.
struct NewVaultPasswordSheet: View {
    @Environment(AppLockService.self) private var appLock
    @Environment(\.dismiss) private var dismiss
    @State private var isSettingPassword = false

    var body: some View {
        NavigationStack {
            if isSettingPassword {
                AppLockPasswordFormView(
                    viewModel: AppLockPasswordFormViewModel(purpose: .set, appLock: appLock),
                    isNewVault: true,
                    close: { dismiss() },
                )
            } else {
                Form {
                    Section {
                        BackupHeroHeader(
                            title: "Protect Your Vault",
                            subtitle: "We recommend an App Lock Password. It encrypts your vault on this device and in device backups.",
                            icon: .appLockPassword,
                        )
                    }
                    Section {
                        if appLock.canEnable {
                            FormActionRow("Set an App Lock Password", systemImage: "lock.fill", kind: .disclosure) {
                                isSettingPassword = true
                            }
                            .accessibilityIdentifier("app-lock.recommendation.set")
                        }
                        FormActionRow("Not Now", systemImage: "clock", color: .secondary) {
                            dismiss()
                        }
                        .accessibilityIdentifier("app-lock.recommendation.skip")
                    } footer: {
                        if appLock.canEnable {
                            Text("You can set a password later in Settings by turning on App Lock.")
                        } else {
                            Text(
                                "Set up a device passcode first. Then turn on App Lock in Vault’s Settings to set a password.",
                            )
                        }
                    }
                }
            }
        }
    }
}
