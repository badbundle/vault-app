import SwiftUI
import VaultCore
import VaultFeed

/// Checks a copy the user wrote down against the open recovery phrase or private key, with the shared model.
///
/// It never shows any of the item: the user types what their copy says, and it says where that's different. It closes
/// once Vault isn't the active app, as the item's page locks then, and what was typed is forgotten.
struct VaultMacWrittenCopyCheckView: View {
    @State var viewModel: WrittenCopyCheckViewModel
    var close: () -> Void

    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        VStack(spacing: 0) {
            Form {
                copySection
                if viewModel.hasPassphrase {
                    Section {
                        VaultMacSecureField(
                            "Passphrase",
                            text: $viewModel.typedPassphrase,
                            identifier: "written-copy.passphrase",
                        )
                    } footer: {
                        footer("Type it exactly as your copy has it. Leave it empty if your copy doesn't have it.")
                    }
                }
                if let result = viewModel.result {
                    resultRow(result)
                }
                if let result = viewModel.passphraseResult {
                    resultRow(result)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Text("Vault doesn't keep what you type, or that you checked.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done", role: .cancel, action: close)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("written-copy.done")
                Button("Check") { viewModel.check() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!viewModel.canCheck)
                    .accessibilityIdentifier("written-copy.check")
            }
            .padding(16)
        }
        .frame(width: 520, height: viewModel.hasPassphrase ? 540 : 460)
        .onChange(of: viewModel.checkCount) {
            let results = [viewModel.result, viewModel.passphraseResult].compactMap { $0?.title }
            AccessibilityNotification.Announcement(results.joined(separator: ". ")).post()
        }
        .onChange(of: appearsActive) { _, isActive in
            if !isActive {
                viewModel.clear()
                close()
            }
        }
        .onDisappear { viewModel.clear() }
    }

    private var copySection: some View {
        Section {
            VaultMacTextEditor(
                text: $viewModel.typedCopy,
                isMonospaced: true,
                accessibilityLabel: viewModel.isRecoveryPhrase ? "Words on Your Copy" : "Key on Your Copy",
                identifier: "written-copy.text",
                // Never copied, even while it's typed, as in the item's editor.
                copiesText: false,
            )
            .frame(height: 120)
        } header: {
            HStack {
                Text(viewModel.isRecoveryPhrase ? "Words on Your Copy" : "Key on Your Copy")
                Spacer()
                if let progress = viewModel.progress {
                    Text(progress)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        } footer: {
            footer(viewModel.isRecoveryPhrase
                ? "Type the words from your paper or metal copy, in order, with a space between them. If it only has the first four letters of each, type those."
                : "Type the key from your paper copy. Spaces and line breaks in a key of one line don't matter.")
        }
    }

    private func footer(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resultRow(_ result: WrittenCopyCheckViewModel.Result) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .fontWeight(.semibold)
                Text(result.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image(systemName: result.isMatch ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(result.isMatch ? .green : .orange)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Opens the check from an item's page, which masks what it shows first: it's what the copy says that counts.
struct VaultMacWrittenCopyCheckButton: View {
    var original: WrittenCopyCheckViewModel.Original
    var hide: () -> Void

    @Environment(\.vaultMacEdit) private var open

    var body: some View {
        Button("Check a Written Copy…") {
            hide()
            open?(.checkWrittenCopy(original))
        }
        .disabled(open == nil)
        .help("Find out whether the copy you wrote down has a mistake in it")
        .accessibilityIdentifier("detail.check-written-copy")
    }
}
