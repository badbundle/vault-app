import AuthenticationServices
import Foundation

/// Something that another app or a web page opened Vault for. None of them changes anything until the user says so.
public enum ExternalRequest: Equatable, Sendable {
    /// A site's setup link, to fill in a new code (G119).
    case setupLink(SetupLink)
    /// Codes sent from another app through the system (Credential Exchange), to choose from (G120). It only has the
    /// token that the system swaps for them.
    case importCodes(token: UUID)

    /// Reads a link that was opened in Vault. `nil` if it isn't one of these.
    public init?(url: URL) {
        guard let link = SetupLink(url: url) else { return nil }
        self = .setupLink(link)
    }

    /// Reads an activity that Vault was opened to continue. `nil` if it isn't one of these.
    public init?(activity: NSUserActivity) {
        guard
            activity.activityType == ASCredentialExchangeActivity,
            let token = activity.userInfo?[ASCredentialImportToken] as? UUID
        else { return nil }
        self = .importCodes(token: token)
    }

    /// What a request leads to.
    public enum Outcome: Equatable, Sendable {
        /// A new code, filled in, for the user to check and save.
        case newCode(OTPAuthCode)
        /// The codes another app sent, for the user to choose from.
        case importCodes(token: UUID)
        /// Nothing but a word about it, as an item is being edited or made.
        case ignored
        /// Nothing but a word about it, as it's a link that's no use.
        case unusableLink
    }

    /// What the request leads to. It never takes the place of an item that's being edited or made.
    public func outcome(isEditingItem: Bool) -> Outcome {
        guard !isEditingItem else { return .ignored }
        return switch self {
        case let .setupLink(.code(code)): .newCode(code)
        case .setupLink(.unusable): .unusableLink
        case let .importCodes(token): .importCodes(token: token)
        }
    }
}

// MARK: - Wording

extension ExternalRequest {
    /// Shown when something is opened while an item is being edited, which it never replaces.
    public static let ignoredTitle = "Finish Editing First"

    public var ignoredMessage: String {
        switch self {
        case .setupLink:
            "A site's setup link was opened, but an item is being edited. Save or cancel it, then open the link again."
        case .importCodes:
            "Another app sent codes to Vault, but an item is being edited. Save or cancel it, then export them again."
        }
    }
}
