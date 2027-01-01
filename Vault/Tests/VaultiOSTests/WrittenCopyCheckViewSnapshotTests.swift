import Foundation
import SwiftUI
import TestHelpers
import Testing
import VaultFeed
@testable import VaultiOS

/// Checking a written copy never shows any of the item, and is covered as the item's page is.
@MainActor
final class WrittenCopyCheckViewSnapshotTests {
    @Test
    func phrase_nothingTyped() {
        snapshotScenarios(check: makePhraseCheck(), dynamicTypeSizes: [.medium, .xxLarge])
    }

    @Test
    func phrase_matches() {
        let check = makePhraseCheck()

        snapshotScenarios(check: check) {
            check.typedCopy = Self.words
            check.check()
        }
    }

    /// By number, and never by what the words should be.
    @Test
    func phrase_wordsAreDifferent() {
        let check = makePhraseCheck(passphrase: "in the box")

        snapshotScenarios(check: check, dynamicTypeSizes: [.medium, .xxLarge]) {
            check.typedCopy = "legal thank winner year wave sausage worth useful legal winner thank yellow"
            check.typedPassphrase = "in the box "
            check.check()
        }
    }

    @Test
    func phrase_aWordIsMissing() {
        let check = makePhraseCheck()

        snapshotScenarios(check: check) {
            check.typedCopy = "legal winner thank year wave worth useful legal winner thank yellow"
            check.check()
        }
    }

    @Test
    func key_isDifferent() {
        let check = WrittenCopyCheckViewModel(original: .privateKey(PrivateKey(title: "", key: Self.wifKey)))

        snapshotScenarios(check: check) {
            check.typedCopy = "KwdM AjGm erYa njeu i5SH 57Jk mpZv VipY vB2L JGU1 ZxJw YvP9 8617"
            check.check()
        }
    }

    @Test
    func hiddenWhileInactive() {
        let check = makePhraseCheck()

        snapshotScenarios(check: check, scenePhase: .inactive) {
            check.typedCopy = Self.words
            check.check()
        }
    }

    @Test
    func hiddenWhileCaptured() {
        let check = makePhraseCheck()

        snapshotScenarios(check: check, isSceneCaptured: true) {
            check.typedCopy = Self.words
            check.check()
        }
    }
}

// MARK: - Helpers

extension WrittenCopyCheckViewSnapshotTests {
    private static let words = "legal winner thank year wave sausage worth useful legal winner thank yellow"
    /// The Bitcoin wiki's WIF example, a public test key.
    private static let wifKey = "KwdMAjGmerYanjeui5SHS7JkmpZvVipYvB2LJGU1ZxJwYvP98617"

    private func makePhraseCheck(passphrase: String = "") -> WrittenCopyCheckViewModel {
        WrittenCopyCheckViewModel(original: .recoveryPhrase(RecoveryPhrase(
            title: "Wallet",
            words: Self.words.split(separator: " ").map(String.init),
            standard: .bip39,
            passphrase: passphrase,
        )))
    }

    /// The item the check is open over, unlocked.
    private func makeItem() -> RecoveryPhraseDetailViewModel {
        let item = RecoveryPhraseDetailViewModel(
            mode: .creating,
            dataModel: anyVaultDataModel(),
            editor: RecoveryPhraseDetailEditorMock(),
        )
        item.isLocked = false
        return item
    }

    private func snapshotScenarios(
        check: WrittenCopyCheckViewModel,
        scenePhase: ScenePhase = .active,
        isSceneCaptured: Bool = false,
        dynamicTypeSizes: [DynamicTypeSize] = [.medium],
        testName: String = #function,
        beforeEach: () -> Void = {},
    ) {
        for colorScheme in [ColorScheme.light, .dark] {
            for dynamicTypeSize in dynamicTypeSizes {
                // What was typed is forgotten when the view disappears, which it does after each snapshot.
                beforeEach()
                let view = WrittenCopyCheckView(
                    item: makeItem(),
                    viewModel: check,
                    hiddenNotice: .init(title: "Hidden", subtitle: "Recovery phrases are hidden."),
                )
                .environment(\.scenePhase, scenePhase)
                .environment(\.isSceneCaptured, isSceneCaptured)
                .dynamicTypeSize(dynamicTypeSize)
                .framedForTest(height: 900)
                .environment(DeviceAuthenticationService(policy: DeviceAuthenticationPolicyAlwaysAllow()))

                assertSnapshot(
                    of: view,
                    colorScheme: colorScheme,
                    named: "\(colorScheme)_\(dynamicTypeSize)",
                    testName: testName,
                )
            }
        }
    }
}
