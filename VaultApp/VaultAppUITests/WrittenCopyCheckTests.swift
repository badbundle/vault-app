import XCTest

final class WrittenCopyCheckTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// A copy with two words the wrong way round, then Vault going to the background, which locks the item and closes the
    /// check.
    @MainActor
    func test_recoveryPhrase_saysWhichWordsAreDifferentAndClosesOnceLocked() {
        let app = XCUIApplication.launchWithDemoVault(scene: "detail")
        let open = app.buttons[AccessibilityIdentifier.WrittenCopy.open]
        let words = app.descendants(matching: .any)[AccessibilityIdentifier.WrittenCopy.words].firstMatch
        let check = app.buttons[AccessibilityIdentifier.WrittenCopy.check]

        XCTAssertTrue(app.buttons[AccessibilityIdentifier.Detail.edit].appears(within: 10))
        XCTAssertTrue(app.scrollDown(toShow: open))
        open.tap()
        XCTAssertTrue(words.appears(within: 5))
        XCTAssertFalse(check.isEnabled)

        words.tap()
        words.typeText(Self.copyWithWordsSwapped)
        check.tap()
        let result = app.descendants(matching: .any)[AccessibilityIdentifier.WrittenCopy.result].firstMatch
        XCTAssertTrue(result.appears(within: 5))
        XCTAssertTrue(result.label.hasPrefix("Words 2 and 3 are different"), result.label)

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.buttons[AccessibilityIdentifier.Detail.unlock].firstMatch.appears(within: 10))
        XCTAssertTrue(words.disappears(within: 5))
    }

    /// The demo vault's Cold storage phrase, with its second and third words swapped.
    private static let copyWithWordsSwapped =
        "theme host make lamp convince trade nephew private accuse access candy inch meadow fire captain shaft change oyster since acquire milk giraffe opera blanket"
}
