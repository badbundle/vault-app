import AppKit
import SwiftUI
import TestHelpers
import Testing
import VaultFeed
@testable import VaultMac

@MainActor
struct VaultMacWrittenCopyCheckSnapshotTests {
    @Test
    func phrase_nothingTyped() {
        assertSnapshot(of: makeSUT(makePhraseCheck()), as: .macWindow(width: 520, height: 460))
    }

    /// By number, and never by what the words should be.
    @Test(arguments: MacAppearance.allCases)
    func phrase_wordsAreDifferent(appearance: MacAppearance) {
        let check = makePhraseCheck(passphrase: "in the box")
        check.typedCopy = "legal thank winner year wave sausage worth useful legal winner thank yellow"
        check.typedPassphrase = "in the box"
        check.check()

        assertSnapshot(
            of: makeSUT(check),
            as: .macWindow(width: 520, height: 540, appearance: appearance.name),
            named: appearance.rawValue,
        )
    }

    @Test
    func key_matches() {
        let key = "KwdMAjGmerYanjeui5SHS7JkmpZvVipYvB2LJGU1ZxJwYvP98617"
        let check = WrittenCopyCheckViewModel(original: .privateKey(PrivateKey(title: "", key: key)))
        check.typedCopy = "KwdM AjGm erYa njeu i5SH S7Jk mpZv VipY vB2L JGU1 ZxJw YvP9 8617"
        check.check()

        assertSnapshot(of: makeSUT(check), as: .macWindow(width: 520, height: 460))
    }

    private func makeSUT(_ check: WrittenCopyCheckViewModel) -> some View {
        VaultMacWrittenCopyCheckView(viewModel: check, close: {})
    }

    private func makePhraseCheck(passphrase: String = "") -> WrittenCopyCheckViewModel {
        WrittenCopyCheckViewModel(original: .recoveryPhrase(RecoveryPhrase(
            title: "Wallet",
            words: "legal winner thank year wave sausage worth useful legal winner thank yellow"
                .split(separator: " ").map(String.init),
            standard: .bip39,
            passphrase: passphrase,
        )))
    }
}
