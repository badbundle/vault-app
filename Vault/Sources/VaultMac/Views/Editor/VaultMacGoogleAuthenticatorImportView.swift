import SwiftUI
import VaultCore
import VaultFeed

/// Imports codes from Google Authenticator, as a sheet over a new code's editor. Its export's QR codes are read from
/// images, as the Mac app doesn't use the camera (G90), then the user chooses which accounts to add.
///
/// The keys are never shown.
struct VaultMacGoogleAuthenticatorImportView: View {
    @State var viewModel: GoogleAuthenticatorImportViewModel
    var close: () -> Void
    /// The codes have been added.
    var didImport: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if let review = viewModel.review {
                    VaultMacCodeImportReviewSections(viewModel: review)
                } else {
                    imagesSection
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
                didImport()
            }
        }
    }

    private var imagesSection: some View {
        Section {
            if let progress = viewModel.scanningHandler.progress {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(progress.scannedIndexes.count) of \(progress.total) read")
                        .font(.headline)
                        .monospacedDigit()
                    ProgressView(value: Double(progress.scannedIndexes.count), total: Double(progress.total))
                    Text("Left to read: \(progress.remainingDescription).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Button("Choose Images…") {
                Task {
                    guard let codes = await VaultMacQRCodeImageReader.chooseImages() else { return }
                    await viewModel.read(qrCodes: codes)
                }
            }
            .accessibilityIdentifier("google-authenticator-import.choose-images")
            if let readProblem = viewModel.readProblem {
                Text(readProblem.explanation)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Import from Google Authenticator")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    "In Google Authenticator, open the menu, then choose Transfer accounts and Export accounts. Take a picture of every code it shows, and choose them all here, in any order.",
                )
                Text(
                    "Delete the pictures afterwards, and from Recently Deleted: anyone who has one can make your codes.",
                )
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}
