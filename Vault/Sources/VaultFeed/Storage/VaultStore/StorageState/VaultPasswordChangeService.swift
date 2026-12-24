import Foundation

/// Changes the open vault's App Lock Password, or turns it off and back on, and makes duress vaults from it.
///
/// - **Change** (`changePassword(current:new:)`): checks the current password, derives the new one's key with the
///   file's salt, and rekeys the vault's slot. The rename is atomic, so either password works afterwards, never
///   neither: there's nothing to journal.
/// - **Turn off** (`turnOffPassword(current:)`): checks the current password, makes a new device key, journals
///   `turningOff`, rekeys the slot to the device key, and settles the `deviceKey` mode. The file becomes readable
///   after the first unlock, like the plain store, so the widgets can read it (VAULT-50). The vault's killphrase and
///   search passphrase keyrings move from its payload to the keychain (`DevicePhraseKeyrings`): stored there first,
///   then taken out of the payload in the rekey's own write, so they're never only in a file the device key opens.
/// - **Turn back on** (`turnOnPassword(_:)`), from the `deviceKey` mode: journals `turningOn`, rekeys the slot to the
///   new password (same salt), settles the `password` mode, and deletes the device key. The keyrings move back into
///   the payload in the rekey's write, and only then are they deleted from the keychain. A vault whose password was
///   turned off before vaults kept their own takes a copy of this device's keyrings instead, which stay.
/// - **Erasing after failed passwords** (`setErasesAfterFailedPasswords(_:current:)`, VAULT-34): checks the current
///   password, and turns it on or off. It's a setting of the device, not of a vault, so the open vault's own password
///   changes it, a duress vault's included. Turning the password off, or back on, turns it off.
/// - **Make a duress vault** (`makeDuressVault(current:password:)`, VAULT-23): checks the current password, refuses
///   a new one equal to it, and makes the duress vault (`EncryptedVaultStore.makeDuressVault(password:)`).
///
/// No check tries the attempt that would make the erase threshold's wrong password in a row
/// (`.onlyAtTheLockScreen`): that one is only ever tried at the lock screen.
///
/// Every rekey gives the vault a new data key and seals its payload again (`VaultSlotFile.rekey`), and changes only
/// the open vault's slot: from a duress vault it behaves exactly the same, and never touches another. Its wrap time
/// is stamped by the store's `VaultWrapStamping`, never read from the clock directly. It runs as a call underway on
/// the store session, so locking waits for it, and nothing starts once the vault has locked.
///
/// Checking the current password is an attempt like unlocking (`VaultUnlockService.checkPassword(_:opensSlot:)`):
/// counted, held to the deadline, and a password that opens another vault is simply wrong. A new password that
/// happens to open another slot is accepted without a word, as the design's "Same passwords" requires.
///
/// A turn off or on settles its mode by trying the device key on every slot, as launch recovery does
/// (`VaultStorageRecovery`), so what's recorded is what the file holds. If that can't be saved, the journal stays:
/// unlocking with a password is refused without counting until it's settled, which the next change, the app's
/// password service or the next launch does.
///
/// Each asks for background time (`VaultBackgroundTime`), because rekeying holds `vault-slots.lock`.
///
/// **System surfaces.** Once a turn off or on has settled, the widgets, QuickType and AutoFill catch up with the new
/// mode through `Hooks`: turning it off fills QuickType again from the vault, turning it on empties it, and both
/// reload the widgets. Settling journals the step, so if the app stops first, or the hook fails, the next launch runs
/// it again (`VaultStorageRecovery.finishSyncingSystemSurfaces(_:)`, `finishClearingSystemSurfaces(_:)`).
///
/// See "Turning the password off, and why it doesn't convert back" in `docs/on-device-encryption.md`.
public actor VaultPasswordChangeService {
    /// What the app does outside storage once the password is off or on.
    public struct Hooks: Sendable {
        /// Fills the QuickType identity store from the vault, now the password is off, and reloads the widgets.
        public var passwordDidTurnOff: @Sendable () async throws -> Void
        /// Empties the QuickType identity store, now the password is on, and reloads the widgets.
        public var passwordDidTurnOn: @Sendable () async throws -> Void

        public init(
            passwordDidTurnOff: @escaping @Sendable () async throws -> Void,
            passwordDidTurnOn: @escaping @Sendable () async throws -> Void,
        ) {
            self.passwordDidTurnOff = passwordDidTurnOff
            self.passwordDidTurnOn = passwordDidTurnOn
        }
    }

    private let directory: URL
    private let fileSystem: any SlotFileSystem
    private let session: VaultStoreSession
    private let unlockService: VaultUnlockService
    private let attemptCounter: AppLockPasswordAttemptCounter
    private let deviceKeyStore: any VaultDeviceKeyStoring
    private let settings: AppLockSettingsStore
    private let phraseKeyrings: DevicePhraseKeyrings
    private let backgroundTime: VaultBackgroundTime
    private let hooks: Hooks
    private var isChanging = false

    /// - Parameters:
    ///   - settings: The app lock's settings, with erasing after failed passwords.
    ///   - phraseKeyrings: The killphrase and search passphrase keyrings in the keychain, where turning the password
    ///     off moves the vault's.
    ///   - backgroundTime: Keeps the app running until a change has finished: `.application` in the app.
    ///   - hooks: Brings the widgets, QuickType and AutoFill up to date with the password turned off or on.
    public init(
        directory: URL,
        session: VaultStoreSession,
        unlockService: VaultUnlockService,
        attemptCounter: AppLockPasswordAttemptCounter,
        deviceKeyStore: any VaultDeviceKeyStoring = VaultDeviceKeychainStore(),
        settings: AppLockSettingsStore,
        phraseKeyrings: DevicePhraseKeyrings,
        backgroundTime: VaultBackgroundTime,
        hooks: Hooks,
    ) {
        self.init(
            directory: directory,
            fileSystem: LiveSlotFileSystem(),
            session: session,
            unlockService: unlockService,
            attemptCounter: attemptCounter,
            deviceKeyStore: deviceKeyStore,
            settings: settings,
            phraseKeyrings: phraseKeyrings,
            backgroundTime: backgroundTime,
            hooks: hooks,
        )
    }

    init(
        directory: URL,
        fileSystem: any SlotFileSystem,
        session: VaultStoreSession,
        unlockService: VaultUnlockService,
        attemptCounter: AppLockPasswordAttemptCounter,
        deviceKeyStore: any VaultDeviceKeyStoring,
        settings: AppLockSettingsStore,
        phraseKeyrings: DevicePhraseKeyrings,
        backgroundTime: VaultBackgroundTime = .none,
        hooks: Hooks = Hooks(passwordDidTurnOff: {}, passwordDidTurnOn: {}),
    ) {
        self.directory = directory
        self.fileSystem = fileSystem
        self.session = session
        self.unlockService = unlockService
        self.attemptCounter = attemptCounter
        self.deviceKeyStore = deviceKeyStore
        self.settings = settings
        self.phraseKeyrings = phraseKeyrings
        self.backgroundTime = backgroundTime
        self.hooks = hooks
    }
}

/// How changing the password, or turning it off, turned out.
public enum VaultPasswordChangeResult: Equatable, Sendable {
    /// Done: the password is changed, off or back on, erasing after failed passwords is on or off, or the duress vault
    /// is made.
    case changed
    /// The current password wasn't the open vault's. It counted as a wrong attempt, and nothing changed.
    ///
    /// - reachesEraseThreshold: As for unlocking (`VaultUnlockResult.wrongPassword(reachesEraseThreshold:)`): a
    ///   wrong current password counts towards the erase after too many, if the user has turned it on. Never show it.
    case wrongPassword(reachesEraseThreshold: Bool)
    /// The user has to wait this long after their last wrong attempts. Nothing was tried or changed.
    case mustWait(Duration)
    /// The check would have been the erase threshold's attempt in a row, which is only ever tried at the lock screen,
    /// erasing on or off. Nothing was tried, counted or changed.
    case onlyAtTheLockScreen
}

public enum VaultPasswordChangeError: Error, Equatable, Sendable {
    /// The new password is the same as the current one.
    case newPasswordMatchesCurrent
    /// The password isn't on, so it can't be changed or turned off.
    case passwordIsNotOn
    /// The password isn't off after being on, so it can't be turned back on.
    case passwordIsNotOff
    /// No encrypted vault is open.
    case noOpenVault
    /// Another change is still underway.
    case changeUnderway
}

// MARK: - Operations

extension VaultPasswordChangeService {
    public func changePassword(current: String, new: String) async throws -> VaultPasswordChangeResult {
        try await whileChanging {
            guard Self.normalized(current) != Self.normalized(new) else {
                throw VaultPasswordChangeError.newPasswordMatchesCurrent
            }
            let vault = try await openVault(inMode: .password, orThrow: .passwordIsNotOn)
            if let refused = try await check(current, opens: vault.store) {
                return refused
            }
            let key = try await passwordKey(for: new)
            try await session.whileUnlocked(vault.store, since: vault.lockEpoch) {
                try await vault.store.rekey(to: key, protection: EncryptedVaultFile.protection(for: .password))
            }
            return .changed
        }
    }

    public func turnOffPassword(current: String) async throws -> VaultPasswordChangeResult {
        try await whileChanging {
            let vault = try await openVault(inMode: .password, orThrow: .passwordIsNotOn)
            if let refused = try await check(current, opens: vault.store) {
                return refused
            }
            let deviceKeyStore = deviceKeyStore
            let phraseKeyrings = phraseKeyrings
            // The keyrings are kept in the keychain before the rekey takes them out of the payload, in its own write.
            let keyrings = EncryptedVaultStore.KeyringsMove.out { keyrings in
                if let keyrings {
                    try await phraseKeyrings.storePasswordOffKeyrings(keyrings)
                } else {
                    // A vault made before vaults kept their own uses this device's keyrings, with the password off
                    // too, and never the keyrings another vault left while the password was off.
                    try await phraseKeyrings.deletePasswordOffKeyrings()
                }
            }
            try await rekey(vault, journaling: .turningOff, becoming: .deviceKey, keyrings: keyrings) {
                try .device(deviceKeyStore.makeNewDeviceKey())
            }
            // Erasing after failed passwords means nothing without one. Attempted, not required: the password is off
            // by now, and turning it on again turns erasing off before anything else.
            try? settings.setErasesAfterFailedPasswords(false)
            return .changed
        }
    }

    /// Turns the password back on, from the `deviceKey` mode, as `password`. The current vault is open already, and
    /// device authentication opened it, so there's no current password to check.
    ///
    /// It resets the attempt counter on device authentication alone. That's accepted (MANIFESTO C4): with the password
    /// off, device authentication opens the vault anyway, so the count guards nothing a coercer couldn't already open,
    /// and a count left from before mustn't carry over to the new password.
    public func turnOnPassword(_ password: String) async throws {
        try await whileChanging {
            let vault = try await openVault(inMode: .deviceKey, orThrow: .passwordIsNotOff)
            // A password turned back on starts with erasing off, as a new one does. Turned off first, as it means
            // nothing while the password is off, so the password is never back on with it left on.
            try settings.setErasesAfterFailedPasswords(false)
            try await attemptCounter.reset()
            let key = try await passwordKey(for: password)
            // The vault's keyrings, as turning the password off left them. A vault turned off before vaults kept
            // their own takes a copy of this device's, which other vaults made then may still need.
            let passwordOffKeyrings = try await phraseKeyrings.passwordOffKeyrings()
            let keyrings = if let passwordOffKeyrings {
                passwordOffKeyrings
            } else {
                try await phraseKeyrings.copiesForAVault()
            }
            // Settling deletes the device key, once it's shown to open nothing.
            try await rekey(vault, journaling: .turningOn, becoming: .password, keyrings: .in(keyrings)) { key }
            if passwordOffKeyrings != nil {
                // They're in the payload now. If deleting them fails, the next turn off replaces them.
                try? await phraseKeyrings.deletePasswordOffKeyrings()
            }
        }
    }

    /// Turns erasing after failed passwords on or off (VAULT-34), once `current` is shown to be the open vault's
    /// password: the same counted check, held to the deadline, as changing the password. It's a setting of the device,
    /// so it works the same from every vault, and a duress vault's own password turns it on or off for every vault
    /// (MANIFESTO.md C2). See "Consequences to accept" in `docs/on-device-encryption.md`.
    ///
    /// A wrong password counts toward an erase like any other, but this never erases: the vault is open. Only the
    /// lock screen erases (`AppLockPasswordUnlocker`). If the setting can't be stored, this throws, and it's as it was.
    public func setErasesAfterFailedPasswords(
        _ erases: Bool,
        current: String,
    ) async throws -> VaultPasswordChangeResult {
        try await whileChanging {
            let vault = try await openVault(inMode: .password, orThrow: .passwordIsNotOn)
            if let refused = try await check(current, opens: vault.store) {
                return refused
            }
            try settings.setErasesAfterFailedPasswords(erases)
            return .changed
        }
    }

    /// Makes a duress vault from the open vault, for `password`, once `current` is shown to be the open vault's own
    /// password: the same counted check, held to the deadline, as changing the password, and never the attempt that
    /// would make the erase threshold's in a row.
    ///
    /// Once the check has passed, a new password equal to `current`, once both are in Unicode's composed form, is
    /// refused (`VaultDuressVaultError.matchesAppLockPassword`). It's the only one refused, and the refusal is the same
    /// in every vault. One that happens to open another vault is accepted without a word, as the design's "Same
    /// passwords" requires: nothing is tried against any other slot.
    ///
    /// A vault that opened without some records is refused (`VaultDuressVaultError.changesNotAllowedYet`) until the
    /// user allows changes to it, which remove the copy of it set aside: this does, then forgets that it opened part
    /// way.
    ///
    /// - Throws: `VaultDuressVaultError` if it's refused or can't be made, or what making it threw. The file is
    ///   unchanged then, except that it may no longer say the vault opened part way.
    public func makeDuressVault(current: String, password: String) async throws -> VaultPasswordChangeResult {
        try await whileChanging {
            let vault = try await openVault(inMode: .password, orThrow: .passwordIsNotOn)
            if let refused = try await check(current, opens: vault.store) {
                return refused
            }
            guard Self.normalized(current) != Self.normalized(password) else {
                throw VaultDuressVaultError.matchesAppLockPassword
            }
            // A vault that opened part way keeps the copy of it set aside until the user allows changes to it.
            let openedPartWay = await vault.store.unreadableRecords != nil
            if openedPartWay, await !session.allowsRemovingTheCopySetAside(from: vault.store) {
                throw VaultDuressVaultError.changesNotAllowedYet
            }
            // It replaces the duress vault made before, if any, which a copy set aside could still hold (MANIFESTO
            // C6), so the copies go first, every time, whether or not there are any.
            let copies = VaultSetAsideCopies(
                directory: directory,
                fileSystem: fileSystem,
                deviceKeyStore: deviceKeyStore,
            )
            try copies.removeAll()
            try await session.whileUnlocked(vault.store, since: vault.lockEpoch) {
                if openedPartWay {
                    // The copy that held what it opened without is gone.
                    try await vault.store.forgetItOpenedPartWay()
                }
                try await vault.store.makeDuressVault(password: password)
            }
            return .changed
        }
    }

    /// Settles a turn off or on that couldn't record how it ended, from what the device key opens, as launch
    /// recovery does. The app's password service calls it when unlocking with a password is refused because one is
    /// pending (`VaultUnlockError.passwordChangeUnsettled`), then tries again. The change operations settle one
    /// themselves before they start.
    ///
    /// - Returns: How the vault is stored now.
    /// - Throws: `VaultStorageRecovery.Failure.fileUnreadableWhileLocked` if the device is locked, or
    ///   `VaultPasswordChangeError.changeUnderway`.
    public func settleInterruptedChange() async throws -> VaultStorageState.Mode {
        try await whileChanging {
            let mode = try await recovery.settleTurningThePasswordOffOrOn()
            await catchUpSystemSurfaces()
            return mode
        }
    }
}

// MARK: - Steps

extension VaultPasswordChangeService {
    /// How many times settling a turn off or on is tried, before it's left for the unlock path or the next launch.
    static let settleAttempts = 3

    /// The vault the session has open, and the `lockEpoch` it was open in.
    private struct OpenVault {
        var store: EncryptedVaultStore
        var lockEpoch: Int
    }

    private var stateFile: VaultStorageStateFile {
        VaultStorageStateFile(directory: directory, fileSystem: fileSystem)
    }

    private var recovery: VaultStorageRecovery {
        VaultStorageRecovery(directory: directory, fileSystem: fileSystem, deviceKeyStore: deviceKeyStore)
    }

    private func whileChanging<T: Sendable>(_ body: () async throws -> T) async throws -> T {
        guard !isChanging else { throw VaultPasswordChangeError.changeUnderway }
        isChanging = true
        defer { isChanging = false }
        return try await backgroundTime.whileRunning(body)
    }

    /// The open vault, if the vault is stored in `mode`. A turn off or on that couldn't record how it ended is settled
    /// first, and the system surfaces caught up with it.
    private func openVault(
        inMode mode: VaultStorageState.Mode,
        orThrow error: VaultPasswordChangeError,
    ) async throws -> OpenVault {
        var state = try stateFile.read()
        if state.isTurningThePasswordOffOrOn {
            _ = try await recovery.settleTurningThePasswordOffOrOn()
            await catchUpSystemSurfaces()
            state = try stateFile.read()
        }
        guard state.mode == mode, state.isSettled else { throw error }
        guard let (store, lockEpoch) = await session.unlockedStore else {
            throw VaultPasswordChangeError.noOpenVault
        }
        return OpenVault(store: store, lockEpoch: lockEpoch)
    }

    /// Checks the password against the open vault's slot, as an attempt. `nil` if it's right.
    private func check(
        _ password: String,
        opens store: EncryptedVaultStore,
    ) async throws -> VaultPasswordChangeResult? {
        switch try await unlockService.checkPassword(password, opensSlot: store.slotIndex) {
        case .right: nil
        case let .wrong(reachesEraseThreshold): .wrongPassword(reachesEraseThreshold: reachesEraseThreshold)
        case let .mustWait(remaining): .mustWait(remaining)
        case .stoppedBeforeEraseThreshold: .onlyAtTheLockScreen
        }
    }

    /// The password's key with this file's Argon2id parameters and salt, derived off the actor.
    private func passwordKey(for password: String) async throws -> VaultSlotRootKey {
        guard let (header, _) = try EncryptedVaultFile(directory: directory, fileSystem: fileSystem).readHeader() else {
            throw EncryptedVaultStoreError.fileMissing
        }
        return try await Task.detached(priority: .userInitiated) {
            try header.passwordKey(for: password)
        }.value
    }

    /// Journals the change of mode, rekeys the vault's slot to the key `rootKey` makes, moving its keyrings as
    /// `keyrings` says in the same write, then settles the mode from what the file holds, as launch recovery would if
    /// the app stopped now, rather than from what the rekey reported. So a rekey that failed leaves the mode as it
    /// was, and one that worked moves it on.
    ///
    /// All of it runs as a call underway on the session, so a lock waits for it, and nothing starts if the vault has
    /// locked since it was opened. If settling can't save the state, it's tried again, and after that the journal is
    /// left for the unlock path, which refuses a password without counting it until it's settled, or the next launch.
    private func rekey(
        _ vault: OpenVault,
        journaling transition: VaultStorageState.Transition,
        becoming mode: VaultStorageState.Mode,
        keyrings: EncryptedVaultStore.KeyringsMove,
        to rootKey: @escaping @Sendable () throws -> VaultSlotRootKey,
    ) async throws {
        let stateFile = stateFile
        let recovery = recovery
        do {
            try await session.whileUnlocked(vault.store, since: vault.lockEpoch) {
                let key = try rootKey()
                try await stateFile.update { state in
                    state.headerDigest = try headerDigestToJournal(for: transition)
                    state.transition = transition
                }
                var rekeyError: (any Error)?
                do {
                    try await vault.store.rekey(
                        to: key,
                        protection: EncryptedVaultFile.protection(for: mode),
                        keyrings: keyrings,
                    )
                } catch {
                    rekeyError = error
                }
                var attempts = 0
                while attempts < Self.settleAttempts, (try? await recovery.settleTurningThePasswordOffOrOn()) == nil {
                    attempts += 1
                }
                if let rekeyError {
                    throw rekeyError
                }
            }
        } catch {
            // Settling journals the surfaces for whichever mode it landed in, even when the rekey failed.
            await catchUpSystemSurfaces()
            throw error
        }
        await catchUpSystemSurfaces()
    }

    /// The digest of the encrypted file's header, for the journal. Run it holding `vault-slots.lock`.
    ///
    /// Turning the password back on, the header has to be shown to be intact first, by the device key opening a slot.
    /// Otherwise a header damaged since the vault opened would be journaled as if it were right, and settling would
    /// delete the only key to the vault. The rekey would fail then anyway.
    ///
    /// - Throws: `EncryptedVaultStoreError.slotLost` if there's a device key and it opens nothing.
    private nonisolated func headerDigestToJournal(for transition: VaultStorageState.Transition) throws -> Data {
        let url = EncryptedVaultFile(directory: directory, fileSystem: fileSystem).url
        guard let bytes = try fileSystem.contents(of: url) else { throw EncryptedVaultStoreError.fileMissing }
        let contents = try VaultSlotFile(repairingTheHeaderOf: bytes)
        if transition == .turningOn, let key = try deviceKeyStore.deviceKey() {
            let opensASlot = VaultSlotFile.slotIndices
                .contains { (try? contents.openSlot($0, with: .device(key))) != nil }
            guard opensASlot else { throw EncryptedVaultStoreError.slotLost }
        }
        return contents.header.authenticatedDigest
    }

    /// Brings the widgets, QuickType and AutoFill up to date with the mode settling landed in. If a hook fails, the
    /// journal keeps the step for the next launch.
    private func catchUpSystemSurfaces() async {
        let recovery = recovery
        try? await recovery.finishSyncingSystemSurfaces(hooks.passwordDidTurnOff)
        try? await recovery.finishClearingSystemSurfaces(hooks.passwordDidTurnOn)
    }

    private static func normalized(_ password: String) -> String {
        password.precomposedStringWithCanonicalMapping
    }
}
