import Foundation
import VaultFeed

/// Copies an item's text, asking for Touch ID or the Mac's password first when the item is locked (G32).
///
/// Locking clears what Vault copied, so nothing is copied while Vault is locked, as when the screen locks between a
/// click and the copy it starts (G86). Vault can also lock while that prompt is up: another app coming to the front
/// locks it, and locking doesn't take the prompt down. Passing the prompt after that copies nothing, even if Vault has
/// been unlocked again since.
@MainActor
struct VaultMacCopier {
    var pasteboard: VaultMacPasteboard
    var authentication: DeviceAuthenticationService
    var appLock: AppLockService

    /// Copies `action`'s text. Returns whether it did.
    @discardableResult
    func copy(_ action: VaultTextCopyAction) async -> Bool {
        guard !appLock.isLocked else { return false }
        if action.requiresAuthenticationToCopy {
            let lockGeneration = appLock.lockGeneration
            do {
                try await authentication.validateAuthentication(reason: "Copy the code")
            } catch {
                return false
            }
            guard !appLock.isLocked, appLock.lockGeneration == lockGeneration else { return false }
        }
        pasteboard.copy(action)
        return true
    }
}
