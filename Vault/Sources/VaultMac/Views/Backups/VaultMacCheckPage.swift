import Combine
import SwiftUI
import VaultBackup
import VaultFeed
import VaultMacShared

/// Check a Backup: that a backup PDF opens with its password, without restoring it (G106). It reads neither the vault
/// nor the backup key and changes nothing, so unlike Restore it doesn't ask for Touch ID or the Mac's password first.
struct VaultMacCheckPage: View {
    var services: VaultMacBackupServices
    @State var viewModel = BackupCheckViewModel()
    /// Chooses a PDF, as the Open panel does unless a test says otherwise.
    var choosePDF: @MainActor () -> URL? = { VaultMacImportSheet.runPDFPanel(prompt: "Check") }

    @State private var decryptedVaults = PassthroughSubject<VaultApplicationPayload, Never>()
    @State private var decryptor: BackupKeyDecryptorViewModel?

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The backup opened. What it held is dropped here: the check only says that it opened.
            .onReceive(decryptedVaults) { _ in
                decryptor = nil
                viewModel.backupDidOpen()
            }
            .onChange(of: viewModel.state) { _, state in
                if case let .needsPasswordEntry(vault) = state {
                    decryptor = BackupKeyDecryptorViewModel(
                        encryptedVault: vault,
                        keyDeriverFactory: services.keyDeriverFactory,
                        encryptedVaultDecoder: services.encryptedVaultDecoder,
                        decryptedVaultSubject: decryptedVaults,
                    )
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if case let .opened(checked) = viewModel.state {
            opened(checked)
                .accessibilityIdentifier("backups.check.opened")
        } else if let decryptor {
            VaultMacBackupDecryptView(viewModel: decryptor) {
                self.decryptor = nil
                viewModel.cancelPasswordEntry()
            }
        } else {
            sources
        }
    }

    /// The backup opened: its seal, stamped in, then what opening it proved, as on iOS.
    private func opened(_ checked: BackupCheckViewModel.CheckedBackup) -> some View {
        VStack(spacing: 14) {
            BackupSealView(seal: checked.seal, stampsOnAppear: true)
                .frame(width: 96)
                .id(checked.id)
            Text("This Backup Opens")
                .font(.title2.bold())
            Text("It can be restored with this password.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Text(verbatim: "Seal \(checked.seal.code)")
                .font(.body.monospaced().weight(.semibold))
                .accessibilityLabel(Text("Backup Seal"))
                .accessibilityValue(Text(checked.seal.spokenCode))
            VStack(alignment: .leading, spacing: 10) {
                checkedStep(
                    "key.horizontal.fill",
                    "Password-derived key",
                    checked.keyDerivation ?? "Slow to guess by design",
                )
                checkedStep(
                    "checkmark.seal.fill",
                    "Unmodified",
                    "AES-256-GCM tag verified",
                )
                checkedStep(
                    "square.stack.3d.up.fill",
                    "Fully readable",
                    "All contents decoded, none kept",
                )
                if checked.usesLatestEncryption {
                    checkedStep("lock.fill", "Latest encryption", "Vault's strongest for backups")
                } else {
                    checkedStep(
                        "exclamationmark.triangle.fill",
                        "Older encryption",
                        "Make a new backup to use the latest",
                        color: .orange,
                    )
                }
            }
            .frame(maxWidth: 380, alignment: .leading)
            .padding(.top, 4)
            Button("Check Another Backup…", action: choose)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("backups.notice-action")
                .padding(.top, 4)
        }
        .padding(28)
    }

    private func checkedStep(
        _ systemImage: String,
        _ title: String,
        _ detail: String,
        color: Color = .green,
    ) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }

    private var sources: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Check a Backup")
                .font(.title2.bold())
            Text("Test a backup's password without restoring it. Nothing is added to your vault.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button("Choose PDF…") { choose() }
                .accessibilityIdentifier("backups.check.choose-pdf")
                .controlSize(.large)
            if case let .error(error) = viewModel.state {
                Text(error.userDescription ?? error.userTitle)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("backups.check.error")
            }
        }
        .padding(28)
    }

    private func choose() {
        viewModel.clearResult()
        guard let url = choosePDF() else { return }
        Task {
            await viewModel.check(pdf: VaultMacImportSheet.read(url))
        }
    }
}
