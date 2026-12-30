import Foundation
import FoundationExtensions
import VaultCore

/// The codes that came from another app, for the user to look over before any is added: it lists them by site and
/// account, never by key, and adds the ones the user keeps, all in one save.
@MainActor
@Observable
public final class CodeImportReviewViewModel: Identifiable {
    /// Where the codes came from, which only changes what's said about them.
    public enum Source: Equatable, Sendable {
        case googleAuthenticator
        /// Whichever app sent them through the system (Credential Exchange).
        case anotherApp
    }

    public enum State: Equatable, Sendable {
        /// Choosing which accounts to add.
        case reviewing
        case saving
        /// The chosen accounts have been added.
        case done
    }

    /// An account that can be added.
    public struct Account: Identifiable, Equatable, Sendable {
        /// A type of its own, not a bare number: the accounts are listed next to the ones that can't be added, and a
        /// `Form` on the Mac draws its rows in the wrong section if two lists in it share an ID.
        public struct ID: Hashable, Sendable {
            /// Its place in the import.
            public let index: Int
        }

        public let id: ID
        public let code: OTPAuthCode
        /// Whether the feed already shows a code with the same key. Never whether a hidden code has it, as that would
        /// say the hidden code is there (MANIFESTO C5).
        public let isInFeed: Bool
        public var isSelected: Bool
    }

    public let source: Source
    public private(set) var state = State.reviewing
    public var accounts: [Account]
    public let unsupportedAccounts: [UnsupportedCodeAccount]
    /// How many things that aren't codes came with them, such as passwords. They're never kept.
    public let leftOutCount: Int
    /// Whether adding the accounts failed, which leaves the vault as it was.
    public private(set) var didFailToSave = false

    private let editor: any OTPCodeDetailEditor
    private let defaults: NewItemDefaults

    /// Shows `codes`. All are chosen but the ones the feed already has.
    ///
    /// - Parameter defaults: What each code starts with, as any new code does.
    public init(
        source: Source,
        codes: [OTPAuthCode],
        unsupportedAccounts: [UnsupportedCodeAccount] = [],
        leftOutCount: Int = 0,
        dataModel: VaultDataModel,
        editor: any OTPCodeDetailEditor,
        defaults: NewItemDefaults,
    ) async {
        // If they can't be read, nothing's pointed out, and the user can still choose.
        let codesInFeed = await Set(((try? dataModel.codesInFeed()) ?? []).map(CodeKey.init))
        self.source = source
        accounts = codes.enumerated().map { index, code in
            let isInFeed = codesInFeed.contains(CodeKey(code))
            return Account(id: .init(index: index), code: code, isInFeed: isInFeed, isSelected: !isInFeed)
        }
        self.unsupportedAccounts = unsupportedAccounts
        self.leftOutCount = leftOutCount
        self.editor = editor
        self.defaults = defaults
    }

    public var selectedCount: Int {
        accounts.count(where: \.isSelected)
    }

    public var canAdd: Bool {
        state == .reviewing && selectedCount > 0
    }

    /// Adds the chosen accounts in one save: all of them, or none if it fails.
    public func addSelectedAccounts() async {
        guard canAdd else { return }
        state = .saving
        didFailToSave = false
        do {
            try await editor.createCodes(initialEdits: accounts.filter(\.isSelected).map { account in
                .new(hydratedFromCode: account.code, defaults: defaults)
            })
            state = .done
        } catch {
            didFailToSave = true
            state = .reviewing
        }
    }

    /// What makes two codes the same: they give the same digits. Not their names, which can be changed, nor how far a
    /// counter has got.
    private struct CodeKey: Hashable {
        var secret: Data
        var algorithm: OTPAuthAlgorithm
        var digits: OTPAuthDigits
        var kind: OTPAuthType.Kind
        var period: UInt64?

        init(_ code: OTPAuthCode) {
            secret = code.data.secret.data
            algorithm = code.data.algorithm
            digits = code.data.digits
            kind = code.type.kind
            period = switch code.type {
            case let .totp(period): period
            case .hotp: nil
            }
        }
    }
}
