import Foundation

/// Turns encryption on, when the App Lock Password is first set: converts the plain SQLite store into an encrypted
/// vault, and switches the store session to it.
///
/// **Preconditions**, checked before anything changes or is derived:
///
/// - Encryption isn't on already, and no conversion is underway.
/// - The plain store opened normally, so it holds the whole vault.
/// - No phrases are waiting to be rehashed after a schema migration: they're plaintext, and would outlive the
///   conversion.
/// - Any archives of the plain store, set aside when it failed to open, are plaintext copies of the vault too. The
///   user has to agree to delete them.
/// - The vault fits the largest slot (`VaultEncryptionError.vaultTooLarge`).
///
/// **Steps.** Each is journaled in `vault-storage-state.json`, so launch recovery (`VaultStorageRecovery`) can finish
/// or undo a conversion the app was stopped in the middle of:
///
/// 1. Reads the plain store's backup password (`DeviceBackupSettings`), which asks the user to authenticate if one
///    is set, and resets the attempt counter, so a count left from before doesn't carry over to the new password.
/// 2. Takes `vault-slots.lock` and holds it until the commit. Journals `encrypting`, so the extensions stay away from
///    the plain store, and locks the store session, so the app's own writes finish first. An extension's write to
///    the plain store takes the lock too, and checks the journal once it has it (`GuardedPlainVaultStore`).
/// 3. Takes a snapshot of the plain store as records, field for field, including items that don't decode, and reads
///    the rest of its backup settings and its killphrase and search passphrase keyrings (`DevicePhraseKeyrings`).
/// 4. Calibrates the key derivation for this device, derives the password's key with a fresh salt, and builds the
///    file: the vault in a slot chosen at random, with ten duress slots, the backup settings and the keyrings, and
///    every other slot random.
/// 5. Writes it through a flushed temp file and verifies it before the rename: the whole unlock path with the
///    password has to open exactly that slot and nothing else, and decode to exactly the snapshot.
/// 6. Commits: journals the password mode, the device's unlock deadline, and the plain store's deletion. The
///    journal's rename is the commit point.
/// 7. Lets go of the plain store, and deletes its files, its pending rehash files and the confirmed archives. Then
///    deletes the plain store's backup settings and keyrings, which are the vault's own now. The file holds no other
///    vault, so none needs the keyrings.
/// 8. Clears the QuickType identity store and reloads the widgets, journaled so the next launch does it again if
///    the app stops first. Then it clears the journal, and switches the store session to the vault, unless the app
///    has locked meanwhile.
///
/// It asks for background time for all of it (`VaultBackgroundTime`), because it holds `vault-slots.lock`.
///
/// A failure before the commit undoes the conversion, once the journal on disk shows it didn't commit, and goes back
/// to the plain store. Nothing deletes the plain store before the encrypted vault is committed. See "Migration: plain
/// to encrypted" in `docs/on-device-encryption.md`.
public actor VaultEncryptionConverter {
    /// What the app does around a conversion, outside storage.
    public struct Hooks: Sendable {
        /// Lets go of the plain store once the conversion has committed, so its database closes before its files
        /// are deleted. The store session has already switched away from it.
        public var releasePlainStore: @Sendable () async -> Void
        /// Empties the QuickType identity store, which holds every visible code's issuer and account name. If it
        /// throws, the journal keeps the step, so the app's next launch empties it again.
        public var clearCredentialIdentities: @Sendable () async throws -> Void
        /// Reloads the widgets' timelines, so none keeps showing a code.
        public var reloadWidgets: @Sendable () async -> Void

        public init(
            releasePlainStore: @escaping @Sendable () async -> Void,
            clearCredentialIdentities: @escaping @Sendable () async throws -> Void,
            reloadWidgets: @escaping @Sendable () async -> Void,
        ) {
            self.releasePlainStore = releasePlainStore
            self.clearCredentialIdentities = clearCredentialIdentities
            self.reloadWidgets = reloadWidgets
        }
    }

    private let directory: URL
    private let fileSystem: any SlotFileSystem
    /// The plain store, until the conversion commits.
    private var plainStore: PersistedLocalVaultStore?
    /// Whether a conversion is underway: a second one is refused before it does anything.
    private var isConverting = false
    private let plainStoreOpenedNormally: Bool
    private let session: VaultStoreSession
    private let archives: any VaultStoreArchiving
    private let attemptCounter: AppLockPasswordAttemptCounter
    private let hooks: Hooks
    private let backgroundTime: VaultBackgroundTime
    private let calibrate: @Sendable () throws -> AppLockKeyDerivationCalibration
    /// Stamps the new vault's key wrap.
    private let wrapStamper: any VaultWrapStamping
    /// The plain store's backup settings, which become the real vault's own.
    private let deviceBackupSettings: any DeviceBackupSettingsMoving
    /// The plain store's killphrase and search passphrase keyrings, which become the real vault's own.
    private let devicePhraseKeyrings: DevicePhraseKeyrings

    /// - Parameters:
    ///   - directory: The vault's storage directory, where the plain store is and the encrypted file will be.
    ///   - plainStore: The plain store, which `session` reads and writes now.
    ///   - plainStoreOpenedNormally: Whether the plain store opened without being set aside, rather than as an
    ///     empty fallback.
    ///   - archives: The archives of the plain store, set aside when it failed to open.
    ///   - backgroundTime: Keeps the app running until the conversion has finished: `.application` in the app.
    ///   - deviceBackupSettings: The plain store's backup settings: moved into the real vault, then deleted.
    ///   - devicePhraseKeyrings: The plain store's killphrase and search passphrase keyrings: moved into the real
    ///     vault, then deleted.
    ///   - calibration: The key derivation's parameters, if not calibrated on this device as the password is set.
    public init(
        directory: URL,
        plainStore: PersistedLocalVaultStore,
        plainStoreOpenedNormally: Bool,
        session: VaultStoreSession,
        archives: any VaultStoreArchiving,
        attemptCounter: AppLockPasswordAttemptCounter,
        deviceBackupSettings: any DeviceBackupSettingsMoving,
        devicePhraseKeyrings: DevicePhraseKeyrings,
        hooks: Hooks,
        backgroundTime: VaultBackgroundTime,
        calibration: AppLockKeyDerivationCalibration? = nil,
    ) {
        self.init(
            directory: directory,
            fileSystem: LiveSlotFileSystem(),
            plainStore: plainStore,
            plainStoreOpenedNormally: plainStoreOpenedNormally,
            session: session,
            archives: archives,
            attemptCounter: attemptCounter,
            hooks: hooks,
            backgroundTime: backgroundTime,
            calibrate: { try calibration ?? AppLockKeyDerivationCalibrator().calibrate() },
            wrapStamper: VaultDeviceWrapStamper(),
            deviceBackupSettings: deviceBackupSettings,
            devicePhraseKeyrings: devicePhraseKeyrings,
        )
    }

    init(
        directory: URL,
        fileSystem: any SlotFileSystem,
        plainStore: PersistedLocalVaultStore,
        plainStoreOpenedNormally: Bool,
        session: VaultStoreSession,
        archives: any VaultStoreArchiving,
        attemptCounter: AppLockPasswordAttemptCounter,
        hooks: Hooks,
        backgroundTime: VaultBackgroundTime = .none,
        calibrate: @escaping @Sendable () throws -> AppLockKeyDerivationCalibration,
        wrapStamper: any VaultWrapStamping,
        deviceBackupSettings: any DeviceBackupSettingsMoving,
        devicePhraseKeyrings: DevicePhraseKeyrings,
    ) {
        self.directory = directory
        self.fileSystem = fileSystem
        self.plainStore = plainStore
        self.plainStoreOpenedNormally = plainStoreOpenedNormally
        self.session = session
        self.archives = archives
        self.attemptCounter = attemptCounter
        self.hooks = hooks
        self.backgroundTime = backgroundTime
        self.calibrate = calibrate
        self.wrapStamper = wrapStamper
        self.deviceBackupSettings = deviceBackupSettings
        self.devicePhraseKeyrings = devicePhraseKeyrings
    }
}

/// Why encryption couldn't be turned on. Each leaves the plain store as it was.
public enum VaultEncryptionError: Error, Equatable, Sendable {
    /// Encryption is on already, or a conversion is underway.
    case alreadyEncrypted
    /// The plain store didn't open normally, so it might not hold the whole vault.
    case plainStoreDidNotOpen
    /// Phrases from an older version of the app are still waiting to be rehashed, in plaintext, and would outlive
    /// the conversion.
    case pendingRehashes
    /// There are archives of the plain store, which are plaintext copies of the vault, and the user hasn't agreed
    /// to delete them.
    case archivesNeedDeleting
    /// The vault is too large for the largest slot of the encrypted file.
    case vaultTooLarge
}

// MARK: - Converting

extension VaultEncryptionConverter {
    /// Converts the plain store into an encrypted vault that `password` opens, and switches the store session to
    /// it.
    ///
    /// It takes a couple of seconds: calibrating, then deriving the key twice, once to write and once to verify.
    ///
    /// - Parameters:
    ///   - password: The new App Lock Password.
    ///   - deletingArchives: Whether the user has agreed to delete the plain store's archives, if there are any.
    /// - Throws: `VaultEncryptionError` if a precondition isn't met, or whatever stopped the conversion. The plain
    ///   store is then still the vault, and the session reads and writes it again, unless the journal on disk can't
    ///   be read to confirm the conversion didn't commit: then the session stays locked, and the next launch decides.
    public func encrypt(password: String, deletingArchives: Bool) async throws {
        // Checked before the first suspension, so two conversions can't overlap.
        guard !isConverting, plainStore != nil else { throw VaultEncryptionError.alreadyEncrypted }
        isConverting = true
        defer { isConverting = false }
        try await backgroundTime.whileRunning {
            let committed = try await commit(password: password, deletingArchives: deletingArchives)
            // Nothing here holds the plain store any more, so letting go of it closes its database before its files
            // are deleted.
            await finish(committed)
        }
    }

    /// What a committed conversion leaves to finish.
    private struct Committed: Sendable {
        var file: EncryptedVaultFile
        var converted: Converted
        var archiveNames: [String]
        var lockEpoch: Int
    }

    /// Converts the plain store and commits the encrypted vault, or undoes it all and throws. It holds the plain store
    /// only until then.
    private func commit(password: String, deletingArchives: Bool) async throws -> Committed {
        guard let plainStore else { throw VaultEncryptionError.alreadyEncrypted }
        let stateFile = VaultStorageStateFile(directory: directory, fileSystem: fileSystem)
        guard try stateFile.read() == .plain else { throw VaultEncryptionError.alreadyEncrypted }
        guard plainStoreOpenedNormally else { throw VaultEncryptionError.plainStoreDidNotOpen }
        guard try pendingRehashesAreEmpty() else { throw VaultEncryptionError.pendingRehashes }
        let archiveNames = archives.archives().map(\.url.lastPathComponent)
        guard archiveNames.isEmpty || deletingArchives else { throw VaultEncryptionError.archivesNeedDeleting }
        guard try await Self.fitsTheLargestSlot(plainStore.recordState()) else {
            throw VaultEncryptionError.vaultTooLarge
        }
        // Read first, because reading the backup password asks the user to authenticate: if they don't, nothing has
        // changed. The rest of the backup settings are read once the session has locked, below, so none saved while
        // the user authenticates is lost.
        let backupPassword = try await deviceBackupSettings.readBackupPassword()
        try await attemptCounter.reset()

        // Held from the journal to the commit. An extension's write to the plain store takes it too, and checks the
        // mode once it has it, so none can land in the plain store after the snapshot (`GuardedPlainVaultStore`).
        let file = EncryptedVaultFile(directory: directory, fileSystem: fileSystem)
        let held = try await file.lockUntilReleased()
        var wroteEncryptedFile = false
        let converted: Converted
        let lockEpoch: Int
        do {
            try stateFile.write(VaultStorageState(mode: .plain, transition: .encrypting))
            lockEpoch = await session.lock()
            // Nothing saves the plain store's settings once the session has locked (`OpenVaultBackupSettings`).
            var backupSettings = await deviceBackupSettings.read(backupPassword: backupPassword)
            // Only the plain store's configuration is upgraded, once, to start its list of backup files empty
            // (`AutoBackupServiceImpl`): a vault's is never touched, as the folder could hold another vault's.
            backupSettings.autoBackup.backupFilenamesAreComplete = true
            // Read once the session has locked too, so none a restore adds meanwhile is left behind. Without them,
            // nothing is converted: the plain store's phrases would stop working.
            let keyrings = try await devicePhraseKeyrings.loadForMoving()
            converted = try await convert(
                plainStore,
                backupSettings: backupSettings,
                keyrings: keyrings,
                password: password,
            )
            guard try held.locked.read() == nil else { throw VaultEncryptionError.alreadyEncrypted }
            try held.locked.write(converted.file) { written in
                try Self.verify(written, opens: converted.state, inSlot: converted.slot.index, password: password)
            }
            wroteEncryptedFile = true
            // The commit: once this rename is done, the encrypted vault is the vault.
            try stateFile.write(VaultStorageState(
                mode: .password,
                transition: .deletingPlainStore(archives: archiveNames),
                unlockDeadline: converted.unlockDeadline,
            ))
        } catch {
            await undo(
                stateFile: stateFile,
                held: held,
                wroteEncryptedFile: wroteEncryptedFile,
                plainStore: plainStore,
            )
            held.release()
            throw error
        }
        held.release()
        self.plainStore = nil
        return Committed(file: file, converted: converted, archiveNames: archiveNames, lockEpoch: lockEpoch)
    }

    /// Lets go of the plain store and deletes it, clears the system surfaces, then switches the session to the vault.
    private func finish(_ committed: Committed) async {
        let (file, converted, archiveNames) = (committed.file, committed.converted, committed.archiveNames)
        let stateFile = VaultStorageStateFile(directory: directory, fileSystem: fileSystem)
        await hooks.releasePlainStore()
        var deletedPlainStore = false
        do {
            try VaultStorageRecovery(directory: directory, fileSystem: fileSystem)
                .deletePlainStore(archives: archiveNames)
            // Updated rather than written whole from here on: an unlock attempt can raise the deadline meanwhile.
            try await stateFile.update { $0.transition = .clearingSystemSurfaces }
            deletedPlainStore = true
        } catch {
            // The journal still says to delete the plain store, so the next launch finishes it, then clears the
            // system surfaces again.
        }
        // They're the real vault's now. If deleting them fails, the next launch deletes them (`VaultRoot`).
        try? await deviceBackupSettings.delete()
        // So are the keyrings. If deleting them fails, they stay as a copy only a vault without keyrings of its own
        // would read (`OpenVaultPhraseKeyrings`), and the file holds none.
        try? await devicePhraseKeyrings.delete()
        let clearedCredentialIdentities = (try? await hooks.clearCredentialIdentities()) != nil
        await hooks.reloadWidgets()
        if deletedPlainStore, clearedCredentialIdentities {
            // If this fails, the next launch clears the surfaces again, which does no harm.
            _ = try? await stateFile.update { state in
                if state.transition == .clearingSystemSurfaces {
                    state.transition = nil
                }
            }
        }
        // If the app locked while converting, it stays locked: the vault opens with the password.
        let store = EncryptedVaultStore(
            file: file,
            slot: converted.slot,
            state: converted.state,
            wrapStamper: wrapStamper,
        )
        _ = await session.switchTo(.unlocked(store), unlessLockedSince: committed.lockEpoch)
    }

    private struct Converted: Sendable {
        var file: VaultSlotFile
        var slot: VaultSlotFile.OpenedSlot
        var state: VaultRecordState
        var unlockDeadline: Duration
    }

    /// Takes the snapshot and builds the encrypted file in memory.
    private func convert(
        _ plainStore: PersistedLocalVaultStore,
        backupSettings: VaultBackupSettings,
        keyrings: VaultPhraseKeyrings,
        password: String,
    ) async throws -> Converted {
        let realSlot = Int.random(in: VaultSlotFile.slotIndices)
        var state = try await plainStore.recordState()
        state.vault.duressSlots = VaultDuressSlots.forFirstVault(inSlot: realSlot)
        state.vault.settings = backupSettings
        state.vault.keyrings = keyrings
        // Checked again: the vault could have grown since the precondition was checked.
        guard try Self.fitsTheLargestSlot(state) else { throw VaultEncryptionError.vaultTooLarge }
        var payload = try EncryptedVaultPayload.encode(state)
        defer { SlotRandom.wipe(&payload.data) }

        let calibrate = calibrate
        let wrapStamper = wrapStamper
        let (calibration, file, slot) = try await Task.detached(priority: .userInitiated) { [payload] in
            let calibration = try calibrate()
            var file = try VaultSlotFile(kdfParameters: calibration.parameters)
            let key = try file.header.passwordKey(for: password)
            // Later than any wrap this device has made before, whatever the clock says (`VaultWrapStamping`).
            let wrappedAt = try wrapStamper.nextWrapStamp(rewrapping: .distantPast)
            let slot = try file.createVault(inSlot: realSlot, rootKey: key, payload: payload, wrappedAt: wrappedAt)
            return (calibration, file, slot)
        }.value
        return Converted(file: file, slot: slot, state: state, unlockDeadline: calibration.unlockDeadline)
    }

    /// Goes back to the plain store after a conversion that didn't commit.
    ///
    /// It only goes back once the journal on disk shows the conversion didn't commit, and only deletes the encrypted
    /// file if this conversion wrote it. If the journal can't be read, the session stays locked, and the next
    /// launch's recovery decides from what's on disk. If deleting the file or the journal fails, the journal still
    /// says `encrypting`, which recovery undoes the same way, keeping the plain store.
    private func undo(
        stateFile: VaultStorageStateFile,
        held: EncryptedVaultFile.HeldLock,
        wroteEncryptedFile: Bool,
        plainStore: PersistedLocalVaultStore,
    ) async {
        guard let onDisk = try? stateFile.read(), onDisk.mode == .plain else { return }
        let removed = wroteEncryptedFile ? (try? held.locked.removeFile()) != nil : true
        if removed {
            try? stateFile.write(.plain)
        }
        await session.switchTo(.plain(plainStore))
    }

    private func pendingRehashesAreEmpty() throws -> Bool {
        let killphrases = PendingKillphraseRehashStore(
            fileURL: PendingKillphraseRehashStore.defaultURL(storeDirectory: directory),
        )
        let searchPassphrases = PendingSearchPassphraseRehashStore(
            fileURL: PendingSearchPassphraseRehashStore.defaultURL(storeDirectory: directory),
        )
        return try killphrases.read().isEmpty && searchPassphrases.read().isEmpty
    }

    /// Whether the vault fits the largest slot, once encoded and compressed as a save would.
    private static func fitsTheLargestSlot(_ state: VaultRecordState) throws -> Bool {
        var payload = try EncryptedVaultPayload.encode(state)
        defer { SlotRandom.wipe(&payload.data) }
        guard payload.data.count <= VaultSlotFile.maximumPayloadLength else { return false }
        var compressed = try VaultSlotCompression.lzfse.compress(payload.data)
        defer { SlotRandom.wipe(&compressed) }
        return compressed.count <= VaultSlotFile.payloadCapacity(slotSize: VaultSlotFile.maximumSlotSize)
    }

    /// Unlocks the written file as `VaultUnlockService` does, deriving the key again from the password and the
    /// file's header, and requires it to open that one slot and decode to exactly the snapshot.
    private static func verify(
        _ written: VaultSlotFile,
        opens state: VaultRecordState,
        inSlot index: Int,
        password: String,
    ) throws {
        let work = LiveVaultUnlockWork()
        let key = try work.passwordKey(for: password, header: written.header)
        let opened = VaultSlotFile.slotIndices.compactMap { work.openKeyBox($0, in: written, with: key) }
        guard opened.map(\.index) == [index],
              try EncryptedVaultPayload.decode(slot: opened[0], in: written) == state
        else {
            throw EncryptedVaultStoreError.verificationFailed
        }
    }
}
