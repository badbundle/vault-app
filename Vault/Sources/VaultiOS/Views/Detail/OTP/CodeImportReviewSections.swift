import SwiftUI
import VaultCore
import VaultFeed

/// The codes that came from another app, in a form: those to choose from, those Vault can't add, and what was left
/// out. The keys are never shown.
struct CodeImportReviewSections: View {
    @Bindable var viewModel: CodeImportReviewViewModel

    var body: some View {
        if viewModel.didFailToSave {
            failureSection
        }
        if viewModel.accounts.isNotEmpty {
            accountsSection
        }
        if viewModel.unsupportedAccounts.isNotEmpty {
            unsupportedSection
        }
        if viewModel.accounts.isEmpty, viewModel.unsupportedAccounts.isEmpty {
            emptySection
        }
        if let leftOutMessage = viewModel.leftOutMessage {
            Section {} footer: {
                Text(leftOutMessage)
            }
        }
    }

    private var accountsSection: some View {
        Section {
            ForEach($viewModel.accounts) { $account in
                Toggle(isOn: $account.isSelected) {
                    TextAndSubtitle(title: account.title, subtitle: account.subtitle)
                }
                .disabled(viewModel.state != .reviewing)
            }
        } header: {
            Text(viewModel.accounts.count == 1 ? "1 Code" : "\(viewModel.accounts.count) Codes")
        } footer: {
            Text(viewModel.checkFirstMessage)
        }
    }

    private var unsupportedSection: some View {
        Section {
            ForEach(Array(viewModel.unsupportedAccounts.enumerated()), id: \.offset) { _, account in
                TextAndSubtitle(title: account.title, subtitle: account.subtitle)
                    .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Can't Be Added")
        } footer: {
            Text(viewModel.keepUsingMessage)
        }
    }

    private var emptySection: some View {
        Section {
            PlaceholderView(
                systemIcon: "qrcode",
                title: "No Codes",
                subtitle: viewModel.emptyMessage,
            )
            .padding()
            .containerRelativeFrame(.horizontal)
        }
    }

    private var failureSection: some View {
        Section {
            Label("Something went wrong. None of the codes were added.", systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
        }
    }
}

/// An import's Cancel button, and Add once there are codes to choose from.
struct CodeImportToolbar: ToolbarContent {
    var review: CodeImportReviewViewModel?
    var cancel: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(action: cancel) {
                Text("Cancel")
                    .tint(.red)
            }
            .disabled(review?.state == .saving)
        }
        if let review {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await review.addSelectedAccounts() }
                } label: {
                    if review.state == .saving {
                        ProgressView()
                    } else {
                        Text(review.selectedCount == 0 ? "Add" : "Add \(review.selectedCount)")
                    }
                }
                .disabled(!review.canAdd)
                .accessibilityIdentifier("code-import.add")
            }
        }
    }
}
