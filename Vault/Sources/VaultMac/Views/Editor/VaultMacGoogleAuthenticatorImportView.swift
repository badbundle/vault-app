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
                switch viewModel.state {
                case .scanning:
                    imagesSection
                case .reviewing, .saving, .done:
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
                        Text("This export has no accounts in it.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            buttons
        }
        .frame(width: 480, height: 520)
        .task { await viewModel.onAppear() }
        .onChange(of: viewModel.state) { _, state in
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
            Text("Check that Vault's codes work before you delete anything from Google Authenticator.")
                .font(.footnote)
                .foregroundStyle(.secondary)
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
            Text("Keep using these in Google Authenticator.")
                .font(.footnote)
                .foregroundStyle(.secondary)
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

    private var buttons: some View {
        HStack {
            Spacer()
            if viewModel.state == .saving {
                ProgressView()
                    .controlSize(.small)
            }
            Button("Cancel", role: .cancel, action: close)
                .keyboardShortcut(.cancelAction)
                .disabled(viewModel.state == .saving)
            if viewModel.state != .scanning {
                Button(viewModel.selectedCount == 0 ? "Add" : "Add \(viewModel.selectedCount)") {
                    Task { await viewModel.addSelectedAccounts() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!viewModel.canAdd)
                .accessibilityIdentifier("google-authenticator-import.add")
            }
        }
        .padding()
    }
}
