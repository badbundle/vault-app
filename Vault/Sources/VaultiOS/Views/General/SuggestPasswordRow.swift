import Foundation
import SwiftUI
import VaultCore

/// Offers a password for a form that sets one: a row that opens a `SuggestedPasswordView`.
///
/// Every form that sets a password has the same row, so none stands out, a duress password's included. It's always
/// there, whatever's been typed.
struct SuggestPasswordRow: View {
    /// Fills in the password the user chose to use. Only the password: they type it again to confirm it, which shows
    /// they've written it down. Called once the sheet has gone, so the form can move the focus.
    var usePassword: (String) -> Void

    @State private var isShowingSuggestion = false
    @State private var chosenPassword: String?

    var body: some View {
        FormActionRow("Suggest a Password", systemImage: "wand.and.sparkles", kind: .disclosure) {
            isShowingSuggestion = true
        }
        .accessibilityIdentifier("suggest-password")
        .sheet(isPresented: $isShowingSuggestion, onDismiss: useChosenPassword) {
            NavigationStack {
                SuggestedPasswordView { password in
                    chosenPassword = password
                }
            }
        }
    }

    private func useChosenPassword() {
        guard let chosenPassword else { return }
        self.chosenPassword = nil
        usePassword(chosenPassword)
    }
}

/// A `SuggestedPassword` for the user to write down, then use.
///
/// It's shown only here, and can't be copied: a password this strong belongs on paper, and the clipboard can sync to
/// other devices. The app lock's covers hide it in the app switcher and in recordings, like everything else
/// (`AppLockContainer`).
struct SuggestedPasswordView: View {
    private let makeSuggestion: () -> SuggestedPassword?
    private let usePassword: (String) -> Void

    @State private var suggestion: SuggestedPassword?
    @Environment(\.dismiss) private var dismiss

    init(
        makeSuggestion: @escaping () -> SuggestedPassword? = { .random() },
        usePassword: @escaping (String) -> Void,
    ) {
        self.makeSuggestion = makeSuggestion
        self.usePassword = usePassword
        _suggestion = State(initialValue: makeSuggestion())
    }

    var body: some View {
        Form {
            if let suggestion {
                passwordSection(suggestion)
                writeItDownSection
                anotherSection
            } else {
                unavailableSection
            }
        }
        .navigationTitle("Suggestion")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Text("Cancel")
                        .tint(.red)
                }
            }
            if let suggestion {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use This") {
                        usePassword(suggestion.password)
                        dismiss()
                    }
                    .accessibilityIdentifier("suggested-password.use")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func passwordSection(_ suggestion: SuggestedPassword) -> some View {
        Section {
            // Word by word, so a line only ever breaks after a hyphen that's part of the password. `Text` would
            // hyphenate a long word at the largest text sizes, and that hyphen would be written down too.
            WrappingLayout(spacing: 0) {
                ForEach(Array(suggestion.words.enumerated()), id: \.offset) { index, word in
                    let isLast = index == suggestion.words.count - 1
                    Text(verbatim: isLast ? word : word + SuggestedPassword.separator)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.vertical, 2)
                }
            }
            .font(.title2.monospaced().weight(.semibold))
            .privacySensitive()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: suggestion.words.joined(separator: ", ")))
            .accessibilityIdentifier("suggested-password.words")
        } footer: {
            Text("Six random words, with a hyphen between each.")
        }
    }

    private var writeItDownSection: some View {
        Section {
            FormRow(
                image: Image(systemName: "rectangle.and.pencil.and.ellipsis"),
                color: .secondary,
                style: .standard,
                alignment: .firstTextBaseline,
            ) {
                TextAndSubtitle(
                    title: "Write this down",
                    subtitle: "Vault can't show it again. You'll type it in next, to confirm it.",
                )
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var anotherSection: some View {
        Section {
            FormActionRow("Suggest Another", systemImage: "arrow.clockwise", actionOptions: []) {
                suggestion = makeSuggestion()
            }
            .accessibilityIdentifier("suggested-password.another")
        }
    }

    /// The word list is part of the app, so this would mean the app is damaged. Never a weaker password instead.
    private var unavailableSection: some View {
        Section {
            PlaceholderView(
                systemIcon: "exclamationmark.triangle.fill",
                title: "No Suggestion",
                subtitle: "Vault couldn't suggest a password. Choose one of your own.",
            )
            .padding()
            .containerRelativeFrame(.horizontal)
        }
    }
}

#Preview {
    NavigationStack {
        SuggestedPasswordView { _ in }
    }
}
