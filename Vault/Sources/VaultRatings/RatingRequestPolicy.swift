import Foundation
import VaultCore

/// Says when Vault may ask for a rating with Apple's prompt: only once it has been in use for two weeks, and at most
/// once each time the app is opened. Apple then decides whether the prompt shows (no more than three times a year).
///
/// It remembers only that it asked in this launch, in memory, and saves nothing: not in a vault, the preferences or
/// the keychain. A saved record of asking would say that someone kept or checked a backup, and when, to anyone with a
/// copy of Vault's files, and one kept outside the vaults would say it of a vault other than the one that's open
/// (docs/security-model.md, G107). So don't give it anything to save to. That goes for how long Vault has been in use
/// too: it's worked out from `AppInstallDate`, which is on the device anyway, not from a count of the days it was used.
@MainActor
public final class RatingRequestPolicy {
    /// How long Vault is in use before it asks: two weeks, for people to know what they think of it.
    public static let timeInUse: TimeInterval = 14 * 24 * 60 * 60

    private let isEnabled: Bool
    private let installDate: Date?
    private let clock: any EpochClock
    private var hasAsked = false

    /// - Parameters:
    ///   - isEnabled: `false` never asks, as for the App Store screenshots and the UI tests.
    ///   - installDate: When Vault was installed, from `AppInstallDate`. Without one, Vault counts as new.
    ///   - clock: Says how long ago that was.
    public init(isEnabled: Bool, installDate: Date?, clock: any EpochClock) {
        self.isEnabled = isEnabled
        self.installDate = installDate
        self.clock = clock
    }

    /// Whether to ask now.
    ///
    /// Once it has said `true`, it says `false` until the app is opened again. Saying `false` because Vault is too new
    /// uses nothing up.
    public func shouldAsk() -> Bool {
        guard isEnabled, !hasAsked, hasBeenInUseLongEnough else { return false }
        hasAsked = true
        return true
    }

    private var hasBeenInUseLongEnough: Bool {
        guard let installDate else { return false }
        return clock.currentDate.timeIntervalSince(installDate) >= Self.timeInUse
    }
}
