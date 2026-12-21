import AppKit
import Foundation
import TestHelpers
import Testing
import VaultCore
import VaultFeed
import VaultSettings
@testable import VaultMac

@MainActor
struct VaultMacCopierTests {
    @Test
    func copy_lockedCode_copiesOnlyOnceTheUserHasAuthenticated() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let action = VaultTextCopyAction(text: "123456", requiresAuthenticationToCopy: true, contentType: .otp)
        let appLock = try await makeUnlockedAppLock()

        let denied = try makeSUT(
            pasteboard: pasteboard,
            policy: DeviceAuthenticationPolicyAlwaysDeny(),
            appLock: appLock,
        )
        #expect(await !denied.copy(action))
        #expect(pasteboard.string(forType: .string) == nil)

        let allowed = try makeSUT(
            pasteboard: pasteboard,
            policy: DeviceAuthenticationPolicyAlwaysAllow(),
            appLock: appLock,
        )
        #expect(await allowed.copy(action))
        #expect(pasteboard.string(forType: .string) == "123456")
    }

    @Test
    func copy_unlockedCode_copiesWithoutAsking() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let action = VaultTextCopyAction(text: "123456", requiresAuthenticationToCopy: false, contentType: .otp)
        let appLock = try await makeUnlockedAppLock()

        let sut = try makeSUT(pasteboard: pasteboard, policy: DeviceAuthenticationPolicyAlwaysDeny(), appLock: appLock)

        #expect(await sut.copy(action))
        #expect(pasteboard.string(forType: .string) == "123456")
    }

    /// A click starts the copy in a task of its own, so Vault can lock, and clear what it copied, before the copy runs.
    /// It then copies nothing, whether the code is locked or not.
    @Test(arguments: [false, true])
    func copy_whileVaultIsLocked_copiesNothingAndAsksNothing(requiresAuthenticationToCopy: Bool) async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let action = VaultTextCopyAction(
            text: "123456",
            requiresAuthenticationToCopy: requiresAuthenticationToCopy,
            contentType: .otp,
        )
        let appLock = try await makeUnlockedAppLock()
        appLock.lockNow()
        let policy = PassingAfter { Issue.record("Nothing should be asked while Vault is locked") }

        let copied = try await makeSUT(pasteboard: pasteboard, policy: policy, appLock: appLock).copy(action)

        #expect(!copied)
        #expect(pasteboard.string(forType: .string) == nil)
    }

    /// Another app coming to the front locks Vault while its Touch ID prompt is up, and the prompt stays up. Passing it
    /// then copies nothing: the lock has cleared what Vault copied.
    @Test
    func copy_lockedCode_vaultLocksWhileThePromptIsUp_copiesNothing() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let action = VaultTextCopyAction(text: "123456", requiresAuthenticationToCopy: true, contentType: .otp)
        let appLock = try await makeUnlockedAppLock()
        let policy = PassingAfter { appLock.lockNow() }

        let copied = try await makeSUT(pasteboard: pasteboard, policy: policy, appLock: appLock).copy(action)

        #expect(appLock.isLocked)
        #expect(!copied)
        #expect(pasteboard.string(forType: .string) == nil)
    }

    /// Locked and unlocked again while the prompt is up, the prompt still belongs to the lock that's over, so passing
    /// it copies nothing.
    @Test
    func copy_lockedCode_vaultLocksAndIsUnlockedAgainWhileThePromptIsUp_copiesNothing() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let action = VaultTextCopyAction(text: "123456", requiresAuthenticationToCopy: true, contentType: .otp)
        let appLock = try await makeUnlockedAppLock()
        let policy = PassingAfter {
            appLock.lockNow()
            await appLock.unlock()
            await appLock.unlock(password: Self.password)
        }

        let copied = try await makeSUT(pasteboard: pasteboard, policy: policy, appLock: appLock).copy(action)

        #expect(!appLock.isLocked)
        #expect(!copied)
        #expect(pasteboard.string(forType: .string) == nil)
    }

    private static let password = "correct horse"

    /// An app lock with the App Lock Password set, as the Mac's always is, unlocked.
    private func makeUnlockedAppLock() async throws -> AppLockService {
        let settings = try AppLockSettingsStore(userDefaults: .nonPersistent())
        settings.isEnabled = true
        let appLock = AppLockService(
            settings: settings,
            authenticationService: DeviceAuthenticationService(policy: .alwaysAllow),
            passwordService: FakeAppLockPasswordService(password: Self.password),
            purgeSensitiveData: {},
        )
        await appLock.unlock()
        await appLock.unlock(password: Self.password)
        try #require(!appLock.isLocked)
        return appLock
    }

    private func makeSUT(
        pasteboard: NSPasteboard,
        policy: some DeviceAuthenticationPolicy,
        appLock: AppLockService,
    ) throws -> VaultMacCopier {
        try VaultMacCopier(
            pasteboard: VaultMacPasteboard(
                system: NSPasteboardSystemPasteboard(pasteboard: pasteboard),
                localSettings: LocalSettings(defaults: .nonPersistent()),
                sleep: { _ in },
            ),
            authentication: DeviceAuthenticationService(policy: policy),
            appLock: appLock,
        )
    }
}

/// A device authentication that's passed, once `whilePromptIsUp` has run.
private struct PassingAfter: DeviceAuthenticationPolicy {
    let whilePromptIsUp: @MainActor @Sendable () async -> Void

    var canAuthenicateWithPasscode: Bool {
        true
    }

    var canAuthenticateWithBiometrics: Bool {
        true
    }

    func authenticateWithBiometrics(reason _: String) async throws -> Bool {
        await whilePromptIsUp()
        return true
    }

    func authenticateWithPasscode(reason _: String) async throws -> Bool {
        await whilePromptIsUp()
        return true
    }
}
