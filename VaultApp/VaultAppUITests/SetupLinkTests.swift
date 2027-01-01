import XCTest

/// A site's `otpauth://` setup link, opened in the app as a browser would.
///
/// `open(_:)` launches the app again each time, so a link that's opened while an item is being edited can't be tested
/// here: `SetupLinkTests` in `VaultFeedTests` has that.
final class SetupLinkTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// It fills in a new code, which isn't saved until the user saves it.
    @MainActor
    func test_unlocked_opensANewCodeFilledIn() throws {
        let app = XCUIApplication.launchWithDemoVault()
        XCTAssertTrue(app.buttons[AccessibilityIdentifier.Feed.encryptedItem].firstMatch.appears(within: 10))

        try app.open(Self.link(issuer: "First"))

        XCTAssertTrue(app.fieldShowing("First").appears(within: 5))
    }

    /// Nothing shows until the user unlocks Vault, and then the link carries on.
    @MainActor
    func test_locked_waitsForTheUserToUnlock() throws {
        // The prompt as the app launches is dismissed, and so is any as the link brings it to the front.
        let app = XCUIApplication.launch(preparing: .appLock, authentication: [.cancel, .allow])
        let unlock = app.buttons[AccessibilityIdentifier.AppLock.unlock]
        XCTAssertTrue(unlock.appears(within: 10))

        try app.open(Self.link(issuer: "Waiting"))
        if unlock.appears(within: 5) {
            XCTAssertFalse(app.fieldShowing("Waiting").exists)
            unlock.tap()
        }

        XCTAssertTrue(app.fieldShowing("Waiting").appears(within: 10))
    }

    @MainActor
    func test_linkVaultCantUse_saysSo() throws {
        let app = XCUIApplication.launchWithDemoVault()
        XCTAssertTrue(app.buttons[AccessibilityIdentifier.Feed.encryptedItem].firstMatch.appears(within: 10))

        try app.open(XCTUnwrap(URL(string: "otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP&period=0")))

        XCTAssertTrue(app.alerts["Can't Use This Link"].appears(within: 5))
    }

    private static func link(issuer: String) throws -> URL {
        try XCTUnwrap(URL(string: "otpauth://totp/ada@example.com?secret=JBSWY3DPEHPK3PXP&issuer=\(issuer)"))
    }
}

extension XCUIApplication {
    fileprivate func fieldShowing(_ value: String) -> XCUIElement {
        textFields.matching(NSPredicate(format: "value == %@", value)).firstMatch
    }
}
