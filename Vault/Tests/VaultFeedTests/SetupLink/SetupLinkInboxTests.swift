import Foundation
import TestHelpers
import Testing
import VaultCore
@testable import VaultFeed

@MainActor
struct SetupLinkInboxTests {
    @Test
    func open_whileUnlocked_isReadyAtOnce() throws {
        let sut = SetupLinkInbox()

        let isSetupLink = try sut.open(link("ada"), appLock: makeAppLock(isEnabled: false))

        #expect(isSetupLink)
        #expect(accountName(sut.ready) == "ada")
    }

    @Test
    func open_whileLocked_waitsForTheUserToUnlock() async throws {
        let sut = SetupLinkInbox()
        let appLock = try makeAppLock(isEnabled: true)

        try sut.open(link("ada"), appLock: appLock)
        #expect(sut.ready == nil)

        await appLock.unlock()
        #expect(accountName(sut.ready) == "ada")
    }

    /// The user left without unlocking, so it doesn't turn up when they next unlock Vault.
    @Test
    func drop_whileLocked_nothingIsReadyOnceUnlocked() async throws {
        let sut = SetupLinkInbox()
        let appLock = try makeAppLock(isEnabled: true)
        try sut.open(link("ada"), appLock: appLock)

        sut.drop()
        await appLock.unlock()

        #expect(appLock.state == .unlocked)
        #expect(sut.ready == nil)
    }

    @Test
    func drop_notShownYet_isForgotten() throws {
        let sut = SetupLinkInbox()
        try sut.open(link("ada"), appLock: makeAppLock(isEnabled: false))

        sut.drop()

        #expect(sut.ready == nil)
    }

    @Test
    func open_another_takesTheFirstsPlace() async throws {
        let sut = SetupLinkInbox()
        let appLock = try makeAppLock(isEnabled: true)

        try sut.open(link("ada"), appLock: appLock)
        try sut.open(link("grace"), appLock: appLock)
        await appLock.unlock()

        #expect(accountName(sut.take()) == "grace")
        #expect(sut.ready == nil)
    }

    @Test
    func take_isOnlyShownOnce() throws {
        let sut = SetupLinkInbox()
        try sut.open(link("ada"), appLock: makeAppLock(isEnabled: false))

        #expect(accountName(sut.take()) == "ada")
        #expect(sut.take() == nil)
    }

    @Test
    func open_malformedLink_isReadyToSayItCantBeUsed() throws {
        let sut = SetupLinkInbox()

        let isSetupLink = try sut.open(
            #require(URL(string: "otpauth://totp/ada")),
            appLock: makeAppLock(isEnabled: false),
        )

        #expect(isSetupLink)
        #expect(sut.ready == .unusable)
    }

    @Test
    func open_anotherAppsLink_isIgnored() throws {
        let sut = SetupLinkInbox()

        let isSetupLink = try sut.open(
            #require(URL(string: "https://example.com")),
            appLock: makeAppLock(isEnabled: false),
        )

        #expect(!isSetupLink)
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

    private func accountName(_ link: SetupLink?) -> String? {
        guard case let .code(code) = link else { return nil }
        return code.data.accountName
    }
}
