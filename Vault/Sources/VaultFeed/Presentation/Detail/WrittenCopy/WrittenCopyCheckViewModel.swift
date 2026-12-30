import Foundation
import FoundationExtensions
import VaultCore

/// Checks a copy the user wrote down, on paper or metal, against an open recovery phrase or private key.
///
/// The user types what their copy says, without seeing the item's own words, and Vault says where it's different. That
/// gives nothing away: whoever has the item open could reveal it. What's typed is kept only while the check is open,
/// and nothing records that there was a check, or its result.
@MainActor
@Observable
public final class WrittenCopyCheckViewModel: Identifiable {
    public enum Original: Sendable {
        case recoveryPhrase(RecoveryPhrase)
        case privateKey(PrivateKey)
    }

    /// What the check found, to tell the user.
    public struct Result: Equatable, Sendable {
        public var isMatch: Bool
        public var title: String
        public var detail: String
    }

    /// The words, or the key, as the user's copy has them.
    public var typedCopy = "" {
        didSet {
            if typedCopy != oldValue {
                clearResults()
            }
        }
    }

    /// The passphrase, as the user's copy has it.
    public var typedPassphrase = "" {
        didSet {
            if typedPassphrase != oldValue {
                clearResults()
            }
        }
    }

    /// For the words or the key, once they've been checked, until something else is typed.
    public private(set) var result: Result?
    /// For the passphrase, if one was typed.
    public private(set) var passphraseResult: Result?
    /// Counts the checks, so each one is a change the UI sees, even with the same result as the last.
    public private(set) var checkCount = 0

    private let original: Original

    public init(original: Original) {
        self.original = original
    }

    public var isRecoveryPhrase: Bool {
        if case .recoveryPhrase = original {
            true
        } else {
            false
        }
    }

    /// Whether the phrase has a passphrase to check too.
    public var hasPassphrase: Bool {
        if case let .recoveryPhrase(phrase) = original {
            phrase.passphrase.isNotEmpty
        } else {
            false
        }
    }

    /// Whether everything that could be in the phrase is ASCII, so the keyboard can be too.
    public var isASCIIOnly: Bool {
        switch original {
        case let .recoveryPhrase(phrase): phrase.standard == .slip39 || phrase.standard == .monero
        case .privateKey: true
        }
    }

    public var canCheck: Bool {
        typedCopy.isNotBlank || (hasPassphrase && typedPassphrase.isNotEmpty)
    }

    /// How many words have been typed, to compare with the number the phrase has.
    public var progress: String? {
        guard case let .recoveryPhrase(phrase) = original else { return nil }
        return "\(RecoveryPhraseInput.words(in: typedCopy).count) of \(phrase.words.count) words"
    }

    public func check() {
        guard canCheck else { return }
        clearResults()
        switch original {
        case let .recoveryPhrase(phrase):
            if typedCopy.isNotBlank {
                result = Self.wordsResult(
                    phrase.compareWords(withCopy: typedCopy),
                    isKnownKind: phrase.standard != .other,
                )
            }
            if hasPassphrase, typedPassphrase.isNotEmpty {
                passphraseResult = Self.passphraseResult(isMatch: phrase.isPassphrase(typedPassphrase))
            }
        case let .privateKey(key):
            result = Self.keyResult(key.compare(withCopy: typedCopy))
        }
        checkCount += 1
    }

    /// Forgets what was typed, and what it showed: the check closed, or the item locked.
    public func clear() {
        typedCopy = ""
        typedPassphrase = ""
        clearResults()
    }

    private func clearResults() {
        result = nil
        passphraseResult = nil
    }
}

// MARK: - Wording

extension WrittenCopyCheckViewModel {
    /// The most words that are listed one by one.
    private static let maximumListedWords = 6

    private static func wordsResult(_ comparison: WrittenCopyComparison, isKnownKind: Bool) -> Result {
        switch comparison {
        case .matches:
            return Result(isMatch: true, title: "Your copy matches", detail: "Every word is the same as in Vault.")
        case let .differentWords(positions):
            let numbers = positions.map { ($0 + 1).formatted() }
            let title = switch positions.count {
            case 1: "Word \(numbers[0]) is different"
            case ...maximumListedWords: "Words \(numbers.formatted(.list(type: .and))) are different"
            default: "\(positions.count) words are different"
            }
            // Vault can't tell which differences matter in a phrase it doesn't know the words of.
            let detail = isKnownKind
                ? "Look at your copy again, in case it was mistyped here. If it's wrong, correct it."
                : "Look at your copy again, in case it was mistyped here. Capitals and accents count, as Vault doesn't know this kind of phrase."
            return Result(isMatch: false, title: title, detail: detail)
        case let .differentWordCount(copy, original, matching):
            let sameUpTo = matching == 0
                ? "The first word is different."
                : "It's the same up to word \(matching.formatted())."
            return Result(
                isMatch: false,
                title: "Your copy has \(copy.formatted()) \(copy == 1 ? "word" : "words"), not \(original.formatted())",
                detail: "\(sameUpTo) Look for a word that's missing, or there twice.",
            )
        case .differentCharacters, .differentLines:
            return Result(isMatch: false, title: "Your copy is different", detail: "")
        }
    }

    private static func passphraseResult(isMatch: Bool) -> Result {
        isMatch
            ? Result(isMatch: true, title: "The passphrase matches", detail: "It's exactly the same as in Vault.")
            : Result(
                isMatch: false,
                title: "The passphrase is different",
                detail: "Capitals and spaces count, even a space at the start or the end.",
            )
    }

    private static func keyResult(_ comparison: WrittenCopyComparison) -> Result {
        let detail = switch comparison {
        case .matches:
            "The key is the same as in Vault."
        case .differentCharacters(matching: 0):
            "The first character is different."
        case let .differentCharacters(matching):
            "It's the same for the first \(matching.formatted()) characters, not counting spaces."
        case let .differentLines(matching):
            "Line \((matching + 1).formatted()) is the first that's different, not counting blank lines."
        case .differentWords, .differentWordCount:
            ""
        }
        let isMatch = comparison == .matches
        return Result(isMatch: isMatch, title: isMatch ? "Your copy matches" : "Your copy is different", detail: detail)
    }
}
