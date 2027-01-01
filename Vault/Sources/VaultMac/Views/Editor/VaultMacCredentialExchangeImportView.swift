import SwiftUI
import VaultFeed

/// Imports codes that another app sent through the system, as a sheet over the main window: choose which to add.
struct VaultMacCredentialExchangeImportView: View {
    @State var viewModel: CredentialExchangeImportViewModel
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if let review = viewModel.review {
                    VaultMacCodeImportReviewSections(viewModel: review)
                } else if viewModel.didFail {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(CredentialExchangeImportViewModel.failureTitle)
                            .font(.headline)
                        Text(CredentialExchangeImportViewModel.failureMessage)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    ProgressView("Getting the codes…")
                        .frame(maxWidth: .infinity)
                        .padding()
                }
            }
            .formStyle(.grouped)
            Divider()
            VaultMacCodeImportButtons(review: viewModel.review, close: close)
        }
        .frame(width: 480, height: 520)
        .task { await viewModel.onAppear() }
        .onChange(of: viewModel.review?.state) { _, state in
            if state == .done {
                close()
            }
        }
    }
}
