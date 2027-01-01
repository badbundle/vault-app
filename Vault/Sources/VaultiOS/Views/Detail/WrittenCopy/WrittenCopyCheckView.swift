import Foundation
import SwiftUI
import VaultFeed

/// Checks a copy the user wrote down against the open recovery phrase or private key, in a sheet over its page.
///
/// It never shows any of the item: the user types what their copy says, and it says where that's different
/// (`WrittenCopyCheckViewModel`). It's covered as the item's page is while Vault isn't in the foreground or the screen
/// is being recorded. Once the item locks it closes, and what was typed is forgotten.
@MainActor
struct WrittenCopyCheckView<ItemViewModel: DetailViewModel>: View {
    var item: ItemViewModel
    @Bindable var viewModel: WrittenCopyCheckViewModel
    var hiddenNotice: VaultItemHiddenNotice

    @State private var isPassphraseRevealed = false
    @FocusState private var focusedField: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field: Hashable {
        case words
        case passphrase
    }

    var body: some View {
        NavigationStack {
            VaultItemCover(viewModel: item, hiddenNotice: hiddenNotice) {
                Form {
                    copySection
                    if viewModel.hasPassphrase {
                        passphraseSection
                    }
                    checkSection
                }
            }
            .navigationTitle(Text("Check a Written Copy"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done")
                    }
                    .accessibilityIdentifier("written-copy.done")
                }
            }
        }
        .sensoryFeedback(trigger: viewModel.checkCount) {
            isMatch ? .success : .error
        }
        .onChange(of: viewModel.checkCount) {
            let results = [viewModel.result, viewModel.passphraseResult].compactMap { $0?.title }
            AccessibilityNotification.Announcement(results.joined(separator: ". ")).post()
        }
        .onChange(of: item.isLocked) { _, isLocked in
            if isLocked {
                close()
            }
        }
        .onDisappear { viewModel.clear() }
    }

    private var isMatch: Bool {
        [viewModel.result, viewModel.passphraseResult].allSatisfy { $0?.isMatch ?? true }
    }

    private func close() {
        viewModel.clear()
        dismiss()
    }

    // MARK: - The copy

    private var copySection: some View {
        Section {
            if viewModel.isRecoveryPhrase {
                TextField("Words", text: $viewModel.typedCopy, axis: .vertical)
                    .lineLimit(4...)
                    .font(.body.monospaced())
                    .secretTextInput(SecretTextInput(capitalization: .never, isASCIIOnly: viewModel.isASCIIOnly))
                    .privacySensitive()
                    .focused($focusedField, equals: .words)
                    // The words are never copied, even while they're typed: Cut and Copy do nothing here.
                    .editedTextCopying(.nothing, isFocused: focusedField == .words)
                    .accessibilityIdentifier("written-copy.words")
            } else {
                PrivateKeyTextEditor(text: $viewModel.typedCopy, accessibilityLabel: "Private Key")
                    .secretTextInput(.verbatim)
                    .privacySensitive()
                    .padding(.vertical, 4)
            }
        } header: {
            HStack {
                Text(viewModel.isRecoveryPhrase ? "Words on Your Copy" : "Key on Your Copy")
                Spacer()
                if let progress = viewModel.progress {
                    Text(progress)
                        .monospacedDigit()
                }
            }
        } footer: {
            Text(viewModel.isRecoveryPhrase
                ? "Type the words from your paper or metal copy, in order, with a space between them. If it only has the first four letters of each, type those."
                : "Type the key from your paper copy. Spaces and line breaks in a key of one line don't matter.")
        }
    }

    private var passphraseSection: some View {
        Section {
            LabeledTextField(
                "Passphrase",
                text: $viewModel.typedPassphrase,
                kind: .secure(isRevealed: $isPassphraseRevealed),
                copying: .nothing,
            )
            .fontDesign(.monospaced)
            .secretTextInput(.verbatim)
            .privacySensitive()
            .focused($focusedField, equals: .passphrase)
        } footer: {
            Text("Type it exactly as your copy has it. Leave it empty if your copy doesn't have it.")
        }
    }

    // MARK: - The result

    private var checkSection: some View {
        Section {
            FormActionRow("Check", systemImage: "checkmark.rectangle.fill") {
                focusedField = nil
                viewModel.check()
            }
            .disabled(!viewModel.canCheck)
            .accessibilityIdentifier("written-copy.check")
            if let result = viewModel.result {
                resultRow(result)
                    .accessibilityIdentifier("written-copy.result")
            }
            if let result = viewModel.passphraseResult {
                resultRow(result)
            }
        } footer: {
            Text("Vault doesn't keep what you type, or that you checked.")
        }
    }

    private func resultRow(_ result: WrittenCopyCheckViewModel.Result) -> some View {
        DetailPageCardLabel(
            title: result.title,
            subtitle: result.detail,
            systemImage: result.isMatch ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
            tint: result.isMatch ? .green : .orange,
        )
        .accessibilityElement(children: .combine)
    }
}

/// The row on a recovery phrase's page, or a private key's, that opens the check.
struct WrittenCopyCheckSection: View {
    var open: () -> Void

    var body: some View {
        Section {
            FormActionRow(
                "Check a Written Copy",
                systemImage: "pencil.and.list.clipboard",
                kind: .disclosure,
                actionOptions: [],
                action: open,
            )
            .accessibilityIdentifier("detail.check-written-copy")
        } footer: {
            Text("Find out whether the copy you wrote down has a mistake in it.")
        }
    }
}
