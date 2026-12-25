import XCTest

/// Edits items of the demo vault: the editor is a sheet over the item's page, and each step is pushed in it.
final class ItemEditorTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_editingCode_pushesStepsInASheetAndReturnsToThePage() throws {
        let app = XCUIApplication.launchWithDemoVault(scene: "code-detail")
        let edit = app.buttons[AccessibilityIdentifier.Detail.edit]
        let cancel = app.buttons[AccessibilityIdentifier.DetailEditor.cancel]
        let save = app.buttons[AccessibilityIdentifier.DetailEditor.save]
        let nameStep = app.buttons[AccessibilityIdentifier.DetailEditor.detailsStep]
        let name = app.textFields.matching(NSPredicate(format: "value == %@", "GitHub")).firstMatch

        XCTAssertTrue(edit.appears(within: 10))
        edit.tap()
        XCTAssertTrue(nameStep.appears(within: 5))
        XCTAssertFalse(save.isEnabled)

        // Cancel closes the editor, and leaves the page open.
        cancel.tap()
        XCTAssertTrue(nameStep.disappears(within: 5))
        XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 5))

        edit.tap()
        XCTAssertTrue(nameStep.appears(within: 5))
        nameStep.tap()
        XCTAssertTrue(name.appears(within: 5))
        XCTAssertTrue(cancel.disappears(within: 5))
        name.tap()
        name.typeText("X")

        // The change is kept on the way back to the overview, and saving it closes the editor.
        app.goBackInFrontmostSheet()
        XCTAssertTrue(cancel.appears(within: 5))
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(cancel.disappears(within: 5))
        XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    func test_deletingFromTheEditor_closesTheItem() throws {
        let app = XCUIApplication.launchWithDemoVault(scene: "code-detail")
        let edit = app.buttons[AccessibilityIdentifier.Detail.edit]
        let delete = app.buttons[AccessibilityIdentifier.DetailEditor.delete]

        XCTAssertTrue(edit.appears(within: 10))
        edit.tap()
        XCTAssertTrue(delete.appears(within: 5))
        delete.tap()
        let confirm = app.buttons[AccessibilityIdentifier.DetailEditor.confirmDelete].firstMatch
        XCTAssertTrue(confirm.appears(within: 5))
        confirm.tap()

        XCTAssertTrue(delete.disappears(within: 5))
        XCTAssertTrue(edit.disappears(within: 5))
        XCTAssertTrue(app.buttons[AccessibilityIdentifier.Feed.encryptedItem].firstMatch
            .wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    /// A recovery phrase locks when Vault goes to the background, whichever step of its editor is open.
    @MainActor
    func test_recoveryPhrase_locksOnAStepOfItsEditor() throws {
        let app = XCUIApplication.launchWithDemoVault(scene: "detail")
        let edit = app.buttons[AccessibilityIdentifier.Detail.edit]
        let wordsStep = app.buttons[AccessibilityIdentifier.DetailEditor.contentStep]
        let unlock = app.buttons[AccessibilityIdentifier.Detail.unlock].firstMatch
        let cancel = app.buttons[AccessibilityIdentifier.DetailEditor.cancel]

        XCTAssertTrue(edit.appears(within: 10))
        edit.tap()
        XCTAssertTrue(wordsStep.appears(within: 5))
        wordsStep.tap()
        XCTAssertTrue(cancel.disappears(within: 5))
        XCTAssertFalse(unlock.exists)

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        // The locked editor can already be in the accessibility tree while the privacy cover still blocks taps.
        let cover = app.descendants(matching: .any)[AccessibilityIdentifier.AppLock.privacyCover]
        XCTAssertTrue(cover.disappears(within: 5))
        XCTAssertTrue(unlock.appears(within: 5))

        // Back on the overview it's still locked, and there's nothing to open.
        app.goBackInFrontmostSheet()
        XCTAssertTrue(cancel.appears(within: 5))
        XCTAssertTrue(unlock.exists)
        XCTAssertFalse(wordsStep.exists)
    }
}

extension XCUIApplication {
    /// Taps the back button of the screen on top. The feed under the item's sheet has one too, which can't be tapped.
    fileprivate func goBackInFrontmostSheet() {
        let backButtons = navigationBars.buttons.matching(identifier: "BackButton").allElementsBoundByIndex
        guard let back = backButtons.last(where: \.isHittable) else {
            return XCTFail("There's no back button to tap")
        }
        back.tap()
    }
}
