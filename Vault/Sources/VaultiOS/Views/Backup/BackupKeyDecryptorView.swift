import Foundation
import SwiftUI
import VaultFeed

/// Asks for the password a backup was made with, and recreates its key to decrypt it.
///
/// Recreating the key is deliberately slow, so Cancel stays enabled while it runs: with interactive dismissal
/// disabled, it's the way out.
@MainActor
struct BackupKeyDecryptorView: View {
    @State private var viewModel: BackupKeyDecryptorViewModel
    @State private var decryptionTask: Task<Void, Never>?
    @State private var isScanningSplitBackup = false
    @FocusState private var isPasswordFocused: Bool
    private let intervalTimer: any IntervalTimer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(viewModel: BackupKeyDecryptorViewModel, intervalTimer: any IntervalTimer) {
        self.viewModel = viewModel
        self.intervalTimer = intervalTimer
    }

    var body: some View {
        Form {
            headerSection
            if let splitBackup = viewModel.splitBackup {
                splitBackupSection(note: splitBackup.note)
            } else {
                passwordSection
            }
            decryptSection
            if viewModel.splitBackup == nil {
                useSplitBackupSection
            }
        }
        .navigationTitle(Text("Decrypt Backup"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(viewModel.isDecrypting || isDecrypted)
        .animation(.snappy, value: viewModel.isDecrypting)
        .animation(.snappy, value: viewModel.decryptionKeyState)
        .animation(.snappy, value: viewModel.splitBackup != nil)
        .sensoryFeedback(.success, trigger: isDecrypted) { _, newValue in
            newValue
        }
        .task {
            // The password is the one thing to enter here, so start typing straight away.
            isPasswordFocused = true
        }
        .task(id: isDecrypted) {
            guard isDecrypted else { return }
            // Long enough to see the lock open. With Reduce Motion, there's nothing to wait for.
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
            }
            dismiss()
        }
        .onChange(of: viewModel.failedAttemptCount) {
            if case let .error(error) = viewModel.decryptionKeyState {
                AccessibilityNotification.Announcement(error.userTitle).post()
            }
            isPasswordFocused = viewModel.splitBackup == nil
        }
        .onDisappear {
            decryptionTask?.cancel()
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                // Deliberately enabled while the key is recreated: with interactive dismissal disabled, this is
                // the only way out of the derivation, which can take up to a minute.
                Button {
                    decryptionTask?.cancel()
                    dismiss()
                } label: {
                    Text("Cancel")
                }
                .tint(.red)
                .disabled(isDecrypted)
            }
        }
    }

    private var isDecrypted: Bool {
        viewModel.decryptionKeyState.isSuccess
    }

    // MARK: - Header Section

    /// The backup password's shield, as on the screen that sets it, which opens once the backup is decrypted, and the
    /// backup's seal, so the user can see it's the backup they meant.
    private var headerSection: some View {
        Section {
            BackupHeroHeader(
                title: viewModel.splitBackup == nil ? "Enter Backup Password" : "Using Split Backup",
                subtitle: viewModel.splitBackup == nil
                    ? "Use the password this backup was made with."
                    : "The password is on the two sheets you scanned.",
                systemImage: isDecrypted ? "lock.open.fill" : "lock.shield.fill",
                color: isDecrypted ? .green : .accentColor,
                iconSize: 56,
            ) {
                BackupSealLabel(seal: viewModel.seal)
            }
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
        }
    }

    // MARK: - Password Section

    private var passwordSection: some View {
        Section {
            LabeledTextField(
                "Backup Password",
                text: $viewModel.enteredPassword,
                kind: .secure(),
                status: viewModel.decryptionKeyState.isError ? .error() : .none,
            )
            .secretTextInput(.verbatim)
            .focused($isPasswordFocused)
            .submitLabel(.done)
            .onSubmit(decrypt)
            .disabled(viewModel.isDecrypting || isDecrypted)
            .wrongPasswordFeedback(trigger: viewModel.failedAttemptCount)
        }
    }

    // MARK: - Split Backup

    private var useSplitBackupSection: some View {
        Section {
            FormActionRow(
                "Use Split Backup",
                subtitle: "Scan two printed sheets",
                systemImage: "square.split.1x2.fill",
                color: .indigo,
                kind: .disclosure,
                actionOptions: [],
            ) {
                isPasswordFocused = false
                isScanningSplitBackup = true
            }
            .disabled(viewModel.isDecrypting || isDecrypted)
            .accessibilityIdentifier("backup.use-split-backup")
            .sheet(isPresented: $isScanningSplitBackup) {
                NavigationStack {
                    SplitBackupScannerView(intervalTimer: intervalTimer) { contents in
                        viewModel.useSplitBackup(contents)
                    }
                }
            }
        }
    }

    /// The note is shown, as it's there to be read by whoever has two sheets. The password isn't.
    private func splitBackupSection(note: String) -> some View {
        Section {
            if note.isNotEmpty {
                Text(note)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FormActionRow("Type the Password Instead", systemImage: "keyboard") {
                viewModel.stopUsingSplitBackup()
            }
            .disabled(viewModel.isDecrypting || isDecrypted)
        } header: {
            Text(note.isEmpty ? "Password" : "Private Note")
        } footer: {
            if note.isNotEmpty {
                Text("Written when the sheets were made. Read it now if you need it: Vault doesn't keep it.")
            }
        }
    }

    // MARK: - Decrypt Section

    private var decryptSection: some View {
        Section {
            FormActionRow("Decrypt", systemImage: "lock.open.fill") {
                decrypt()
            }
            .disabled(!viewModel.canAttemptDecryption || viewModel.isDecrypting || isDecrypted)
        } footer: {
            decryptionStatus
        }
    }

    @ViewBuilder
    private var decryptionStatus: some View {
        if viewModel.isDecrypting {
            HStack(alignment: .center, spacing: 4) {
                ProgressView()
                Text("Decrypting the backup. This can take up to a minute.")
            }
        } else if case let .error(error) = viewModel.decryptionKeyState {
            Label(error.userTitle, systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
        }
    }

    private func decrypt() {
        guard viewModel.canAttemptDecryption, !viewModel.isDecrypting, !isDecrypted else { return }
        isPasswordFocused = false
        decryptionTask?.cancel()
        decryptionTask = Task {
            await viewModel.attemptDecryption()
        }
    }
}
