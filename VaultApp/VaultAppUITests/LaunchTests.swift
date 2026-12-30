import XCTest

/// Launches the app and goes to its main screens and back, to check it starts and gets around.
final class LaunchTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_newVault_settingPasswordRequiresItOnRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-vault", "fresh"]
        app.launch()
        let offer = app.buttons[AccessibilityIdentifier.AppLock.offerPassword]
        XCTAssertTrue(offer.appears(within: 10))
        offer.tap()
        let password = app.secureTextFields[AccessibilityIdentifier.AppLock.newPassword]
        XCTAssertTrue(app.scrollDown(toShow: password))
        password.tap()
        password.typeText(TestVault.password + "\n")
        let confirmation = app.secureTextFields[AccessibilityIdentifier.AppLock.confirmPassword]
        XCTAssertTrue(confirmation.appears(within: 5))
        confirmation.typeText(TestVault.password + "\n")
        let done = app.buttons[AccessibilityIdentifier.AppLock.passwordDone]
        XCTAssertTrue(done.appears(within: 10))
        done.tap()

        app.relaunch(authentication: [.allow])
        let unlockPassword = app.secureTextFields[AccessibilityIdentifier.AppLock.password]
        XCTAssertTrue(unlockPassword.appears(within: 10))
        unlockPassword.tap()
        unlockPassword.typeText(TestVault.password)
        app.buttons[AccessibilityIdentifier.AppLock.unlock].tap()
        XCTAssertTrue(app.navigationBars.buttons["BackButton"].wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertFalse(offer.exists)
    }

    /// A suggested password fills in the new password and moves on to confirming it, then unlocks the vault as it was
    /// shown.
    @MainActor
    func test_newVault_suggestedPasswordUnlocksItOnRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-vault", "fresh"]
        app.launch()
        let offer = app.buttons[AccessibilityIdentifier.AppLock.offerPassword]
        XCTAssertTrue(offer.appears(within: 10))
        offer.tap()
        let suggest = app.buttons[AccessibilityIdentifier.SuggestedPassword.suggest]
        XCTAssertTrue(app.scrollDown(toShow: suggest))
        suggest.tap()
        let words = app.descendants(matching: .any)[AccessibilityIdentifier.SuggestedPassword.words]
        XCTAssertTrue(words.appears(within: 5))
        let first = words.label
        app.buttons[AccessibilityIdentifier.SuggestedPassword.another].tap()
        XCTAssertNotEqual(words.label, first)
        // VoiceOver reads the words with a comma between each, and they're typed with a hyphen.
        let password = words.label.replacingOccurrences(of: ", ", with: "-")
        XCTAssertEqual(password.split(separator: "-").count, 6)
        let use = app.buttons[AccessibilityIdentifier.SuggestedPassword.use]
        use.tap()
        XCTAssertTrue(use.disappears(within: 5))
        // The keyboard is already on the confirmation, so there's no tap: typing fails if it isn't.
        let confirmation = app.secureTextFields[AccessibilityIdentifier.AppLock.confirmPassword]
        XCTAssertTrue(confirmation.appears(within: 5))
        confirmation.typeText(password + "\n")
        let done = app.buttons[AccessibilityIdentifier.AppLock.passwordDone]
        XCTAssertTrue(done.appears(within: 10))
        done.tap()

        app.relaunch(authentication: [.allow])
        let unlockPassword = app.secureTextFields[AccessibilityIdentifier.AppLock.password]
        XCTAssertTrue(unlockPassword.appears(within: 10))
        unlockPassword.tap()
        unlockPassword.typeText(password)
        app.buttons[AccessibilityIdentifier.AppLock.unlock].tap()
        XCTAssertTrue(app.navigationBars.buttons["BackButton"].wait(for: \.isHittable, toEqual: true, timeout: 10))
    }

    @MainActor
    func test_newVault_canSkipPasswordAndReopenWithoutAnotherOffer() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-vault", "fresh"]
        app.launch()
        let skip = app.buttons[AccessibilityIdentifier.AppLock.skipPassword]
        XCTAssertTrue(skip.appears(within: 10))
        skip.tap()
        let back = app.navigationBars.buttons["BackButton"]
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 5))

        app.relaunch(authentication: [.deny])
        XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertFalse(skip.exists)
    }

    @MainActor
    func test_newVault_canOpenAndCancelPasswordSetup() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-vault", "fresh"]
        app.launch()
        let offer = app.buttons[AccessibilityIdentifier.AppLock.offerPassword]
        XCTAssertTrue(offer.appears(within: 10))
        offer.tap()
        let cancel = app.buttons[AccessibilityIdentifier.AppLock.cancelPassword]
        XCTAssertTrue(cancel.appears(within: 5))
        cancel.tap()
        XCTAssertTrue(app.navigationBars.buttons["BackButton"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    func test_newVault_withoutDevicePasscode_canContinueWithoutPassword() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-test-vault", "fresh", "-ui-test-authentication", "unavailable"]
        app.launch()
        let skip = app.buttons[AccessibilityIdentifier.AppLock.skipPassword]
        XCTAssertTrue(skip.appears(within: 10))
        XCTAssertFalse(app.buttons[AccessibilityIdentifier.AppLock.offerPassword].exists)
        skip.tap()
        XCTAssertTrue(app.navigationBars.buttons["BackButton"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    func test_launch_opensOnTheFeed() throws {
        let app = XCUIApplication.launchWithDemoVault()
        let codes = app.buttons.matching(identifier: AccessibilityIdentifier.Feed.otpCode)
        let code = codes.firstMatch
        let back = app.navigationBars.buttons["BackButton"]

        // The demo vault starts with its recovery phrases and private keys, and its codes are further down.
        XCTAssertTrue(app.buttons.matching(identifier: AccessibilityIdentifier.Feed.encryptedItem).firstMatch
            .appears(within: 10))
        XCTAssertTrue(app.scrollDown(toShow: code))
        XCTAssertGreaterThan(codes.count, 1)

        // The feed is on top of the sidebar, which has Settings. Tapping a code copies it unless Settings says to
        // show its details instead. Its touch and hold menu has them too, but once that menu is open XCUITest waits
        // for the app to go idle until the test times out.
        back.tap()
        app.buttons[AccessibilityIdentifier.Sidebar.settings].tap()
        XCTAssertTrue(app.collectionViews[AccessibilityIdentifier.Settings.list].appears(within: 5))
        app.buttons[AccessibilityIdentifier.Settings.codeTapAction].tap()
        app.buttons[AccessibilityIdentifier.Settings.codeTapActionShowDetails].tap()
        back.tap()
        app.buttons[AccessibilityIdentifier.Sidebar.items].tap()

        XCTAssertTrue(app.scrollDown(toShow: code))
        code.tap()
        let done = app.buttons[AccessibilityIdentifier.Detail.done]
        XCTAssertTrue(done.appears(within: 5))
        done.tap()
        XCTAssertTrue(done.disappears(within: 5))

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        XCTAssertTrue(code.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }
}
