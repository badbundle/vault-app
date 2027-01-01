import CryptoKit
import Foundation
import Testing
@testable import VaultCore

struct SuggestedPasswordTests {
    // MARK: - Word list

    /// Pins the bundled file to EFF's words, as documented on `SuggestedPassword`.
    @Test
    func bundledFile_matchesPinnedHash() throws {
        let url = try #require(SuggestedPassword.wordlistFileURL)
        let data = try Data(contentsOf: url)

        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #expect(hash == "6d557f0693958fb5e650b68b5bee585eb82cf4da32965505c789e924743bc522")
    }

    /// Every word but EFF's four with a hyphen in them, each once.
    @Test
    func wordlist_hasEveryWordWithoutAHyphenOnce() throws {
        let words = try #require(SuggestedPassword.wordlist)

        #expect(words.count == 7772)
        #expect(Set(words).count == 7772)
        #expect(words.allSatisfy { word in word.allSatisfy { ("a" ... "z").contains($0) } })
    }

    // MARK: - Suggesting

    @Test
    func random_joinsSixWordsFromTheListWithHyphens() throws {
        let words = try Set(#require(SuggestedPassword.wordlist))

        for _ in 0 ..< 100 {
            let suggestion = try #require(SuggestedPassword.random())

            #expect(suggestion.words.count == 6)
            #expect(suggestion.words.allSatisfy(words.contains))
            #expect(suggestion.password.split(separator: "-").map(String.init) == suggestion.words)
        }
    }

    /// The words come from the source of randomness it's given, and nothing else.
    @Test
    func random_isDecidedByTheRandomSource() {
        var first = SeededGenerator(seed: 1)
        var same = SeededGenerator(seed: 1)
        var other = SeededGenerator(seed: 2)

        let suggestion = SuggestedPassword.random(using: &first)

        #expect(suggestion != nil)
        #expect(SuggestedPassword.random(using: &same) == suggestion)
        #expect(SuggestedPassword.random(using: &other) != suggestion)
        #expect(SuggestedPassword.random(using: &first) != suggestion, "The next one is another")
    }

    /// Each word is chosen on its own, so the same word can come up twice: refusing it would make a password a little
    /// easier to guess.
    @Test
    func random_canRepeatAWord() {
        var generator = ConstantGenerator()

        let suggestion = SuggestedPassword.random(using: &generator)

        #expect(suggestion.map { Set($0.words).count } == 1)
    }

    /// Every word is as likely as any other. Picks 100 for each word on average and checks the spread with a
    /// chi-squared test, which a list index taken with a plain remainder of a small random number would fail. The
    /// generator is seeded, so it can't fail by chance.
    @Test
    func random_choosesEveryWordEvenly() throws {
        let words = try #require(SuggestedPassword.wordlist)
        var generator = SeededGenerator(seed: 176)
        var counts = [String: Int]()
        let suggestions = words.count * 100 / SuggestedPassword.wordCount

        for _ in 0 ..< suggestions {
            for word in try #require(SuggestedPassword.random(using: &generator)).words {
                counts[word, default: 0] += 1
            }
        }

        let expected = Double(suggestions * SuggestedPassword.wordCount) / Double(words.count)
        let chiSquared = words.reduce(0.0) { sum, word in
            let difference = Double(counts[word, default: 0]) - expected
            return sum + difference * difference / expected
        }
        let degreesOfFreedom = Double(words.count - 1)
        // Five standard deviations either side of what an even choice gives.
        #expect(abs(chiSquared - degreesOfFreedom) < 5 * (2 * degreesOfFreedom).squareRoot())
    }

    /// About 77 bits: what Help and the security model say.
    @Test
    func strength_isAtLeast77Bits() throws {
        let words = try #require(SuggestedPassword.wordlist)

        #expect(Double(SuggestedPassword.wordCount) * log2(Double(words.count)) > 77)
    }
}

// MARK: - Helpers

/// SplitMix64, for the same numbers every time.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The same number every time.
private struct ConstantGenerator: RandomNumberGenerator {
    mutating func next() -> UInt64 {
        0x0123_4567_89AB_CDEF
    }
}
