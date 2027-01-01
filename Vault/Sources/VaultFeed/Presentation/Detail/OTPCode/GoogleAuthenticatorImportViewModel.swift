import Foundation
import FoundationExtensions
import VaultCore

/// Imports codes from Google Authenticator: scans its export's QR codes, then shows what's in them, for the user to
/// choose which to add (`CodeImportReviewViewModel`).
@MainActor
@Observable
public final class GoogleAuthenticatorImportViewModel {
    /// Why an image's QR codes couldn't be used.
    public enum ReadProblem: Equatable, Sendable {
        case noQRCode
        case notAnExport
        /// Its codes are from another export than the ones already read.
        case anotherExport
    }

    /// The export's accounts, once all its QR codes have been scanned.
    public private(set) var review: CodeImportReviewViewModel?
    public private(set) var readProblem: ReadProblem?
    public let scanningHandler: GoogleAuthenticatorExportScanningHandler

    private let dataModel: VaultDataModel
    private let editor: any OTPCodeDetailEditor
    private let defaults: NewItemDefaults

    /// - Parameters:
    ///   - firstPart: The first QR code, if it was scanned where a single code was expected.
    ///   - defaults: What each code starts with, as any new code does.
    public init(
        firstPart: GoogleAuthenticatorExportPart? = nil,
        dataModel: VaultDataModel,
        editor: any OTPCodeDetailEditor,
        defaults: NewItemDefaults,
    ) {
        scanningHandler = GoogleAuthenticatorExportScanningHandler(firstPart: firstPart)
        self.dataModel = dataModel
        self.editor = editor
        self.defaults = defaults
    }

    /// Goes straight to the accounts if the first QR code was the only one.
    public func onAppear() async {
        guard review == nil, let export = scanningHandler.export else { return }
        await showReview(of: export)
    }

    /// Reads the QR codes found in images the user chose, in any order.
    public func read(qrCodes: [String]) async {
        guard review == nil else { return }
        readProblem = qrCodes.isEmpty ? .noQRCode : nil
        for qrCode in qrCodes {
            switch scanningHandler.decode(data: qrCode) {
            case .continueScanning(.invalidCode), .endScanning(.unrecoverableError):
                readProblem = scanningHandler.isFromAnotherExport ? .anotherExport : .notAnExport
            case .continueScanning(.success), .continueScanning(.ignore):
                break
            case let .endScanning(.dataRetrieved(export)):
                readProblem = nil
                await showReview(of: export)
                return
            }
        }
    }

    /// Shows the accounts in `export`, to choose from.
    public func showReview(of export: GoogleAuthenticatorExport) async {
        guard review == nil else { return }
        review = await CodeImportReviewViewModel(
            source: .googleAuthenticator,
            codes: export.codes,
            unsupportedAccounts: export.unsupportedAccounts,
            dataModel: dataModel,
            editor: editor,
            defaults: defaults,
        )
    }
}
