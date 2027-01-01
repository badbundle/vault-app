import Foundation

/// A password Vault suggests, for the user to write down: six words chosen at random, with a hyphen between each.
///
/// Six words from a list of 7,772 is about 77 bits, so guessing one is out of reach even without the slow key
/// derivation Vault puts every password through. It meets the rules for an App Lock Password and a backup password.
///
/// It's shown once and never kept: nothing records that a password was suggested, or which.
///
/// ## Provenance
///
/// The words are EFF's long word list for passphrases, which leaves out words that are rude, hard to spell or easy to
/// mistake for one another (https://www.eff.org/dice). `eff-large.txt` is the second column of
/// https://www.eff.org/files/2016/07/18/eff_large_wordlist.txt, one word per line, without the dice rolls beside them.
/// `SuggestedPasswordTests` pins its SHA-256 so it can't change unnoticed.
///
/// Four of its 7,776 words have a hyphen in them ("drop-down", "felt-tip", "t-shirt" and "yo-yo"), which would look
/// like two words here, so they're never chosen.
///
/// It isn't one of the recovery phrase lists (`RecoveryPhraseWordlist`): a password made of those words could be
/// mistaken for a wallet's phrase, or typed into one.
///
/// EFF's licence (CC BY 4.0) is listed in the app's third-party libraries.
public struct SuggestedPassword: Equatable, Sendable {
    /// How many words are in every suggestion.
    public static let wordCount = 6
    /// What's typed between the words.
    public static let separator = "-"

    public let words: [String]

    public init(words: [String]) {
        self.words = words
    }

    /// The password itself, as it has to be typed.
    public var password: String {
        words.joined(separator: Self.separator)
    }

    /// A new suggestion, from the system's cryptographically secure random numbers.
    ///
    /// `nil` if the word list couldn't be loaded, so there's never a weaker one instead.
    public static func random() -> SuggestedPassword? {
        var generator = SystemRandomNumberGenerator()
        return random(using: &generator)
    }

    /// A new suggestion, from `generator`.
    ///
    /// Each word is chosen on its own and evenly from the whole list: `randomElement(using:)` draws again rather than
    /// favor the words a plain remainder would.
    static func random(using generator: inout some RandomNumberGenerator) -> SuggestedPassword? {
        guard let wordlist else { return nil }
        var words = [String]()
        for _ in 0 ..< wordCount {
            guard let word = wordlist.randomElement(using: &generator) else { return nil }
            words.append(word)
        }
        return SuggestedPassword(words: words)
    }
}

// MARK: - Word list

extension SuggestedPassword {
    /// The words chosen from, read from disk once, when they're first needed. `nil` if they couldn't be loaded.
    static let wordlist = loadWordlist()

    static var wordlistFileURL: URL? {
        Bundle.module.url(forResource: "eff-large", withExtension: "txt", subdirectory: "Wordlists")
    }

    private static func loadWordlist() -> [String]? {
        guard let wordlistFileURL, let contents = try? String(contentsOf: wordlistFileURL, encoding: .utf8) else {
            return nil
        }
        let words = contents.split(separator: "\n").map(String.init)
        // A list that's been cut short would make weaker passwords.
        guard words.count == 7776 else { return nil }
        return words.filter { !$0.contains(separator) }
    }
}
