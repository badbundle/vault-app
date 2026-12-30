import Foundation
import Testing
import VaultCore

struct WrittenCopyComparisonTests {
    // MARK: - Recovery phrases

    private static let english = "legal winner thank year wave sausage worth useful legal winner thank yellow"

    @Test(arguments: [
        english,
        // However it's laid out.
        "1. legal 2. winner 3. thank 4. year\n5. wave 6. sausage 7. worth 8. useful\n9. legal 10. winner 11. thank 12. yellow",
        "  LEGAL Winner thank\tyear, wave, sausage, worth, useful, legal, winner, thank, yellow ",
        // As a metal backup with room for four letters a word has it.
        "LEGA WINN THAN YEAR WAVE SAUS WORT USEF LEGA WINN THAN YELL",
        "legal winner thank year wave sausa worth usefu legal winner thank yello",
    ])
    func compareWords_sameWords_matches(copy: String) {
        #expect(phrase(Self.english).compareWords(withCopy: copy) == .matches)
    }

    @Test
    func compareWords_oneWrongWord_saysWhich() {
        let copy = "legal winner thank year wave sausage worth useless legal winner thank yellow"

        #expect(phrase(Self.english).compareWords(withCopy: copy) == .differentWords([7]))
    }

    /// Not a word in the list, so not another word that could be meant.
    @Test(arguments: ["yelow", "yello w", "yel", "yellows", "year"])
    func compareWords_misspelledWord_isDifferent(word: String) {
        let copy = "legal winner thank year wave sausage worth useful legal winner thank " + word

        #expect(phrase(Self.english).compareWords(withCopy: copy) != .matches)
    }

    @Test
    func compareWords_twoWordsSwapped_saysBoth() {
        let copy = "legal thank winner year wave sausage worth useful legal winner thank yellow"

        #expect(phrase(Self.english).compareWords(withCopy: copy) == .differentWords([1, 2]))
    }

    @Test
    func compareWords_missingWord_saysHowManyAndUpToWhere() {
        let copy = "legal winner thank year sausage worth useful legal winner thank yellow"

        #expect(phrase(Self.english).compareWords(withCopy: copy)
            == .differentWordCount(copy: 11, original: 12, matching: 4))
    }

    @Test
    func compareWords_extraOrNoWords() {
        #expect(phrase(Self.english).compareWords(withCopy: Self.english + " yellow")
            == .differentWordCount(copy: 13, original: 12, matching: 12))
        #expect(phrase(Self.english).compareWords(withCopy: "")
            == .differentWordCount(copy: 0, original: 12, matching: 0))
    }

    /// A shorter word that's in the list itself is that word, and not the start of another.
    @Test
    func compareWords_wordThatStartsAnother_isDifferent() {
        // "real" and "reason", then "act" and "action", are all in the list.
        let stored =
            phrase("action abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon real")

        #expect(stored.compareWords(
            withCopy: "act abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon real",
        ) == .differentWords([0]))
        // Too short to tell the word by, and it's in the list for others.
        #expect(stored.compareWords(
            withCopy: "acti abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon rea",
        ) == .differentWords([11]))
    }

    /// Spanish and French ignore accents, as their wordlists say to, and however they're encoded.
    @Test
    func compareWords_accentsThatDontMatter_match() {
        let words = "ábaco abdomen abeja abierto abogado abono aborto abrazo abrir abuelo abuso acabar"

        for copy in [
            "abaco abdomen abeja abierto abogado abono aborto abrazo abrir abuelo abuso acabar",
            words.decomposedStringWithCanonicalMapping,
            words.uppercased(),
        ] {
            #expect(phrase(words).compareWords(withCopy: copy) == .matches)
        }
    }

    /// In Japanese a voicing mark makes another word.
    @Test
    func compareWords_marksThatMatter_areDifferent() throws {
        let list = try #require(RecoveryPhraseWordlist.named(.bip39(.japanese)))
        let word = try #require(list.words.first { $0.contains("が") })
        let words = Array(repeating: word, count: 12)
        let stored = RecoveryPhrase(title: "", words: words, standard: .bip39, passphrase: "")

        #expect(stored.compareWords(withCopy: words.joined(separator: "\u{3000}")) == .matches)
        #expect(stored.compareWords(withCopy: words.joined(separator: " ").replacingOccurrences(of: "が", with: "か"))
            != .matches)
    }

    /// Monero tells a word by its first three letters.
    @Test
    func compareWords_monero_goesByTheFirstThreeLetters() throws {
        let list = try #require(RecoveryPhraseWordlist.named(.monero))
        let words = Array(list.words.prefix(25))
        let stored = RecoveryPhrase(title: "", words: words, standard: .monero, passphrase: "")

        #expect(stored.compareWords(withCopy: words.map { String($0.prefix(3)) }.joined(separator: " ")) == .matches)
    }

    /// A word that isn't in the wordlist is kept as it was entered, and compared as that.
    @Test
    func compareWords_wordNotInTheList_hasToBeTheSame() {
        let stored =
            phrase("abandom abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about")

        #expect(stored.compareWords(
            withCopy: "Abandom abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about",
        ) == .matches)
        #expect(stored.compareWords(
            withCopy: "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about",
        ) == .differentWords([0]))
    }

    /// Vault doesn't know how these are spelled, so it can't say that a difference doesn't matter.
    @Test
    func compareWords_otherKind_everyDifferenceCounts() {
        let stored = RecoveryPhrase(title: "", words: ["Alpha", "élan", "gamma"], standard: .other, passphrase: "")

        #expect(stored.compareWords(withCopy: "Alpha élan gamma") == .matches)
        #expect(stored.compareWords(withCopy: "alpha elan gamm") == .differentWords([0, 1, 2]))
    }

    // MARK: - Passphrases

    @Test
    func isPassphrase_hasToBeExactlyTheSame() {
        let stored = RecoveryPhrase(title: "", words: ["a"], standard: .other, passphrase: "Café del Mar ")

        #expect(stored.isPassphrase("Café del Mar "))
        #expect(stored.isPassphrase("Café del Mar ".decomposedStringWithCanonicalMapping))
        for copy in ["Café del Mar", " Café del Mar ", "café del Mar ", "Cafe del Mar ", ""] {
            #expect(!stored.isPassphrase(copy))
        }
    }

    // MARK: - Private keys

    private static let wif = "KwdMAjGmerYanjeui5SHS7JkmpZvVipYvB2LJGU1ZxJwYvP98617"
    private static let hex = "0C28FCA386C7A227600B2FE50B7CAE11EC86D3BF1FBE471BE89827E19D72AA1D"
    private static let nostr = "nsec1vl029mgpspedva04g90vltkh6fvh240zqtv9k0t9af8935ke9laqsnlfe5"

    /// A long key is written over several lines, in groups.
    @Test
    func compareKey_singleLine_ignoresSpacesAndLineBreaks() {
        #expect(key(Self.wif).compare(withCopy: "KwdM AjGm erYa njeu i5SH S7Jk\nmpZv VipY vB2L JGU1 ZxJw YvP9 8617\n")
            == .matches)
    }

    @Test
    func compareKey_singleLine_saysHowMuchIsTheSame() {
        #expect(key(Self.wif).compare(withCopy: "KwdM AjGn erYa njeu i5SH S7Jk mpZv VipY vB2L JGU1 ZxJw YvP9 8617")
            == .differentCharacters(matching: 7))
        #expect(key(Self.wif).compare(withCopy: String(Self.wif.dropLast(2))) == .differentCharacters(matching: 50))
        #expect(key(Self.wif).compare(withCopy: Self.wif + "7") == .differentCharacters(matching: 52))
    }

    /// Capitals matter in a WIF key, but not in hex or an nsec.
    @Test
    func compareKey_capitalsCountOnlyWhereTheyMeanSomething() {
        #expect(key(Self.wif).compare(withCopy: Self.wif.lowercased()) == .differentCharacters(matching: 0))
        #expect(key(Self.hex).compare(withCopy: Self.hex.lowercased()) == .matches)
        #expect(key(Self.nostr).compare(withCopy: Self.nostr.uppercased()) == .matches)
    }

    @Test
    func compareKey_hex_canStartWith0x() {
        #expect(key(Self.hex).compare(withCopy: "0x" + Self.hex.lowercased()) == .matches)
        #expect(key("0x" + Self.hex).compare(withCopy: Self.hex) == .matches)
        // Counted in what was typed.
        #expect(key(Self.hex).compare(withCopy: "0x0C28FCA4") == .differentCharacters(matching: 9))
    }

    private static let block = """
    -----BEGIN OPENSSH PRIVATE KEY-----
    b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
    QyNTUxOQAAACA

    -----END OPENSSH PRIVATE KEY-----
    """

    @Test
    func compareKey_severalLines_ignoresBlankLinesAndSpacesAroundThem() {
        let copy = Self.block.replacingOccurrences(of: "\n\n", with: "\n").replacingOccurrences(
            of: "\n",
            with: " \r\n  ",
        )

        #expect(key(Self.block).compare(withCopy: copy) == .matches)
    }

    @Test
    func compareKey_severalLines_saysHowManyLinesAreTheSame() {
        let wrong = Self.block.replacingOccurrences(of: "QyNTUx", with: "QyNTUX")
        let missing = Self.block.replacingOccurrences(of: "QyNTUxOQAAACA\n", with: "")

        #expect(key(Self.block).compare(withCopy: wrong) == .differentLines(matching: 2))
        #expect(key(Self.block).compare(withCopy: missing) == .differentLines(matching: 2))
        #expect(key(Self.block).compare(withCopy: "") == .differentLines(matching: 0))
        #expect(key(Self.block).compare(withCopy: Self.block + "\nmore") == .differentLines(matching: 4))
    }

    // MARK: - Helpers

    private func phrase(_ words: String) -> RecoveryPhrase {
        RecoveryPhrase(title: "", words: RecoveryPhraseInput.words(in: words), standard: .bip39, passphrase: "")
    }

    private func key(_ key: String) -> PrivateKey {
        PrivateKey(title: "", key: key)
    }
}
