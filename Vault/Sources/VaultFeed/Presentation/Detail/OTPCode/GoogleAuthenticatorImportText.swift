import Foundation
import FoundationExtensions

// What both apps say while scanning an export from Google Authenticator.

extension GoogleAuthenticatorImportViewModel.ReadProblem {
    public var explanation: String {
        switch self {
        case .noQRCode: "There's no QR code in that image."
        case .notAnExport: "That QR code isn't from Google Authenticator's Export accounts."
        case .anotherExport:
            "That code is from a different export. Scan the rest of this one, or cancel and start again."
        }
    }
}

extension GoogleAuthenticatorExportScanningHandler.Progress {
    /// Which codes are left, counted from one as Google Authenticator does: "code 2 and code 3".
    public var remainingDescription: String {
        remainingIndexes.sorted().map { "code \($0 + 1)" }.formatted(.list(type: .and))
    }
}
