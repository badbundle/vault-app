import Foundation

/// Finishes or undoes a change of storage mode that the app was stopped in the middle of, when it next launches.
///
/// Only the app runs it, before it opens any store. An extension that finds a change underway treats the vault as
/// locked instead (`VaultStorageState.isPlain(inDirectory:)`). What it does depends on the journal
/// (`VaultStorageState.transition`):
///
/// - **Encrypting**, or plain with a stray encrypted file: the plain store was never touched and is still the vault.
///   It deletes the encrypted file and any temp files, and goes back to plain. The user was never told the password
///   was set. With no journal, only if the plain store holds items: otherwise the state file may be what's missing,
///   and the encrypted file the vault, so it touches nothing and throws `.encryptedFileWithoutPlainStore`. The
///   extensions treat that case as unavailable (`VaultStorageStateFile.readWithoutRecovering()`).
/// - **Deleting the plain store**: the encrypted vault has committed. It finishes deleting the plain store's files,
///   its pending rehash files and the confirmed archives. That's safe to repeat.
/// - **Clearing the system surfaces**: the app then clears QuickType and reloads the widgets
///   (`finishClearingSystemSurfaces(_:)`), once it can.
/// - **Erasing**: it leaves the files alone and reports `.erasing`. The app opens no store, and finishes the erase
///   with `VaultEraser`, which needs the keychain and the app's hooks as well as the files.
/// - **An encrypted mode with no vault left**, neither the encrypted file nor the plain store, and no journal: an
///   erase that removed the vault but couldn't journal it, if the count of wrong attempts has reached the erase
///   threshold, so it reports `.erasing`. Otherwise nothing shows an erase was meant: a restore or a move to another
///   iPhone may have brought back the state without the file. Erasing then would delete the keychain items, and
///   recovery would later delete the file if it turned up, so it touches nothing and throws `.vaultMissing`. The
///   failure screen says how to restore it, and offers to erase and start again only once the user confirms.
/// - **Turning the password off, or back on** (`VaultPasswordChangeService`): it tries the device key on every slot.
///   If one opens, the vault's key is wrapped with the device key, so the password is off; if none does, it's on.
///   Either way the vault is intact: the rekey is a single rename. If none does and the file's header isn't the one
///   journaled, the file is damaged and can't say, so it changes nothing and keeps the key. While the app runs, the
/// change service and the
///   unlock path settle one the same way (`settleTurningThePasswordOffOrOn()`).
///
/// Every change to the state is made holding `vault-slots.lock`, so none is lost to an extension raising the unlock
/// deadline, and no rekey changes the file while the device key is tried on it.
///
/// It never deletes the only copy of anything: an encrypted file goes only if the plain store is there to be the
/// vault (or, for the Mac's plain store, which is only in memory, if the journal shows the file was being made from
/// it), the plain store only if there's an encrypted file the size of one, and the device key only once it's been
/// shown to open nothing. See "Migration: plain to encrypted" and "Turning the password off" in
/// `docs/on-device-encryption.md`.
public struct VaultStorageRecovery: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        /// The state says plain, but there's an encrypted file and no plain store, or, with no journal, no plain store
        /// that holds any items: deleting the encrypted file might delete the only copy of the vault, so nothing is
        /// deleted.
        case encryptedFileWithoutPlainStore
        /// The state says the conversion committed, but there's no encrypted file the size of one: deleting the
        /// plain store might delete the only copy of the vault, so nothing is deleted.
        case plainStoreWithoutEncryptedFile
        /// The state says the vault is encrypted, but there's no encrypted file.
        case encryptedFileMissing
        /// The password is off, and the device key that opens the vault isn't in the keychain: for example, after an
        /// unencrypted computer backup was restored onto another iPhone, which doesn't bring keychain items with it.
        case deviceKeyMissing
        /// The encrypted file can't be read until the device is unlocked, so a turn off or on the app was stopped in
        /// the middle of can't be settled yet. Nothing changed.
        case fileUnreadableWhileLocked
        /// A turn off or on was stopped in the middle, the device key opens nothing, and the encrypted file's header
        /// isn't the one journaled. The header is damaged, so the key may still be the one that opens the vault.
        /// Nothing changed.
        case headerDamagedWhileTurning
        /// The state says the vault is encrypted, but neither the encrypted file nor the plain store is there, and
        /// nothing shows an erase was meant: no journal, and fewer wrong attempts than the erase threshold. Nothing
        /// was changed or deleted. Only the user can decide to erase and start again.
        case vaultMissing
    }

    /// How the vault is stored, once recovery has finished or undone what it could.
    public enum Outcome: Equatable, Sendable {
        /// The plain store is the vault.
        case plain
        /// The encrypted file is the vault, and the App Lock Password opens it.
        case password
        /// The encrypted file is the vault, and the device key opens it: the password is off.
        case deviceKey
        /// An erase was underway. Open no store: finish it with `VaultEraser.erase()` first, which leaves a fresh,
        /// empty plain store.
        case erasing
    }

    private let directory: URL
    private let fileSystem: any SlotFileSystem
    private let deviceKeyStore: any VaultDeviceKeyStoring
    private let attemptStorage: any AppLockPasswordAttemptStorage
    private let plainStoreIsInMemory: Bool

    /// - Parameter plainStoreIsInMemory: Whether the plain store is only ever in memory, as the Mac's is, which only
    ///   stands in for a vault until the password is first set (docs/mac-app.md). A conversion the journal says was
    ///   underway is then undone without one on disk: what it was encrypting was empty.
    public init(
        directory: URL,
        deviceKeyStore: any VaultDeviceKeyStoring = VaultDeviceKeychainStore(),
        plainStoreIsInMemory: Bool = false,
    ) {
        self.init(
            directory: directory,
            fileSystem: LiveSlotFileSystem(),
            deviceKeyStore: deviceKeyStore,
            plainStoreIsInMemory: plainStoreIsInMemory,
        )
    }

    /// - Parameter attemptStorage: Where the count of wrong attempts is, which shows whether an erase was meant when
    ///   the vault is gone and no erase was journaled.
    init(
        directory: URL,
        fileSystem: any SlotFileSystem,
        deviceKeyStore: any VaultDeviceKeyStoring = VaultDeviceKeychainStore(),
        attemptStorage: any AppLockPasswordAttemptStorage = AppLockPasswordAttemptKeychainStorage(),
        plainStoreIsInMemory: Bool = false,
    ) {
        self.directory = directory
        self.fileSystem = fileSystem
        self.deviceKeyStore = deviceKeyStore
        self.attemptStorage = attemptStorage
        self.plainStoreIsInMemory = plainStoreIsInMemory
    }

    private var stateFile: VaultStorageStateFile {
        VaultStorageStateFile(directory: directory, fileSystem: fileSystem)
    }

    /// Finishes or undoes any change underway, apart from clearing the system surfaces.
    ///
    /// It can run while the device is locked, if the app launches in the background. The one thing it can't do then
    /// is settle a turn off or on, which needs to read the file. The file is unreadable then only if it's in the
    /// password form, as turning the password off makes it readable after the first unlock, and turning it on makes
    /// it unreadable while locked again. So the password is on, and the journal stays for the unlock path or the next
    /// launch to settle.
    ///
    /// - Returns: How the vault is stored now, or `.erasing` if an erase is still to finish.
    /// - Throws: If the state can't be read or a step fails, `Failure` if deleting would risk the only copy of the
    ///   vault, `.deviceKeyMissing` if the password is off and there's no device key, or `.vaultMissing` if there's no
    ///   vault and nothing shows an erase was meant. Nothing should open a store then.
    public func recoverAtLaunch() throws -> Outcome {
        let (state, step) = try stateFile.updateBlockingTheThread { state -> LaunchStep in
            try stateFile.removeStrayTemporaryFiles()
            guard !state.isErasing else { return .erasing }
            // A change that was removing the copies set aside and stopped part way. If it still can't, the next
            // launch tries again.
            try? VaultSetAsideCopies(directory: directory, fileSystem: fileSystem, deviceKeyStore: deviceKeyStore)
                .finishAMarkedRemoval()
            if state.mode != .plain, try !anyVaultIsLeft() {
                // An erase removed the vault but couldn't journal that it had, as it can if the disk is full: then the
                // count of wrong attempts shows it was meant, and it has to finish. Anything else is left for the
                // user to decide.
                guard reachedTheEraseThreshold() else { throw Failure.vaultMissing }
                return .erasing
            }
            if state.isTurningThePasswordOffOrOn {
                return try .settled(settleTurning(&state))
            }
            switch state.mode {
            case .plain:
                try removeEncryptedFiles(isJournaled: state.transition == .encrypting)
                state = .plain
            case .password:
                if case let .deletingPlainStore(archives) = state.transition {
                    try deletePlainStore(archives: archives)
                    state.transition = .clearingSystemSurfaces
                }
            case .deviceKey:
                break
            }
            return .recovered
        }
        switch step {
        case .erasing:
            return .erasing
        case .settled(.fileUnreadableWhileLocked):
            return .password
        case .settled, .recovered:
            break
        }
        switch state.mode {
        case .plain:
            return .plain
        case .password:
            if case .settled(.opensNothing) = step {
                try? deviceKeyStore.removeDeviceKey()
            } else {
                removeDeviceKeyIfItOpensNothing()
            }
            return .password
        case .deviceKey:
            guard try deviceKeyStore.deviceKey() != nil else { throw Failure.deviceKeyMissing }
            return .deviceKey
        }
    }

    /// What launch recovery did under the lock.
    private enum LaunchStep {
        case recovered
        /// It settled a turn off or on, from what trying the device key found.
        case settled(DeviceKeyTrial)
        case erasing
    }

    /// Whether the count of wrong attempts in a row has reached the erase threshold. If it can't be read, as while
    /// the device is locked, nothing shows it has.
    private func reachedTheEraseThreshold() -> Bool {
        guard let record = try? attemptStorage.load() else { return false }
        return record.count >= AppLockPasswordAttemptCounter.eraseThreshold
    }

    /// Whether there's still a vault to open: the encrypted file, or the plain store.
    private func anyVaultIsLeft() throws -> Bool {
        let names = try Set(fileSystem.contentsOfDirectory(at: directory).map(\.lastPathComponent))
        let plainStoreFile = PersistedLocalVaultStoreFactory.storeFileURLs(storageDirectory: directory)[0]
        return names.contains(EncryptedVaultFile.fileName) || names.contains(plainStoreFile.lastPathComponent)
    }

    /// Settles a turn off or on that was stopped in the middle, while the app runs, as launch recovery does. Only the
    /// app calls it, and only while no change is underway: `VaultPasswordChangeService` runs it.
    ///
    /// - Returns: How the vault is stored now.
    /// - Throws: `Failure.fileUnreadableWhileLocked` if the device is locked and the file can't be read, and nothing
    ///   changed.
    func settleTurningThePasswordOffOrOn() async throws -> VaultStorageState.Mode {
        let (state, trial) = try await stateFile.update { state -> DeviceKeyTrial? in
            guard state.isTurningThePasswordOffOrOn else { return nil }
            return try settleTurning(&state)
        }
        if trial == .fileUnreadableWhileLocked {
            throw Failure.fileUnreadableWhileLocked
        }
        if state.mode == .password, trial == .opensNothing {
            // It opens nothing now. If deleting it fails, the next launch tries again.
            try? deviceKeyStore.removeDeviceKey()
        }
        return state.mode
    }

    /// What trying the device key on every slot of the file found.
    private enum DeviceKeyTrial {
        case noDeviceKey
        case opensNothing
        case opensASlot
        /// The device is locked, and the file is readable only while it's unlocked.
        case fileUnreadableWhileLocked
    }

    /// Settles a turn off or on in `state`, from what the device key opens. Run it holding `vault-slots.lock`, so no
    /// rekey changes the file meanwhile. If the file can't be read while the device is locked, `state` is left as it
    /// was. If the header is damaged so the device key can't be tried, it throws `Failure.headerDamagedWhileTurning`.
    ///
    /// Settling leaves the system surfaces to catch up with the mode it lands in, which the app does straight after,
    /// or at its next launch if it's stopped first: filling QuickType again from the vault once the password is off
    /// (`finishSyncingSystemSurfaces(_:)`), or emptying it once it's on (`finishClearingSystemSurfaces(_:)`).
    private func settleTurning(_ state: inout VaultStorageState) throws -> DeviceKeyTrial {
        let trial = try tryDeviceKey(journaledHeaderDigest: state.headerDigest)
        switch trial {
        case .fileUnreadableWhileLocked:
            break
        case .opensASlot:
            state.mode = .deviceKey
            state.transition = .syncingSystemSurfaces
            state.headerDigest = nil
        case .noDeviceKey, .opensNothing:
            state.mode = .password
            state.transition = .clearingSystemSurfaces
            state.headerDigest = nil
        }
        return trial
    }

    /// - Parameter journaledHeaderDigest: The header's digest from the journal, if there is one. The slots
    ///   authenticate the header, so with a damaged one even the right key opens nothing.
    private func tryDeviceKey(journaledHeaderDigest: Data? = nil) throws -> DeviceKeyTrial {
        guard let deviceKey = try deviceKeyStore.deviceKey() else { return .noDeviceKey }
        let url = EncryptedVaultFile(directory: directory, fileSystem: fileSystem).url
        let bytes: Data?
        do {
            bytes = try fileSystem.contents(of: url)
        } catch let error where Self.isUnreadableWhileLocked(error) {
            return .fileUnreadableWhileLocked
        }
        guard let bytes else { throw Failure.encryptedFileMissing }
        let file = try VaultSlotFile(repairingTheHeaderOf: bytes)
        let opensASlot = VaultSlotFile.slotIndices
            .contains { (try? file.openSlot($0, with: .device(deviceKey))) != nil }
        if opensASlot {
            return .opensASlot
        }
        if let journaledHeaderDigest, journaledHeaderDigest != file.header.authenticatedDigest {
            throw Failure.headerDamagedWhileTurning
        }
        return .opensNothing
    }

    /// Deletes a device key left over with the password on, from a turn off that failed or a deletion that did, once
    /// it's shown to open no slot. If the file can't be read, it stays until the next launch.
    private func removeDeviceKeyIfItOpensNothing() {
        guard (try? tryDeviceKey()) == .opensNothing else { return }
        try? deviceKeyStore.removeDeviceKey()
    }

    /// Whether the encrypted file's header reads as a slot file's, or the file can't be read until the device is
    /// unlocked, so only its size can be checked.
    private func headerReadsOrCantBeRead(_ file: EncryptedVaultFile) -> Bool {
        do {
            // As it is: a header that only reads once it's put back isn't one to delete the plain store for.
            return try file.readHeader(repairing: false) != nil
        } catch {
            return Self.isUnreadableWhileLocked(error)
        }
    }

    /// Whether reading failed because the file's protection keeps it unreadable while the device is locked: iOS
    /// refuses to open it (`EPERM`), which Foundation reports as having no permission to read it.
    static func isUnreadableWhileLocked(_ error: any Error) -> Bool {
        let error = error as NSError
        switch error.domain {
        case NSCocoaErrorDomain:
            return error.code == CocoaError.fileReadNoPermission.rawValue
        case NSPOSIXErrorDomain:
            return error.code == Int(EPERM)
        default:
            return false
        }
    }

    /// Clears the QuickType identity store and reloads the widgets, if a committed conversion, or turning the password
    /// back on, hadn't yet, then clears the journal. Call it once at launch, after `recoverAtLaunch()`, and after
    /// turning the password on. It's safe to repeat.
    ///
    /// If `clear` throws, the journal stays, so the next launch tries again.
    public func finishClearingSystemSurfaces(_ clear: @Sendable () async throws -> Void) async throws {
        try await finishSystemSurfaces(.clearingSystemSurfaces, clear)
    }

    /// Fills the QuickType identity store again from the vault and reloads the widgets, if turning the password off
    /// hadn't yet, then clears the journal. Call it once at launch, after `recoverAtLaunch()`, and after turning the
    /// password off. It's safe to repeat.
    ///
    /// If `sync` throws, the journal stays, so the next launch tries again.
    public func finishSyncingSystemSurfaces(_ sync: @Sendable () async throws -> Void) async throws {
        try await finishSystemSurfaces(.syncingSystemSurfaces, sync)
    }

    private func finishSystemSurfaces(
        _ step: VaultStorageState.Transition,
        _ work: @Sendable () async throws -> Void,
    ) async throws {
        let stateFile = VaultStorageStateFile(directory: directory, fileSystem: fileSystem)
        guard try stateFile.read().transition == step else { return }
        try await work()
        // Read again: an unlock may have raised the deadline meanwhile, or a change moved the journal on.
        try await stateFile.update { state in
            if state.transition == step {
                state.transition = nil
            }
        }
    }

    /// Deletes the encrypted file and its temp files, if the plain store is there to be the vault.
    ///
    /// - Parameter isJournaled: Whether the journal says a conversion was underway, which shows the plain store is
    ///   the vault, even an empty one. Without it, the encrypted file is only deleted if the plain store holds items:
    ///   a state file that's gone missing leaves the encrypted file looking like a stray, and a plain store could have
    ///   been made empty beside it since.
    func removeEncryptedFiles(isJournaled: Bool) throws {
        let contents = try fileSystem.contentsOfDirectory(at: directory)
        let encryptedFiles = contents.filter {
            $0.lastPathComponent == EncryptedVaultFile.fileName
                || $0.lastPathComponent.hasPrefix(EncryptedVaultFile.temporaryFilePrefix)
        }
        guard !encryptedFiles.isEmpty else { return }
        let plainStoreFile = PersistedLocalVaultStoreFactory.storeFileURLs(storageDirectory: directory)[0]
        // An in-memory plain store has no file to look for. Only the journal shows the conversion's encrypted file is
        // the only thing there: without it, the encrypted file might be the vault, with its state file lost.
        let isInMemoryConversion = plainStoreIsInMemory && isJournaled
        guard isInMemoryConversion || contents
            .contains(where: { $0.lastPathComponent == plainStoreFile.lastPathComponent })
        else {
            throw Failure.encryptedFileWithoutPlainStore
        }
        let hasEncryptedFile = encryptedFiles.contains { $0.lastPathComponent == EncryptedVaultFile.fileName }
        if hasEncryptedFile, !isJournaled {
            // Read-only, and only counted: nothing is written to the store, or made if it isn't a store at all. If it
            // can't be read, as before the device is first unlocked, nothing is deleted either.
            let itemCount = PersistedLocalVaultStoreFactory.storedItemCount(storageDirectory: directory) ?? 0
            guard itemCount > 0 else { throw Failure.encryptedFileWithoutPlainStore }
        }
        for url in encryptedFiles {
            try fileSystem.removeItem(at: url)
        }
        try? fileSystem.synchronizeDirectory(at: directory)
    }

    /// Deletes the plain store's files, its pending rehash files, and the named archives, each skipped if it's
    /// already gone: but only if the encrypted file is there, the size of one, and, if it can be read, with a header
    /// that reads.
    ///
    /// It goes by the size when the file can't be read, because the file can only be read while the device is
    /// unlocked, and the app can launch in the background while it's locked. The conversion verified the file before
    /// it committed, and nothing but a rekey or a save replaces it after that, both verified too. When it can be read,
    /// a header damaged since then shows the plain store may be the only copy that reads, so it stays.
    func deletePlainStore(archives: [String]) throws {
        let encryptedFile = EncryptedVaultFile(directory: directory, fileSystem: fileSystem)
        guard let size = try fileSystem.fileSize(of: encryptedFile.url), VaultSlotFile.isPossibleFileSize(size) else {
            throw Failure.plainStoreWithoutEncryptedFile
        }
        guard headerReadsOrCantBeRead(encryptedFile) else {
            throw Failure.plainStoreWithoutEncryptedFile
        }
        let urls = PersistedLocalVaultStoreFactory.storeFileURLs(storageDirectory: directory)
            + PersistedLocalVaultStoreFactory.pendingRehashFileURLs(storageDirectory: directory)
            + archives.map { directory.appending(path: $0) }
        for url in urls {
            try fileSystem.removeItem(at: url)
        }
        try? fileSystem.synchronizeDirectory(at: directory)
    }
}
