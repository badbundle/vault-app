import Foundation
import FoundationExtensions

/// Recreates backup password keys one at a time, across every screen that asks for a backup's password.
///
/// A key from a password set since v2 is one Argon2id run over 512 MiB, which can't stop once it's started. Cancel, or
/// leaving the screen, stops waiting for it, but it runs on to the end. Without taking turns, trying again at once
/// would start another beside it, and each try another 512 MiB. Here each derivation waits until the one before it
/// has ended, so only one runs at a time.
public final class BackupKeyDerivations: Sendable {
    /// The app's: every password screen takes its turn with the others.
    public static let shared = BackupKeyDerivations()

    /// Ends once the derivation started last has ended.
    private let last = SharedMutex<Task<Void, Never>?>(nil)

    public init() {}

    /// Runs `derive` at user-initiated priority once every derivation started before it has ended.
    ///
    /// The user is waiting, so not at background priority, which an iPhone can keep to its efficiency cores. Cancelling
    /// while it waits its turn means it never starts, though this still returns only once that turn comes.
    func derive<Key: Sendable>(_ derive: @Sendable @escaping () throws -> Key) async throws -> Key {
        let task = last.modify { last in
            let previous = last
            let task = Task.detached(priority: .userInitiated) {
                await previous?.value
                try Task.checkCancellation()
                return try derive()
            }
            last = Task.detached { _ = try? await task.value }
            return task
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
