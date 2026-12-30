import Foundation
import FoundationExtensions

/// How a copy the user wrote down differs from what Vault has, if it does.
public enum WrittenCopyComparison: Equatable, Sendable {
    case matches
    /// It has as many words as the phrase, but these are different, by their position from 0.
    case differentWords([Int])
    /// It has more words than the phrase, or fewer. The first `matching` of them are the same.
    case differentWordCount(copy: Int, original: Int, matching: Int)
    /// A key of one line, whose copy is only the same for this many of its characters, not counting spaces.
    case differentCharacters(matching: Int)
    /// A key of several lines, whose copy is only the same for this many lines, not counting blank ones.
    case differentLines(matching: Int)
}

// MARK: - Recovery phrases

extension RecoveryPhrase {
    /// Compares the words of a written copy with this phrase's.
    ///
    /// The words are compared as the phrase's standard spells them, so what doesn't change the phrase isn't reported:
    /// capitals, accents in the wordlists that ignore them, and a word cut down to its first letters where those are
    /// enough to tell which word it is, as many metal backups do. Vault doesn't know how the words of a phrase of
    /// another kind are spelled, so there every difference counts.
    public func compareWords(withCopy text: String) -> WrittenCopyComparison {
        let copy = RecoveryPhraseInput.words(in: text)
        let wordlists = standard.wordlistIDs.compactMap(RecoveryPhraseWordlist.named)
        let matches = zip(words, copy).map { isSameWord($0, copy: $1, wordlists: wordlists) }
        guard copy.count == words.count else {
            let matching = matches.firstIndex(of: false) ?? matches.count
            return .differentWordCount(copy: copy.count, original: words.count, matching: matching)
        }
        let different = matches.indices.filter { !matches[$0] }
        return different.isEmpty ? .matches : .differentWords(different)
    }

    /// Whether `copy` is this phrase's passphrase, exactly: any change to it, even a space, is a different wallet.
    public func isPassphrase(_ copy: String) -> Bool {
        // As text, so it's the same however its accents are encoded, which depends on the keyboard.
        copy == passphrase
    }

    private func isSameWord(_ word: String, copy: String, wordlists: [RecoveryPhraseWordlist]) -> Bool {
        guard standard.isValidated else { return word == copy }
        // A word that's in more than one language's list is in the same place in each only by chance, so it's enough
        // for one of them to say it's the same word.
        return wordlists.contains { $0.isSameWord(word, abbreviated: copy) }
            // A word that's in none of the lists was kept as it was entered.
            || RecoveryPhraseWordlist.lookupKey(for: word, foldingDiacritics: false)
            == RecoveryPhraseWordlist.lookupKey(for: copy, foldingDiacritics: false)
    }
}

extension RecoveryPhraseWordlist {
    /// The fewest letters that a word can be cut down to in a written copy.
    private static let shortestAbbreviation = 4

    /// Whether `copy` is `word`, or its first four letters or more where no other word in the list starts with them.
    /// Every word in the Latin script lists can be told by its first four.
    fileprivate func isSameWord(_ word: String, abbreviated copy: String) -> Bool {
        guard let index = index(of: word) else { return false }
        if let copyIndex = self.index(of: copy) {
            return copyIndex == index
        }
        guard id.foldsDiacritics, copy.count >= Self.shortestAbbreviation else { return false }
        return completions(forPrefix: copy, limit: 2) == [words[index]]
    }
}

// MARK: - Private keys

extension PrivateKey {
    /// Compares a written copy of the key with this one.
    ///
    /// Spaces and line breaks in a key of one line don't count, as it has to be written over several. Capitals count,
    /// except in the formats that ignore them: hex and Nostr's.
    public func compare(withCopy text: String) -> WrittenCopyComparison {
        let original = Self.lines(of: key)
        guard original.count > 1 else {
            return Self.compare(
                Self.characters(of: key),
                copy: Self.characters(of: text),
                kind: PrivateKeyValidator.validate(key).format?.kind,
            )
        }
        let copy = Self.lines(of: text)
        guard copy != original else { return .matches }
        return .differentLines(matching: zip(original, copy).prefix { $0 == $1 }.count)
    }

    /// The key's lines without the spaces around them, which don't mean anything, or the blank ones.
    private static func lines(of text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter(\.isNotEmpty)
    }

    private static func characters(of text: String) -> [Character] {
        text.filter { !$0.isWhitespace }.map(\.self)
    }

    private static func compare(
        _ original: [Character],
        copy: [Character],
        kind: PrivateKeyKind?,
    ) -> WrittenCopyComparison {
        // The `0x` a hex key can start with means nothing, so either can have it.
        let digits = kind == .hex ? original.withoutHexPrefix : original
        let copiedDigits = kind == .hex ? copy.withoutHexPrefix : copy
        let ignoresCase = kind == .hex || kind == .nostr
        let matching = zip(digits, copiedDigits)
            .prefix { $0 == $1 || (ignoresCase && $0.lowercased() == $1.lowercased()) }
            .count
        guard matching < max(digits.count, copiedDigits.count) else { return .matches }
        // Counted in the copy, as that's what the user is looking at.
        return .differentCharacters(matching: copy.count - copiedDigits.count + matching)
    }
}

extension [Character] {
    fileprivate var withoutHexPrefix: [Character] {
        starts(with: ["0", "x"]) || starts(with: ["0", "X"]) ? Array(dropFirst(2)) : self
    }
}
