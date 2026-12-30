import Foundation

/// Holds what another app or a web page opened Vault for, until the app is unlocked and can show it.
///
/// There's only ever one, in memory: another takes its place. It's dropped if the user leaves Vault without unlocking
/// it, so nothing ever turns up later that the user has forgotten asking for.
@MainActor
@Observable
public final class ExternalRequestInbox {
    /// The request to show, now that the app is unlocked. Whoever shows it takes it (`take()`).
    public private(set) var ready: ExternalRequest?
    /// The request that's waiting for the user to unlock the app.
    @ObservationIgnored private var waiting: ExternalRequest?

    public init() {}

    /// Takes in a link that was opened in the app, to show now or once `appLock` is unlocked. Any other link is
    /// ignored.
    ///
    /// - Returns: Whether it's one that Vault takes.
    @discardableResult
    public func open(_ url: URL, appLock: AppLockService) -> Bool {
        receive(ExternalRequest(url: url), appLock: appLock)
    }

    /// Takes in codes that another app sent, to show now or once `appLock` is unlocked. Any other activity is ignored.
    public func open(_ activity: NSUserActivity, appLock: AppLockService) {
        receive(ExternalRequest(activity: activity), appLock: appLock)
    }

    /// The request to show, which isn't ready any more.
    public func take() -> ExternalRequest? {
        defer { ready = nil }
        return ready
    }

    /// Forgets any request that hasn't been shown yet: the user left Vault, or the device is locking.
    public func drop() {
        waiting = nil
        ready = nil
    }

    @discardableResult
    private func receive(_ request: ExternalRequest?, appLock: AppLockService) -> Bool {
        guard let request else { return false }
        waiting = request
        // Holds nothing of the request itself, so dropping it leaves nothing behind.
        appLock.performWhenUnlocked { [weak self] in
            self?.appDidUnlock()
        }
        return true
    }

    private func appDidUnlock() {
        guard let request = waiting else { return }
        waiting = nil
        ready = request
    }
}
