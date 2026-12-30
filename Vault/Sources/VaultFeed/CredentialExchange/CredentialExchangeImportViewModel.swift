import AuthenticationServices
import Foundation

/// Takes in codes that another app sent through the system (Apple's Credential Exchange), then shows them, for the
/// user to choose which to add (`CodeImportReviewViewModel`).
///
/// The system asks the user in the other app, then opens Vault with a token, which it swaps for the data. Vault only
/// asks for the data once it's unlocked, keeps only the codes in it, and sends nothing back (G120).
@MainActor
@Observable
public final class CredentialExchangeImportViewModel {
    /// The codes that were sent, once they're here.
    public private(set) var review: CodeImportReviewViewModel?
    /// The system had nothing for the token: it was used already, or the other app gave up.
    public private(set) var didFail = false

    @ObservationIgnored private var token: UUID?
    private let dataModel: VaultDataModel
    private let editor: any OTPCodeDetailEditor
    private let defaults: NewItemDefaults
    private let importCredentials: @MainActor (UUID) async throws -> ASExportedCredentialData

    /// - Parameters:
    ///   - token: What the system opened Vault with (`ExternalRequest`).
    ///   - defaults: What each code starts with, as any new code does.
    ///   - importCredentials: Swaps the token for the data. Tests make their own.
    public init(
        token: UUID,
        dataModel: VaultDataModel,
        editor: any OTPCodeDetailEditor,
        defaults: NewItemDefaults,
        importCredentials: @escaping @MainActor (UUID) async throws -> ASExportedCredentialData = { token in
            try await ASCredentialImportManager().importCredentials(token: token)
        },
    ) {
        self.token = token
        self.dataModel = dataModel
        self.editor = editor
        self.defaults = defaults
        self.importCredentials = importCredentials
    }

    /// Asks the system for the codes. It only gives them once, so this only ever asks once.
    public func onAppear() async {
        guard let token else { return }
        self.token = nil
        do {
            // The passwords that came with the codes go as this ends, as nothing else holds the data.
            let contents = try await CredentialExchangeContents(importCredentials(token))
            review = await CodeImportReviewViewModel(
                source: .anotherApp,
                codes: contents.codes,
                unsupportedAccounts: contents.unsupportedAccounts,
                leftOutCount: contents.otherCount,
                dataModel: dataModel,
                editor: editor,
                defaults: defaults,
            )
        } catch {
            didFail = true
        }
    }

    /// Shown if the codes didn't arrive.
    public static let failureTitle = "Couldn't Import Codes"
    public static let failureMessage = "Vault didn't get anything from the other app. Go back to it and export again."
}
