import Foundation
import Testing
import VaultCore
import VaultFeed

@MainActor
struct WrittenCopyCheckViewModelTests {
    @Test
    func init_hasNothingTypedOrFound() {
        let sut = makeSUT()

        #expect(sut.typedCopy == "")
        #expect(sut.typedPassphrase == "")
        #expect(sut.result == nil)
        #expect(sut.passphraseResult == nil)
        #expect(sut.canCheck == false)
    }

    @Test
    func check_sameWords_saysTheyMatch() throws {
        let sut = makeSUT()
        sut.typedCopy = Self.words

        sut.check()

        let result = try #require(sut.result)
        #expect(result.isMatch)
        #expect(result.title == "Your copy matches")
        #expect(sut.passphraseResult == nil)
        #expect(sut.checkCount == 1)
    }

    /// By number and never by what the word should be, as the user is checking their copy, not reading Vault's.
    @Test
    func check_differentWords_saysWhichByNumberOnly() throws {
        let sut = makeSUT()
        for (typed, title) in [
            ("legal winner thank year wave sausage worth useless legal winner thank yellow", "Word 8 is different"),
            (
                "legal thank winner year wave sausage worth useful legal winner thank yellow",
                "Words 2 and 3 are different",
            ),
            (Array(repeating: "zoo", count: 12).joined(separator: " "), "12 words are different"),
            ("legal winner thank year wave sausage worth", "Your copy has 7 words, not 12"),
            ("legal", "Your copy has 1 word, not 12"),
        ] {
            sut.typedCopy = typed
            sut.check()

            let result = try #require(sut.result)
            #expect(!result.isMatch)
            #expect(result.title == title)
            for word in ["useful", "winner", "yellow", "sausage"] {
                #expect(!result.title.contains(word))
                #expect(!result.detail.contains(word))
            }
        }
    }

    @Test
    func check_passphrase_isCheckedApartFromTheWords() throws {
        let sut = makeSUT(passphrase: "in the box ")
        #expect(sut.hasPassphrase)
        sut.typedPassphrase = "in the box"

        // Either can be checked without the other.
        #expect(sut.canCheck)
        sut.check()
        #expect(sut.result == nil)
        #expect(try #require(sut.passphraseResult).isMatch == false)

        sut.typedCopy = Self.words
        sut.typedPassphrase = "in the box "
        sut.check()
        #expect(try #require(sut.result).isMatch)
        #expect(try #require(sut.passphraseResult).isMatch)
    }

    /// Nothing says that there's a passphrase but the field for it, and nothing says whether one is missing.
    @Test
    func check_noPassphraseToCheck_hasNoResultForOne() {
        let sut = makeSUT()
        sut.typedPassphrase = "anything"

        #expect(sut.hasPassphrase == false)
        #expect(sut.canCheck == false)
        sut.typedCopy = Self.words
        sut.check()

        #expect(sut.passphraseResult == nil)
    }

    @Test
    func typing_afterACheck_clearsWhatItFound() {
        let sut = makeSUT(passphrase: "secret")
        sut.typedCopy = Self.words
        sut.typedPassphrase = "secret"
        sut.check()

        sut.typedCopy += " more"

        #expect(sut.result == nil)
        #expect(sut.passphraseResult == nil)
    }

    @Test
    func clear_forgetsWhatWasTypedAndFound() {
        let sut = makeSUT(passphrase: "secret")
        sut.typedCopy = Self.words
        sut.typedPassphrase = "secret"
        sut.check()

        sut.clear()

        #expect(sut.typedCopy == "")
        #expect(sut.typedPassphrase == "")
        #expect(sut.result == nil)
        #expect(sut.passphraseResult == nil)
    }

    @Test
    func progress_countsTheWordsTyped() {
        let sut = makeSUT()
        #expect(sut.progress == "0 of 12 words")

        sut.typedCopy = "1. legal 2. winner 3. th"

        #expect(sut.progress == "3 of 12 words")
    }

    @Test
    func check_privateKey_saysWhereItsDifferent() throws {
        let sut = WrittenCopyCheckViewModel(original: .privateKey(PrivateKey(
            title: "",
            key: "KwdMAjGmerYanjeui5SHS7JkmpZvVipYvB2LJGU1ZxJwYvP98617",
        )))
        #expect(sut.progress == nil)
        #expect(sut.hasPassphrase == false)

        for (typed, detail) in [
            ("KwdM AjGn", "It's the same for the first 7 characters, not counting spaces."),
            ("LwdM", "The first character is different."),
        ] {
            sut.typedCopy = typed
            sut.check()
            #expect(try #require(sut.result).title == "Your copy is different")
            #expect(sut.result?.detail == detail)
        }

        sut.typedCopy = "KwdM AjGm erYa njeu i5SH S7Jk mpZv VipY vB2L JGU1 ZxJw YvP9 8617"
        sut.check()
        #expect(try #require(sut.result).isMatch)
    }

    @Test
    func check_privateKeyOfSeveralLines_saysWhichLine() {
        let sut = WrittenCopyCheckViewModel(original: .privateKey(PrivateKey(title: "", key: "one\ntwo\n\nthree")))
        sut.typedCopy = "one\ntwo\nthere"

        sut.check()

        #expect(sut.result?.detail == "Line 3 is the first that's different, not counting blank lines.")
    }

    // MARK: - Helpers

    private static let words = "legal winner thank year wave sausage worth useful legal winner thank yellow"

    private func makeSUT(passphrase: String = "") -> WrittenCopyCheckViewModel {
        WrittenCopyCheckViewModel(original: .recoveryPhrase(RecoveryPhrase(
            title: "Wallet",
            words: RecoveryPhraseInput.words(in: Self.words),
            standard: .bip39,
            passphrase: passphrase,
        )))
    }
}
