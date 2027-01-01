import Foundation
import SwiftUI
import VaultFeed

/// Hub for everything backup: status, auto-backup, export, restore, and the
/// backup password.
///
/// The hub itself is reachable without device authentication — it exposes
/// navigation, backup recency, whether a backup password is set, and whether a
/// vault was set aside because it couldn't be opened, only. Every sub-surface
/// authenticates before it loads the backup key or offers to restore over the
/// vault, and deleting a set-aside vault authenticates first.
@MainActor
struct BackupHomeView: View {
    @Environment(VaultDataModel.self) var dataModel
    @Environment(DeviceAuthenticationService.self) var authenticationService
    @Environment(VaultInjector.self) var injector
    @State private var isShowingPasswordSheet = false
    @State private var isShowingSplitBackup = false
    /// The latest value from the service's configuration publisher, which doesn't replay.
    @State private var publishedAutoBackupEnabled: Bool?

    private var isAutoBackupEnabled: Bool {
        publishedAutoBackupEnabled ?? injector.autoBackupService.configuration.isEnabled
    }

    var body: some View {
        Form {
            headerSection
            SetAsideVaultsSection(viewModel: .init(
                archives: injector.vaultStoreArchives,
                authenticationService: authenticationService,
            ))
            autoBackupSection
            exportSection
            restoreSection
            checkSection
            passwordSection
            if dataModel.backupPasswordStatus.isSet {
                splitBackupSection
            }
        }
        .navigationTitle(Text("Backups"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // A backup PDF's file should only exist while the share sheet has it. Delete any left behind, if the
            // app was closed with the sheet open, say.
            BackupPDFTemporaryFiles(
                fileManager: injector.fileManager,
                directory: injector.fileManager.temporaryDirectory,
            ).deleteAll()
            splitBackupFiles.deleteAll()
            await dataModel.loadBackupPasswordStatus()
        }
        .sheet(isPresented: $isShowingPasswordSheet) {
            BackupKeyChangeView(viewModel: .init(
                dataModel: dataModel,
                authenticationService: authenticationService,
                deriverFactory: injector.vaultKeyDeriverFactory,
            ))
        }
    }

    private var splitBackupFiles: SplitBackupTemporaryFiles {
        SplitBackupTemporaryFiles(
            fileManager: injector.fileManager,
            directory: injector.fileManager.temporaryDirectory,
        )
    }

    // MARK: - Header Section

    private var headerSection: some View {
        Section {
            LastBackupHeader(lastBackup: dataModel.lastBackupEvent)
        }
    }

    // MARK: - Auto-Backup Section

    private var autoBackupSection: some View {
        Section {
            NavigationLink {
                AutoBackupView(viewModel: .init(service: injector.autoBackupService))
            } label: {
                FormRow(image: Image(systemName: "arrow.clockwise.icloud"), color: .accentColor) {
                    LabeledContent {
                        Text(isAutoBackupEnabled ? "On" : "Off")
                    } label: {
                        Text("Auto-Backup")
                    }
                }
            }
            .onReceive(injector.autoBackupService.configurationPublisher) { configuration in
                publishedAutoBackupEnabled = configuration.isEnabled
            }
        } footer: {
            Text("Automatically back up your vault to cloud storage when changes are made.")
        }
    }

    // MARK: - Export Section

    private var exportSection: some View {
        Section {
            NavigationLink {
                BackupExportView()
            } label: {
                FormRow(image: Image(systemName: "square.and.arrow.up.fill"), color: .accentColor) {
                    Text("Export")
                }
            }
        } footer: {
            Text("Create a PDF backup or transfer to another device.")
        }
    }

    // MARK: - Restore Section

    private var restoreSection: some View {
        Section {
            NavigationLink {
                BackupRestoreView(viewModel: .init(authenticationService: authenticationService))
            } label: {
                FormRow(image: Image(systemName: "square.and.arrow.down.fill"), color: .accentColor) {
                    Text("Restore")
                }
            }
        } footer: {
            Text("Import items from a backup PDF or another device, with the password the backup was made with.")
        }
    }

    // MARK: - Check Section

    /// Checking a backup reads neither the vault nor the backup key, and changes nothing, so it needs no
    /// authentication.
    private var checkSection: some View {
        Section {
            NavigationLink {
                BackupCheckView(viewModel: .init())
            } label: {
                FormRow(image: Image(systemName: "doc.text.magnifyingglass"), color: .accentColor) {
                    Text("Check a Backup")
                }
            }
        } footer: {
            Text("Make sure a backup opens with its password, without restoring it.")
        }
    }

    // MARK: - Password Section

    @ViewBuilder
    private var passwordSection: some View {
        let status = dataModel.backupPasswordStatus
        Section {
            BackupPasswordStatusRow(status: status)

            FormActionRow(passwordActionTitle(for: status), systemImage: "lock.shield.fill", kind: .disclosure) {
                isShowingPasswordSheet = true
            }
        } footer: {
            switch status {
            case .unknown:
                Text("Set or change the password that protects your backups.")
            case .notSet, .set:
                Text("Backups are encrypted with this password. You'll need it to restore them.")
            }
        }
        .animation(.default, value: status)
    }

    // MARK: - Split Backup Section

    private var splitBackupSection: some View {
        Section {
            FormActionRow(
                "Split Backup",
                systemImage: "square.split.1x2.fill",
                kind: .disclosure,
                actionOptions: [],
            ) {
                isShowingSplitBackup = true
            }
            .accessibilityIdentifier("backups.split-backup")
            .sheet(isPresented: $isShowingSplitBackup) {
                SplitBackupView(viewModel: SplitBackupCreateViewModel(
                    dataModel: dataModel,
                    authenticationService: authenticationService,
                    keyDeriverFactory: injector.vaultKeyDeriverFactory,
                    clock: injector.clock,
                    paperSize: BackupCreatePDFViewModel.splitBackupSize(defaults: injector.defaults),
                    files: splitBackupFiles,
                ))
            }
        } footer: {
            Text(
                "Print your backup password on three sheets. Any two open your backups, if you forget it or for someone you trust.",
            )
        }
    }

    private func passwordActionTitle(for status: VaultDataModel.BackupPasswordStatus) -> String {
        switch status {
        // Without a status row above it, the row names the feature itself.
        case .unknown: "Backup Password"
        case .notSet: "Set Up Backup Password"
        case .set: "Change Backup Password"
        }
    }
}
