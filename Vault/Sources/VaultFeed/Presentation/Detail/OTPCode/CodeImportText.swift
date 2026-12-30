import Foundation
import FoundationExtensions
import VaultCore

// What both apps say about codes that came from another app. A key is never part of it.

extension CodeImportReviewViewModel.Account {
    /// The site, or the account if it has no site.
    public var title: String {
        CodeImportText.title(issuer: code.data.issuer, accountName: code.data.accountName)
    }

    /// The account, unless it's the title, and whether the feed has the code already.
    public var subtitle: String? {
        let name = CodeImportText.subtitle(issuer: code.data.issuer, accountName: code.data.accountName)
        let parts = [name, isInFeed ? "Already in Vault" : nil].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension UnsupportedCodeAccount {
    public var title: String {
        CodeImportText.title(issuer: issuer, accountName: accountName)
    }

    /// The account, unless it's the title, and why it can't be added.
    public var subtitle: String {
        let name = CodeImportText.subtitle(issuer: issuer, accountName: accountName)
        return [name, reason.explanation].compactMap(\.self).joined(separator: " · ")
    }
}

extension UnsupportedCodeAccount.Reason {
    /// Why the account can't be added, for the user.
    public var explanation: String {
        switch self {
        case .noKey: "It has no key."
        case .algorithm: "It uses a kind of code Vault doesn't support."
        case .digits: "Vault doesn't know how many digits its codes have."
        case .type: "It isn't time-based or counter-based."
        case .counter: "Its counter isn't valid."
        case .period: "The time between its codes isn't valid."
        }
    }
}

extension CodeImportReviewViewModel {
    /// Shown under the codes to choose from.
    public var checkFirstMessage: String {
        switch source {
        case .googleAuthenticator:
            "Check that Vault's codes work before you delete anything from Google Authenticator."
        case .anotherApp:
            "Check that Vault's codes work before you delete anything from the other app."
        }
    }

    /// Shown under the accounts Vault can't add.
    public var keepUsingMessage: String {
        switch source {
        case .googleAuthenticator: "Keep using these in Google Authenticator."
        case .anotherApp: "Keep using these in the other app."
        }
    }

    /// Shown if there's nothing to add at all.
    public var emptyMessage: String {
        switch source {
        case .googleAuthenticator: "This export has no accounts in it."
        case .anotherApp: "The other app didn't send any codes."
        }
    }

    /// How many things that aren't codes were left out, if any were.
    public var leftOutMessage: String? {
        switch leftOutCount {
        case 0: nil
        case 1: "1 other thing was left out. Vault only imports codes, never passwords or passkeys."
        default: "\(leftOutCount) other things were left out. Vault only imports codes, never passwords or passkeys."
        }
    }
}

private enum CodeImportText {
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
