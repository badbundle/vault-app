import Foundation
import FoundationExtensions
import VaultCore

// What both apps say about an import from Google Authenticator. A key is never part of it.

extension GoogleAuthenticatorImportViewModel.Account {
    /// The site, or the account if it has no site.
    public var title: String {
        GoogleAuthenticatorImportText.title(issuer: code.data.issuer, accountName: code.data.accountName)
    }

    /// The account, unless it's the title, and whether the feed has the code already.
    public var subtitle: String? {
        let name = GoogleAuthenticatorImportText.subtitle(issuer: code.data.issuer, accountName: code.data.accountName)
        let parts = [name, isInFeed ? "Already in Vault" : nil].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension GoogleAuthenticatorExportPart.UnsupportedAccount {
    public var title: String {
        GoogleAuthenticatorImportText.title(issuer: issuer, accountName: accountName)
    }

    /// The account, unless it's the title, and why it can't be added.
    public var subtitle: String {
        let name = GoogleAuthenticatorImportText.subtitle(issuer: issuer, accountName: accountName)
        return [name, reason.explanation].compactMap(\.self).joined(separator: " · ")
    }
}

extension GoogleAuthenticatorExportPart.UnsupportedAccount.Reason {
    /// Why the account can't be added, for the user.
    public var explanation: String {
        switch self {
        case .noKey: "It has no key."
        case .algorithm: "It uses a kind of code Vault doesn't support."
        case .digits: "Vault doesn't know how many digits its codes have."
        case .type: "It isn't time-based or counter-based."
        case .counter: "Its counter isn't valid."
        }
    }
}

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

private enum GoogleAuthenticatorImportText {
    static func title(issuer: String, accountName: String) -> String {
        if issuer.isNotBlank {
            return issuer
        }
        return accountName.isNotBlank ? accountName : "Unnamed"
    }

    static func subtitle(issuer: String, accountName: String) -> String? {
        issuer.isNotBlank && accountName.isNotBlank ? accountName : nil
    }
}
