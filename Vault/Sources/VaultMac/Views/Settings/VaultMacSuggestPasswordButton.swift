import SwiftUI
import VaultCore

/// Offers a password for a form that sets one: a button that opens a `VaultMacSuggestedPasswordSheet`.
///
/// Every form that sets a password has the same button, so none stands out, a duress password's included. It's always
/// there, whatever's been typed.
struct VaultMacSuggestPasswordButton: View {
    /// Fills in the password the user chose to use. Only the password: they type it again to confirm it, which shows
    /// they've written it down.
    var usePassword: (String) -> Void

    @State private var isShowingSuggestion = false

    var body: some View {
        Button("Suggest a Password…") {
            isShowingSuggestion = true
        }
        .accessibilityIdentifier("suggest-password")
        // A sheet, as `VaultMacWindowPrivacy` keeps every sheet out of recordings.
        .sheet(isPresented: $isShowingSuggestion) {
            VaultMacSuggestedPasswordSheet(usePassword: usePassword)
        }
    }
}

/// A `SuggestedPassword` for the user to write down, then use.
///
/// It's shown only here, and can't be selected or copied: a password this strong belongs on paper, and the clipboard
/// can sync to other devices.
struct VaultMacSuggestedPasswordSheet: View {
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
        VStack(alignment: .leading, spacing: 16) {
            Text("Suggested Password")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let suggestion {
                words(of: suggestion)
                Text(
                    "Six random words, with a hyphen between each. Write this down: Vault can't show it again. You'll type it in next, to confirm it.",
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                // The word list is part of the app, so this would mean the app is damaged. Never a weaker password
                // instead.
                Text("Vault couldn't suggest a password. Choose one of your own.")
                    .foregroundStyle(.secondary)
            }
            buttons
        }
        .padding(20)
        .frame(width: 440)
    }

    private func words(of suggestion: SuggestedPassword) -> some View {
        Text(verbatim: Self.lines(of: suggestion))
            .font(.title2.monospaced().weight(.semibold))
            .lineSpacing(4)
            .lineLimit(2)
            .minimumScaleFactor(0.5)
            .privacySensitive()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: suggestion.words.joined(separator: ", ")))
            .accessibilityIdentifier("suggested-password.words")
    }

    /// The password over two lines, broken after a hyphen that's part of it. Left to wrap by itself, `Text` could
    /// hyphenate a word, and that hyphen would be written down too.
    static func lines(of suggestion: SuggestedPassword) -> String {
        let half = suggestion.words.count / 2
        let separator = SuggestedPassword.separator
        return suggestion.words.prefix(half).joined(separator: separator) + separator + "\n"
            + suggestion.words.dropFirst(half).joined(separator: separator)
    }

    private var buttons: some View {
        HStack {
            if suggestion != nil {
                Button("Suggest Another") {
                    suggestion = makeSuggestion()
                }
                .accessibilityIdentifier("suggested-password.another")
            }
            Spacer()
            Button("Cancel", role: .cancel) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            if let suggestion {
                Button("Use This") {
                    usePassword(suggestion.password)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("suggested-password.use")
            }
        }
    }
}
