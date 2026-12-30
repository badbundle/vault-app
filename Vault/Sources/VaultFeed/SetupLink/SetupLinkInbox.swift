import Foundation

/// Holds a setup link that was opened in Vault until the app is unlocked and can show it.
///
/// There's only ever one, in memory: another takes its place. It's dropped if the user leaves Vault without unlocking
/// it, so a code never turns up later that the user has forgotten asking for.
@MainActor
@Observable
public final class SetupLinkInbox {
    /// The link to show, now that the app is unlocked. Whoever shows it takes it (`take()`).
    public private(set) var ready: SetupLink?
    /// The link that's waiting for the user to unlock the app.
    @ObservationIgnored private var waiting: SetupLink?

    public init() {}

    /// Takes in a link that was opened in the app, to show now or once `appLock` is unlocked. Anything that isn't a
    /// setup link is ignored.
    ///
    /// - Returns: Whether it's a setup link.
    @discardableResult
    public func open(_ url: URL, appLock: AppLockService) -> Bool {
        guard let link = SetupLink(url: url) else { return false }
        waiting = link
        // Holds nothing of the link itself, so dropping it leaves nothing behind.
        appLock.performWhenUnlocked { [weak self] in
            self?.appDidUnlock()
        }
        return true
    }

    /// The link to show, which isn't ready any more.
    public func take() -> SetupLink? {
        defer { ready = nil }
        return ready
    }

    /// Forgets any link that hasn't been shown yet: the user left Vault, or the device is locking.
    public func drop() {
        waiting = nil
        ready = nil
    }

    private func appDidUnlock() {
        guard let link = waiting else { return }
        waiting = nil
        ready = link
    }
}

// MARK: - Wording

extension SetupLink {
    /// Shown when a link can't be used.
    public static let unusableTitle = "Can't Use This Link"
    public static let unusableMessage =
        "The setup link isn't a code that Vault can use. Scan the site's QR code or enter its key instead."
    /// Shown when a link is opened while an item is being edited, which the link never replaces.
    public static let ignoredTitle = "Finish Editing First"
    public static let ignoredMessage =
        "A site's setup link was opened, but an item is being edited. Save or cancel it, then open the link again."
}
