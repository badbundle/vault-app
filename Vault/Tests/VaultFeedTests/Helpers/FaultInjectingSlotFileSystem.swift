import Foundation
import FoundationExtensions
@testable import VaultFeed

/// Wraps a file system, logs everything done through it, and can make a step go wrong.
///
/// Every operation but `unlock(_:)` is a step. Steps are numbered from 1, counting from when the fault was injected.
/// Other test doubles can take steps too (`step(_:)`), such as the keychain's (`FaultInjectingDeviceKeyStore`).
final class FaultInjectingSlotFileSystem: SlotFileSystem {
    enum Fault: Equatable, Sendable {
        /// Those steps throw, and everything else works.
        case fail(atSteps: Set<Int>)
        /// The process "crashes" at that step: it and every later step throw, so nothing after it happens, including
        /// the clean-up a failure would do. Locks are still released, as the system releases a dead process's locks.
        case crash(atStep: Int)
        /// Reading back a temp file gives different bytes from the ones written.
        case corruptReadBack
        /// One step fails, and then the process "crashes" at a later one, as `crash(atStep:)` does.
        case failThenCrash(failAtStep: Int, crashAtStep: Int)
        /// Every step with this name, from that step on, throws: a write that keeps failing, however often it's
        /// tried.
        case failEvery(stepNamed: String, fromStep: Int)
        /// The first step with each of these names throws, and everything else works, including the same step tried
        /// again.
        case failTheFirst(stepsNamed: Set<String>)

        /// The disk is full from that step on: every step that needs space, creating, flushing or renaming a file,
        /// throws `ENOSPC`. Reading and removing still work, as they do on a full APFS volume.
        case diskFull(fromStep: Int)
        /// The volume is read-only from that step on: every step that changes it throws `EROFS`. Reading still works.
        case readOnly(fromStep: Int)

        /// That step throws, and everything else works.
        static func fail(atStep step: Int) -> Fault {
            .fail(atSteps: [step])
        }
    }

    struct InjectedFault: Error {}

    private struct State {
        var log = [String]()
        var fault: Fault?
        var stepsSinceInjecting = 0
        /// How often each step has been taken since the fault was injected.
        var timesTaken = [String: Int]()
        /// What a failing step throws instead of `InjectedFault`, such as `EIO` for storage that's failing.
        var errorCode: POSIXErrorCode?
    }

    private let base: any SlotFileSystem
    private let state = SharedMutex(State())
    /// Where each step is logged too, alongside what other test doubles log, so the test sees everything in one order.
    private let sharedLog: SharedMutex<[String]>?

    init(wrapping base: any SlotFileSystem, sharedLog: SharedMutex<[String]>? = nil) {
        self.base = base
        self.sharedLog = sharedLog
    }

    /// Everything done so far, in order, naming the file each step was taken on (a temp file is `temp`).
    var log: [String] {
        state.get { $0.log }
    }

    /// Makes a step go wrong from now on, counting steps afresh. `nil` stops injecting.
    ///
    /// - Parameter errorCode: What a failing step throws, as a `POSIXError`, instead of `InjectedFault`. A full disk
    ///   always throws `ENOSPC`, and a read-only volume `EROFS`.
    func inject(_ fault: Fault?, errorCode: POSIXErrorCode? = nil) {
        state.modify { state in
            state.fault = fault
            state.stepsSinceInjecting = 0
            state.timesTaken = [:]
            state.errorCode = errorCode
        }
    }

    func tryLock(_ url: URL) throws -> SlotFileLock? {
        try step("lock \(Self.name(url))")
        return try base.tryLock(url)
    }

    func unlock(_ lock: SlotFileLock) {
        state.modify { $0.log.append("unlock") }
        sharedLog?.modify { $0.append("unlock") }
        base.unlock(lock)
    }

    func contents(of url: URL) throws -> Data? {
        try step("read \(Self.name(url))")
        guard var data = try base.contents(of: url) else { return nil }
        if state.get({ $0.fault }) == .corruptReadBack, Self.isTemporary(url) {
            data[data.startIndex + data.count / 2] ^= 0x01
        }
        return data
    }

    func prefix(of url: URL, length: Int) throws -> (bytes: Data, fileSize: Int)? {
        try step("read the start of \(Self.name(url))")
        return try base.prefix(of: url, length: length)
    }

    func fileSize(of url: URL) throws -> Int? {
        try step("size of \(Self.name(url))")
        return try base.fileSize(of: url)
    }

    func createFile(at url: URL, contents: Data, protection: SlotFileProtection) throws {
        try step("create \(Self.name(url))")
        try base.createFile(at: url, contents: contents, protection: protection)
    }

    func synchronizeFile(at url: URL) throws {
        try step("flush \(Self.name(url))")
        try base.synchronizeFile(at: url)
    }

    func moveItem(at source: URL, replacing destination: URL) throws {
        try step("rename \(Self.name(source)) to \(Self.name(destination))")
        try base.moveItem(at: source, replacing: destination)
    }

    func synchronizeDirectory(at url: URL) throws {
        try step("flush directory")
        try base.synchronizeDirectory(at: url)
    }

    func removeItem(at url: URL) throws {
        try step("remove \(Self.name(url))")
        try base.removeItem(at: url)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        try step("list directory")
        return try base.contentsOfDirectory(at: url)
    }

    /// Adds an entry to the log that isn't a step, for something outside the file system that a test wants to see
    /// in order with the steps, such as a hook.
    func record(_ entry: String) {
        state.modify { $0.log.append(entry) }
    }

    /// Logs the step, then throws if it's the one to go wrong.
    ///
    /// Other test doubles call it too, so what they do counts as a step that can fail or crash, in order with the
    /// file system's own.
    func step(_ name: String) throws {
        let (number, times, fault, errorCode) = state.modify { state in
            state.log.append(name)
            state.stepsSinceInjecting += 1
            state.timesTaken[name, default: 0] += 1
            return (state.stepsSinceInjecting, state.timesTaken[name, default: 0], state.fault, state.errorCode)
        }
        sharedLog?.modify { $0.append(name) }
        let failure: any Error = errorCode.map { POSIXError($0) } ?? InjectedFault()
        switch fault {
        case let .fail(atSteps) where atSteps.contains(number):
            throw failure
        case let .crash(atStep) where number >= atStep:
            throw failure
        case let .failThenCrash(failAtStep, crashAtStep) where number == failAtStep || number >= crashAtStep:
            throw failure
        case let .failEvery(stepName, fromStep) where name == stepName && number >= fromStep:
            throw failure
        case let .failTheFirst(stepNames) where stepNames.contains(name) && times == 1:
            throw failure
        case let .diskFull(fromStep) where number >= fromStep && Self.needsSpace(name):
            throw POSIXError(.ENOSPC)
        case let .readOnly(fromStep) where number >= fromStep && Self.changesTheVolume(name):
            throw POSIXError(.EROFS)
        default:
            break
        }
    }

    /// Whether a step needs free space: creating, flushing or renaming a file.
    private static func needsSpace(_ step: String) -> Bool {
        ["create ", "flush ", "rename "].contains { step.hasPrefix($0) }
    }

    /// Whether a step changes the volume.
    private static func changesTheVolume(_ step: String) -> Bool {
        ["create ", "flush ", "rename ", "remove "].contains { step.hasPrefix($0) }
    }

    private static func isTemporary(_ url: URL) -> Bool {
        url.lastPathComponent.hasPrefix(EncryptedVaultFile.temporaryFilePrefix)
    }

    private static func name(_ url: URL) -> String {
        if isTemporary(url) {
            "temp"
        } else if url.lastPathComponent.hasPrefix(VaultStorageStateFile.temporaryFilePrefix) {
            "state temp"
        } else if url.lastPathComponent.hasPrefix(PersistedLocalVaultStoreArchives.directoryNamePrefix) {
            "archive"
        } else {
            url.lastPathComponent
        }
    }
}
