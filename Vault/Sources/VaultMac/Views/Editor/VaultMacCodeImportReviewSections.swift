import SwiftUI
import VaultCore
import VaultFeed

/// The codes that came from another app, in a form: those to choose from, those Vault can't add, and what was left
/// out. The keys are never shown.
struct VaultMacCodeImportReviewSections: View {
    @Bindable var viewModel: CodeImportReviewViewModel

    var body: some View {
        if viewModel.didFailToSave {
            Label("Something went wrong. None of the codes were added.", systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
        }
        if viewModel.accounts.isNotEmpty {
            accountsSection
        }
        if viewModel.unsupportedAccounts.isNotEmpty {
            unsupportedSection
        }
        if viewModel.accounts.isEmpty, viewModel.unsupportedAccounts.isEmpty {
            Text(viewModel.emptyMessage)
                .foregroundStyle(.secondary)
        }
        if let leftOutMessage = viewModel.leftOutMessage {
            Section {} footer: {
                footnote(leftOutMessage)
            }
        }
    }

    private var accountsSection: some View {
        Section {
            ForEach($viewModel.accounts) { $account in
                Toggle(isOn: $account.isSelected) {
                    label(title: account.title, subtitle: account.subtitle)
                }
                .toggleStyle(.checkbox)
                .disabled(viewModel.state != .reviewing)
            }
        } header: {
            Text(viewModel.accounts.count == 1 ? "1 Code" : "\(viewModel.accounts.count) Codes")
        } footer: {
            footnote(viewModel.checkFirstMessage)
        }
    }

    private var unsupportedSection: some View {
        Section {
            ForEach(Array(viewModel.unsupportedAccounts.enumerated()), id: \.offset) { _, account in
                label(title: account.title, subtitle: account.subtitle)
                    .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Can't Be Added")
        } footer: {
            footnote(viewModel.keepUsingMessage)
        }
    }

    private func label(title: String, subtitle: String?) -> some View {
        VStack(alignment: .leading) {
            Text(title)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

/// An import's Cancel button, and Add once there are codes to choose from.
struct VaultMacCodeImportButtons: View {
    var review: CodeImportReviewViewModel?
    var close: () -> Void

    var body: some View {
        HStack {
            Spacer()
            if review?.state == .saving {
                ProgressView()
                    .controlSize(.small)
            }
            Button("Cancel", role: .cancel, action: close)
                .keyboardShortcut(.cancelAction)
                .disabled(review?.state == .saving)
            if let review {
                Button(review.selectedCount == 0 ? "Add" : "Add \(review.selectedCount)") {
                    Task { await review.addSelectedAccounts() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!review.canAdd)
                .accessibilityIdentifier("code-import.add")
            }
        }
        .padding()
    }
}
