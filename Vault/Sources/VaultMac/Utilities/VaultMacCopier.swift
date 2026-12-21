import Foundation
import VaultFeed

/// Copies an item's text, asking for Touch ID or the Mac's password first when the item is locked (G32).
///
/// Vault can lock while that prompt is up: another app coming to the front locks it, and locking doesn't take the
/// prompt down. Locking clears what Vault copied, so passing the prompt after that copies nothing, even if Vault has
/// been unlocked again since (G86).
@MainActor
struct VaultMacCopier {
    var pasteboard: VaultMacPasteboard
    var authentication: DeviceAuthenticationService
    var appLock: AppLockService

    /// Copies `action`'s text. Returns whether it did.
    @discardableResult
    func copy(_ action: VaultTextCopyAction) async -> Bool {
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
