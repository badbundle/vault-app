import SwiftUI
import VaultCore
import VaultFeed

/// Adds or edits a code, with the shared editor's model, as the iOS app's does: the same fields and the same checks
/// before it's saved (G77). A new code's key is typed in, or read from an image of its QR code.
struct VaultMacCodeEditor: View {
    @State var viewModel: OTPCodeDetailViewModel
    var close: () -> Void

    @State private var scanProblem: String?
    @State private var googleAuthenticatorImport: PresentedImport?

    private struct PresentedImport: Identifiable {
        let id = UUID()
        let viewModel: GoogleAuthenticatorImportViewModel
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if viewModel.isInitialCreation {
                    keySection
                }
                Section("Details") {
                    VaultMacTextField(
                        "Site Name",
                        text: $viewModel.editingModel.detail.issuerTitle,
                        identifier: "editor.issuer",
                    )
                    VaultMacTextField(
                        "Account",
                        text: $viewModel.editingModel.detail.accountNameTitle,
                        identifier: "editor.account",
                    )
                    VaultMacTextField("Description", text: $viewModel.editingModel.detail.description)
                }
                VaultMacAppearanceSection(
                    color: $viewModel.editingModel.detail.color,
                    tags: $viewModel.editingModel.detail.tags,
                    allTags: viewModel.allTags,
                )
                VaultMacPrivacySection(
                    viewConfig: $viewModel.editingModel.detail.viewConfig,
                    searchPassphrase: $viewModel.editingModel.detail.searchPassphrase,
                    hasExistingSearchPassphrase: viewModel.editingModel.detail.hasExistingSearchPassphrase,
                    killphraseEnabled: $viewModel.editingModel.detail.killphraseEnabled,
                    newKillphrase: $viewModel.editingModel.detail.newKillphrase,
                    lockState: $viewModel.editingModel.detail.lockState,
                )
            }
            .formStyle(.grouped)
            Divider()
            VaultMacEditorButtons(
                canSave: viewModel.editingModel
                    .isValid && (viewModel.isInitialCreation || viewModel.editingModel.isDirty),
                isSaving: viewModel.isSaving,
                deleteConfirmation: viewModel.isInitialCreation
                    ? nil
                    : (viewModel.strings.deleteConfirmTitle, viewModel.strings.deleteConfirmSubtitle),
                cancel: close,
                save: {
                    await viewModel.saveChanges()
                    // A new item's editor closes once it's created, and an existing one's once its changes are saved.
                    if !viewModel.isInitialCreation, !viewModel.editingModel.isDirty {
                        close()
                    }
                },
                delete: { await viewModel.delete() },
            )
        }
        .frame(width: 520, height: 620)
        #if DEBUG
        .onAppear { VaultMacScreenshotMode.showEditorScene(in: viewModel) }
        #endif
        .onReceive(viewModel.isFinishedPublisher()) { close() }
        .vaultMacEditorErrorAlert(viewModel.didEncounterErrorPublisher())
    }

    private var keySection: some View {
        Section {
            Button("Choose Image of QR Code…") {
                Task { await readImage() }
            }
            Button("Import from Google Authenticator…") {
                importFromGoogleAuthenticator()
            }
            .accessibilityIdentifier("editor.import-google-authenticator")
            .sheet(item: $googleAuthenticatorImport) { presented in
                VaultMacGoogleAuthenticatorImportView(
                    viewModel: presented.viewModel,
                    close: { googleAuthenticatorImport = nil },
                    didImport: {
                        googleAuthenticatorImport = nil
                        viewModel.didImportCodes()
                    },
                )
            }
            if let scanProblem {
                Text(scanProblem)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("editor.scan-problem")
            }
            Picker("Type", selection: $viewModel.editingModel.detail.codeType) {
                Text("Time-Based").tag(OTPAuthType.Kind.totp)
                Text("Counter-Based").tag(OTPAuthType.Kind.hotp)
            }
            VaultMacTextField(
                "Secret Key",
                text: $viewModel.editingModel.detail.secretBase32String,
                isMonospaced: true,
                identifier: "editor.secret",
            )
            switch viewModel.editingModel.detail.codeType {
            case .totp:
                Stepper(
                    "Period: \(viewModel.editingModel.detail.totpPeriodLength) seconds",
                    value: $viewModel.editingModel.detail.totpPeriodLength,
                    in: 1 ... 3600,
                )
            case .hotp:
                Stepper(
                    "Counter: \(viewModel.editingModel.detail.hotpCounterValue)",
                    value: $viewModel.editingModel.detail.hotpCounterValue,
                    in: 0 ... UInt64(Int64.max),
                )
            }
            Picker("Algorithm", selection: $viewModel.editingModel.detail.algorithm) {
                ForEach(OTPAuthAlgorithm.allCases, id: \.self) { algorithm in
                    Text(Self.name(of: algorithm)).tag(algorithm)
                }
            }
            Picker("Digits", selection: $viewModel.editingModel.detail.numberOfDigits) {
                ForEach([6, 7, 8] as [UInt16], id: \.self) { digits in
                    Text("\(digits)").tag(digits)
                }
            }
        } header: {
            Text("Code")
        }
    }

    private func readImage() async {
        guard let codes = await VaultMacQRCodeImageReader.chooseImage() else { return }
        guard let text = codes.first else {
            scanProblem = "There's no QR code in that image."
            return
        }
        apply(scanned: text)
    }

    private func importFromGoogleAuthenticator(firstPart: GoogleAuthenticatorExportPart? = nil) {
        googleAuthenticatorImport = viewModel.makeGoogleAuthenticatorImport(firstPart: firstPart)
            .map(PresentedImport.init)
    }

    private static func name(of algorithm: OTPAuthAlgorithm) -> String {
        switch algorithm {
        case .sha1: "SHA-1"
        case .sha256: "SHA-256"
        case .sha512: "SHA-512"
        }
    }

    /// Fills the key in from a scanned code, once it's checked (G77), or imports the codes in an export from Google
    /// Authenticator.
    private func apply(scanned text: String) {
        switch Self.code(scanned: text) {
        case let .code(code):
            viewModel.applyScannedCode(code)
            scanProblem = nil
        case let .googleAuthenticatorExport(part):
            scanProblem = nil
            importFromGoogleAuthenticator(firstPart: part)
        case nil:
            scanProblem = "That QR code isn't a code Vault can use."
        }
    }

    /// What's in a scanned QR code, checked as the iOS app checks it (G77), or `nil` if it isn't one Vault can use.
    nonisolated static func code(scanned text: String) -> ScannedOTPCode? {
        guard case let .endScanning(.dataRetrieved(scanned)) = OTPCodeScanningHandler().decode(data: text) else {
            return nil
        }
        return scanned
    }
}
