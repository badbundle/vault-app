import AuthenticationServices
import Foundation
import TestHelpers
import Testing
import VaultCore
@testable import VaultFeed

@MainActor
struct ExternalRequestInboxTests {
    @Test
    func open_whileUnlocked_isReadyAtOnce() throws {
        let sut = ExternalRequestInbox()

        let isTaken = try sut.open(link("ada"), appLock: makeAppLock(isEnabled: false))

        #expect(isTaken)
        #expect(accountName(sut.ready) == "ada")
    }

    @Test
    func open_whileLocked_waitsForTheUserToUnlock() async throws {
        let sut = ExternalRequestInbox()
        let appLock = try makeAppLock(isEnabled: true)

        try sut.open(link("ada"), appLock: appLock)
        #expect(sut.ready == nil)

        await appLock.unlock()
        #expect(accountName(sut.ready) == "ada")
    }

    /// The user left without unlocking, so it doesn't turn up when they next unlock Vault.
    @Test
    func drop_whileLocked_nothingIsReadyOnceUnlocked() async throws {
        let sut = ExternalRequestInbox()
        let appLock = try makeAppLock(isEnabled: true)
        try sut.open(link("ada"), appLock: appLock)

        sut.drop()
        await appLock.unlock()

        #expect(appLock.state == .unlocked)
        #expect(sut.ready == nil)
    }

    @Test
    func drop_notShownYet_isForgotten() throws {
        let sut = ExternalRequestInbox()
        try sut.open(link("ada"), appLock: makeAppLock(isEnabled: false))

        sut.drop()

        #expect(sut.ready == nil)
    }

    @Test
    func open_another_takesTheFirstsPlace() async throws {
        let sut = ExternalRequestInbox()
        let appLock = try makeAppLock(isEnabled: true)

        try sut.open(link("ada"), appLock: appLock)
        try sut.open(link("grace"), appLock: appLock)
        await appLock.unlock()

        #expect(accountName(sut.take()) == "grace")
        #expect(sut.ready == nil)
    }

    @Test
    func take_isOnlyShownOnce() throws {
        let sut = ExternalRequestInbox()
        try sut.open(link("ada"), appLock: makeAppLock(isEnabled: false))

        #expect(accountName(sut.take()) == "ada")
        #expect(sut.take() == nil)
    }

    @Test
    func open_malformedLink_isReadyToSayItCantBeUsed() throws {
        let sut = ExternalRequestInbox()

        let isTaken = try sut.open(
            #require(URL(string: "otpauth://totp/ada")),
            appLock: makeAppLock(isEnabled: false),
        )

        #expect(isTaken)
        #expect(sut.ready == .setupLink(.unusable))
    }

    @Test
    func open_anotherAppsLink_isIgnored() throws {
        let sut = ExternalRequestInbox()

        let isTaken = try sut.open(
            #require(URL(string: "https://example.com")),
            appLock: makeAppLock(isEnabled: false),
        )

        #expect(!isTaken)
        #expect(sut.ready == nil)
    }

    @Test
    func open_codesFromAnotherApp_waitForTheUserToUnlock() async throws {
        let sut = ExternalRequestInbox()
        let appLock = try makeAppLock(isEnabled: true)
        let token = UUID()

        sut.open(activity(ASCredentialExchangeActivity, token: token), appLock: appLock)
        #expect(sut.ready == nil)

        await appLock.unlock()
        #expect(sut.take() == .importCodes(token: token))
        #expect(sut.ready == nil)
    }

    @Test
    func open_anotherActivity_isIgnored() throws {
        let sut = ExternalRequestInbox()

        try sut.open(activity("com.example.browsing", token: UUID()), appLock: makeAppLock(isEnabled: false))

        #expect(sut.ready == nil)
    }

    // MARK: - Helpers

    private func makeAppLock(isEnabled: Bool) throws -> AppLockService {
        let settings = try AppLockSettingsStore(userDefaults: .nonPersistent())
        settings.isEnabled = isEnabled
        return AppLockService(
            settings: settings,
            authenticationService: DeviceAuthenticationService(policy: DeviceAuthenticationPolicyAlwaysAllow()),
            purgeSensitiveData: {},
        )
    }

    private func link(_ accountName: String) throws -> URL {
        try #require(URL(string: "otpauth://totp/\(accountName)?secret=JBSWY3DPEHPK3PXP"))
    }

    private func activity(_ type: String, token: UUID) -> NSUserActivity {
        let activity = NSUserActivity(activityType: type)
        activity.userInfo = [ASCredentialImportToken: token]
        return activity
    }

    private func accountName(_ request: ExternalRequest?) -> String? {
        guard case let .setupLink(.code(code)) = request else { return nil }
        return code.data.accountName
    }
}
