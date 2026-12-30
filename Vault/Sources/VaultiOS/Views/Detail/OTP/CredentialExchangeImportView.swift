import SwiftUI
import VaultFeed

/// Imports codes that another app sent through the system, as a sheet over the feed: choose which to add.
struct CredentialExchangeImportView: View {
    @State private var viewModel: CredentialExchangeImportViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: CredentialExchangeImportViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        Form {
            if let review = viewModel.review {
                CodeImportReviewSections(viewModel: review)
            } else if viewModel.didFail {
                failureSection
            } else {
                Section {
                    ProgressView("Getting the codes…")
                        .frame(maxWidth: .infinity)
                        .padding()
                }
            }
        }
        .navigationTitle(viewModel.review == nil ? "Import Codes" : "Choose Codes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { CodeImportToolbar(review: viewModel.review, cancel: { dismiss() }) }
        // They're only sent once, so a swipe doesn't lose them.
        .interactiveDismissDisabled(viewModel.review?.accounts.isNotEmpty ?? false)
        .sensoryFeedback(.success, trigger: viewModel.review?.state) { _, newValue in
            newValue == .done
        }
        .task { await viewModel.onAppear() }
        .onChange(of: viewModel.review?.state) { _, state in
            if state == .done {
                dismiss()
            }
        }
    }

    private var failureSection: some View {
        Section {
            PlaceholderView(
                systemIcon: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90",
                title: CredentialExchangeImportViewModel.failureTitle,
                subtitle: CredentialExchangeImportViewModel.failureMessage,
            )
            .padding()
            .containerRelativeFrame(.horizontal)
        }
    }
}
