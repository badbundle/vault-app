import Foundation
import Testing
import VaultCore
import VaultFeed
import VaultRatings
import VaultSettings
@testable import VaultiOS

/// `AppLockContainer` builds the vault's views again on every unlock. If the rating policy were one of theirs, each
/// unlock would make a new one that hadn't asked yet, and the prompt could come back after each one (G107).
@MainActor
struct RatingRequestLaunchTests {
    @Test
    func ratingRequestPolicy_isOneForTheWholeLaunch() {
        #expect(VaultRoot.ratingRequestPolicy === VaultRoot.ratingRequestPolicy)
    }

    @Test
    func navigationView_builtAgainAsOnAnUnlock_asksThroughTheSamePolicy() throws {
        let policy = RatingRequestPolicy(
            isEnabled: true,
            installDate: .distantPast,
            clock: EpochClockMock(currentTime: 0),
        )
        let beforeLocking = try makeNavigationView(ratingRequestPolicy: policy)
        #expect(beforeLocking.ratingRequestPolicy?.shouldAsk() == true)

        let afterUnlocking = try makeNavigationView(ratingRequestPolicy: policy)

        #expect(afterUnlocking.ratingRequestPolicy?.shouldAsk() == false)
    }

    @Test
    func navigationView_withoutAPolicy_hasNoneOfItsOwn() throws {
        let view = try makeNavigationView(ratingRequestPolicy: nil)

        #expect(view.ratingRequestPolicy == nil)
    }

    // MARK: - Helpers

    private func makeNavigationView(ratingRequestPolicy: RatingRequestPolicy?) throws -> VaultMainNavigationView {
        let localSettings = try LocalSettings(defaults: .nonPersistent())
        return VaultMainNavigationView(
            pasteboard: Pasteboard(SystemPasteboardMock(), localSettings: localSettings),
            localSettings: localSettings,
            deviceAuthenticationService: DeviceAuthenticationService(policy: .alwaysAllow),
            vaultDataModel: anyVaultDataModel(),
            injector: anyVaultInjector(),
            ratingRequestPolicy: ratingRequestPolicy,
        )
    }
}
