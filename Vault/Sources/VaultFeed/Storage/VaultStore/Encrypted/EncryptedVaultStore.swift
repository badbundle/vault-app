import Foundation
import FoundationExtensions
import VaultCore

/// An unlocked encrypted vault: its records in memory, saved to its slot of the encrypted vault file on every change.
///
/// Reads, searches and killphrase matching all happen in memory. Every change works out the new records first, then
/// saves them by replacing the whole file, verified, under the file's lock (`SlotFilePersistence`,
/// `EncryptedVaultFile`), and only then publishes them. So memory is never ahead of the disk, and a change that
/// fails leaves both as they were and throws.
///
/// - If another app or extension saved the vault since this store last read or saved it, the store takes what the
///   other writer saved and makes the change again on top of it, so each writer's change is applied once. An update
///   to an item the other writer changed too replaces it, as the later save does in the SQLite store, but keeps a
///   HOTP counter it advanced. Only if conflicts keep happening does the change fail, with
///   `EncryptedVaultStoreError.conflict`.
/// - Deleting by killphrase returns `false` whatever the failure, the same as when nothing matches (MANIFESTO C2).
///
/// It behaves exactly as `RecordVaultStore` does, which it's built on. Finding the slot a password opens, within the
/// unlock deadline, is `VaultUnlockService`'s job. See "Reading and writing while unlocked" in
/// `docs/on-device-encryption.md`.
///
/// In an app extension, every call first checks the vault is still stored the way it was when it opened
/// (`VaultAccessGuard`): once it isn't, reads find nothing and writes throw `VaultStoreSessionError.locked`.
public final class EncryptedVaultStore: Sendable {
    let records: RecordVaultStore
    /// Where the vault is saved: its slot of the file.
    let persistence: SlotFilePersistence
    /// Derives a new password's key and tries it on a slot, as unlocking does.
    private let work: any VaultUnlockWork
    /// Stamps the key wrap of a duress vault made from this one, and of this vault when it's rekeyed.
    private let wrapStamper: any VaultWrapStamping
    /// Checked on every call, in an app extension. `nil` in the app.
    private let accessGuard: VaultAccessGuard?
    /// The records the vault opened without, because they couldn't be read, or `nil` if it opened in full. The file
    /// as it was is kept in a copy set aside (`EncryptedVaultSetAside`).
    public let unreadableRecords: VaultUnreadableRecords?

    /// The vault in `slot`, whose payload has already been read.
    ///
    /// - Parameters:
    ///   - file: Where the vault file is.
    ///   - slot: The vault's slot, as it was opened.
    ///   - state: The vault the slot's payload holds.
    ///   - work: What derives a password's key and tries it on a slot, when making a duress vault: the unlock
    ///     service's, so both derive the same way.
    ///   - wrapStamper: What stamps the key wrap of a duress vault made from this one, and of this vault when it's
    ///     rekeyed.
    ///   - memoryCheck: Checked before every save, in the AutoFill extension.
    ///   - accessGuard: Checked on every call, and again under the file's lock before every save, in an app
    ///     extension.
    ///   - unreadableRecords: The records the vault opened without, if any.
    init(
        file: EncryptedVaultFile,
        slot: VaultSlotFile.OpenedSlot,
        state: VaultRecordState,
        sortOrder: VaultStoreSortOrder = .relativeOrder,
        currentDate: @escaping @Sendable () -> Date = { Date() },
        work: any VaultUnlockWork = LiveVaultUnlockWork(),
        wrapStamper: any VaultWrapStamping = VaultDeviceWrapStamper(),
        memoryCheck: VaultWriteMemoryCheck? = nil,
        accessGuard: VaultAccessGuard? = nil,
        unreadableRecords: VaultUnreadableRecords? = nil,
    ) {
        let persistence = SlotFilePersistence(
            file: file,
            slot: slot,
            memoryCheck: memoryCheck,
            accessGuard: accessGuard,
        )
        self.persistence = persistence
        records = RecordVaultStore(
            state: state,
            sortOrder: sortOrder,
            currentDate: currentDate,
            persistence: persistence,
        )
        self.work = work
        self.wrapStamper = wrapStamper
        self.accessGuard = accessGuard
        self.unreadableRecords = unreadableRecords
    }

    /// Whether the vault may still be read: always in the app.
    private var isReadable: Bool {
        accessGuard?.isStillOpen ?? true
    }

    /// - Throws: `VaultStoreSessionError.locked` if the vault may not be written now.
    private func checkWrite() throws {
        try accessGuard?.checkWrite()
    }

    /// The slot the vault is in.
    var slotIndex: Int {
        get async {
            await persistence.slot.index
        }
    }

    /// Moves the vault to another root key, with a new data key, and gives the file `protection` from now on: for
    /// a password change, or turning the password off or on. Only this vault's slot changes. Its wrap time is
    /// stamped by `VaultWrapStamping`, later than every wrap this device has made and than its own.
    ///
    /// `keyrings` says what happens to the vault's keyrings, in the same write: they move out of the payload or into
    /// it with the change of key, or not at all.
    ///
    /// It waits for any change underway to be saved first, and nothing is changed while it runs.
    func rekey(
        to rootKey: VaultSlotRootKey,
        protection: SlotFileProtection,
        keyrings: KeyringsMove = .none,
    ) async throws {
        try await records.whileChanging { [persistence, wrapStamper] state in
            let changeKeyrings: @Sendable (inout VaultPhraseKeyrings?) -> Void
            switch keyrings {
            case .none:
                changeKeyrings = { _ in }
            case let .out(keep):
                // Only this app changes a vault's keyrings, and only in a change's turn, which this is: another
                // writer's save holds these same ones.
                let moving = state.vault.keyrings
                try await keep(moving)
                changeKeyrings = {
                    if $0 == moving {
                        $0 = nil
                    }
                }
            case let .in(moving):
                changeKeyrings = { keyrings in keyrings = keyrings.map { $0.adding(moving) } ?? moving }
            }
            return try await persistence.rekey(
                state,
                to: rootKey,
                protection: protection,
                wrapStamper: wrapStamper,
                changeKeyrings: changeKeyrings,
            )
        }
    }

    /// What a rekey does with the vault's keyrings (`rekey(to:protection:keyrings:)`).
    enum KeyringsMove: Sendable {
        /// They stay as they are.
        case none
        /// They're taken out of the payload, for turning the password off, once `keep` has kept them elsewhere: it's
        /// given those in the payload, or `nil` if there are none. If it throws, nothing changes.
        case out(keep: @Sendable (VaultPhraseKeyrings?) async throws -> Void)
        /// These go into the payload, for turning the password back on. If the payload has some already, they're
        /// kept, with these keys added to match against.
        case `in`(VaultPhraseKeyrings)
    }

    /// Whether the device key opens this vault, rather than the App Lock Password: the `deviceKey` mode, which gives
    /// the file its protection (`EncryptedVaultFile.protection(for:)`). Rekeying it moves it from one to the other.
    var opensWithTheDeviceKey: Bool {
        get async {
            await persistence.file.protection == EncryptedVaultFile.protection(for: .deviceKey)
        }
    }

    /// Reads the vault in `slot`.
    ///
    /// - Parameters:
    ///   - file: Where the vault file is.
    ///   - contents: The file, as `file.open()` read it.
    ///   - slot: The vault's slot, opened in `contents`.
    /// - Throws: If the slot's payload doesn't open or decode, including
    ///   `EncryptedVaultStoreError.unsupportedPayloadVersion(_:)` for a vault saved by a newer version of the app.
    convenience init(
        file: EncryptedVaultFile,
        contents: VaultSlotFile,
        slot: VaultSlotFile.OpenedSlot,
        sortOrder: VaultStoreSortOrder = .relativeOrder,
        currentDate: @escaping @Sendable () -> Date = { Date() },
        work: any VaultUnlockWork = LiveVaultUnlockWork(),
        wrapStamper: any VaultWrapStamping = VaultDeviceWrapStamper(),
    ) throws {
        try self.init(
            file: file,
            slot: slot,
            state: EncryptedVaultPayload.decode(slot: slot, in: contents),
            sortOrder: sortOrder,
            currentDate: currentDate,
            work: work,
            wrapStamper: wrapStamper,
        )
    }
}

// MARK: - Reading

extension EncryptedVaultStore: VaultStoreReader {
    public func retrieve(
        query: VaultStoreQuery,
        searchPassphraseMatcher: (any SearchPassphraseMatcher)?,
    ) async throws -> VaultRetrievalResult<VaultItem> {
        guard isReadable else { return .empty() }
        return try await records.retrieve(query: query, searchPassphraseMatcher: searchPassphraseMatcher)
    }

    public var hasAnyItems: Bool {
        get async {
            guard isReadable else { return false }
            return await records.hasAnyItems
        }
    }
}

extension EncryptedVaultStore: VaultTagStoreReader {
    public func retrieveTags() async throws -> [VaultItemTag] {
        guard isReadable else { return [] }
        return try await records.retrieveTags()
    }
}

extension EncryptedVaultStore: VaultStoreExporter {
    public func exportVault(userDescription: String) async throws -> VaultApplicationPayload {
        guard isReadable else { throw VaultStoreSessionError.locked }
        return try await records.exportVault(userDescription: userDescription)
    }
}

// MARK: - Writing

extension EncryptedVaultStore: VaultStoreWriter {
    @discardableResult
    public func insert(item: VaultItem.Write) async throws -> Identifier<VaultItem> {
        try checkWrite()
        return try await records.insert(item: item)
    }

    public func update(id: Identifier<VaultItem>, item: VaultItem.Write) async throws {
        try checkWrite()
        try await records.update(id: id, item: item)
    }

    public func delete(id: Identifier<VaultItem>) async throws {
        try checkWrite()
        try await records.delete(id: id)
        await removeTheCopiesSetAside()
    }
}

extension EncryptedVaultStore: VaultStoreHOTPIncrementer {
    @discardableResult
    public func incrementCounter(id: Identifier<VaultItem>) async throws -> UInt64? {
        try checkWrite()
        return try await records.incrementCounter(id: id)
    }
}

extension EncryptedVaultStore: VaultStoreEncryptedItemReplacer {
    public func replaceEncryptedItem(
        id: Identifier<VaultItem>,
        _ old: EncryptedItem,
        with new: EncryptedItem,
    ) async throws -> Bool {
        try checkWrite()
        return try await records.replaceEncryptedItem(id: id, old, with: new)
    }
}

extension EncryptedVaultStore: VaultStoreReorderable {
    public func reorder(items: Set<Identifier<VaultItem>>, to position: VaultReorderingPosition) async throws {
        try checkWrite()
        try await records.reorder(items: items, to: position)
    }
}

extension EncryptedVaultStore: VaultTagStoreWriter {
    @discardableResult
    public func insertTag(item: VaultItemTag.Write) async throws -> Identifier<VaultItemTag> {
        try checkWrite()
        return try await records.insertTag(item: item)
    }

    public func updateTag(id: Identifier<VaultItemTag>, item: VaultItemTag.Write) async throws {
        try checkWrite()
        try await records.updateTag(id: id, item: item)
    }

    public func deleteTag(id: Identifier<VaultItemTag>) async throws {
        try checkWrite()
        try await records.deleteTag(id: id)
    }
}

extension EncryptedVaultStore: VaultStoreImporter {
    public func importAndMergeVault(payload: VaultApplicationPayload) async throws {
        try checkWrite()
        try await records.importAndMergeVault(payload: payload)
    }

    public func importAndOverrideVault(payload: VaultApplicationPayload) async throws {
        try checkWrite()
        try await records.importAndOverrideVault(payload: payload)
    }
}

extension EncryptedVaultStore: VaultStoreDeleter {
    /// Empties this vault, and destroys every other vault in the file: the real vault and any duress vaults, whichever
    /// this is (VAULT-74). Every other slot is filled with random bytes, whether or not it held a vault. This vault's
    /// slot, and its password, stay.
    public func deleteVault() async throws {
        try checkWrite()
        try await records.deleteVault()
        await removeTheCopiesSetAside()
    }
}

extension EncryptedVaultStore: VaultStoreKillphraseDeleter {
    @discardableResult
    public func deleteItems(matchingKillphrase: String, using matcher: any KillphraseMatcher) async -> Bool {
        // As for a phrase that matches nothing (MANIFESTO C2).
        guard (try? checkWrite()) != nil else { return false }
        let deleted = await records.deleteItems(matchingKillphrase: matchingKillphrase, using: matcher)
        if deleted {
            await removeTheCopiesSetAside()
        }
        return deleted
    }
}

extension EncryptedVaultStore {
    /// Removes every copy of the vault file set aside (`EncryptedVaultSetAside`), once something has been deleted: a
    /// copy is an older copy of every vault in the file, so it could hold what was just deleted, and the device keeps
    /// no memory of it (MANIFESTO C6). Quietly: failing to remove one shows nothing (C2), and the next delete, an erase
    /// or deleting it from the Backups page removes it.
    private func removeTheCopiesSetAside() async {
        let file = await persistence.file
        _ = try? await file.withLock { _ in
            try EncryptedVaultSetAside(directory: file.directory, fileSystem: file.fileSystem).removeAll()
        }
    }
}

// MARK: - Duress vault

extension EncryptedVaultStore {
    /// Makes a duress vault from this vault: a new, empty vault that `password` opens at the next unlock (VAULT-23).
    ///
    /// It goes in the first of this vault's duress slots, so making another replaces the one before, and it gets this
    /// vault's other duress slots, plus one chosen at random (`VaultDuressSlots`). The file is replaced as for a save,
    /// under its lock and verified. This vault's own slot isn't written, so it keeps working with its password.
    ///
    /// The real vault and a duress vault make one the same way, with the same steps, and the new vault's payload has
    /// the same shape as every other's. Nothing in either vault records that the duress vault was made.
    ///
    /// - It tries `password` against no slot at all, so nothing about it depends on what the other slots hold. The
    ///   caller checks this vault's own password first, as an attempt, and refuses a new password equal to it
    ///   (`VaultPasswordChangeService.makeDuressVault(current:password:)`). One that happens to open another slot is
    ///   accepted: refusing it would be an oracle. If a password opens more than one slot, unlocking opens the most
    ///   recently wrapped, which is this new vault: its wrap is stamped by `VaultWrapStamping`, later than every wrap
    ///   this device has made and than this vault's own, whatever the device's clock says.
    /// - It derives the password's key as unlocking does, which takes about a second.
    ///
    /// Never log, print or measure anything about it (MANIFESTO C3).
    ///
    /// - Throws: `VaultDuressVaultError.unavailable` if this vault's duress slots aren't a valid list, or an error
    ///   reading or replacing the file. The file is unchanged when it throws.
    public func makeDuressVault(password: String) async throws {
        try checkWrite()
        let slot = await persistence.slot
        let placement = try await VaultDuressSlots.placement(
            madeFromSlot: slot.index,
            duressSlots: records.state.vault.duressSlots,
        )
        try await persistence.makeDuressVault(
            password: password,
            placement: placement,
            wrapStamper: wrapStamper,
            work: work,
        )
    }
}

// MARK: - Backup settings

extension EncryptedVaultStore {
    /// This vault's own backup settings, as saved in its payload.
    public var backupSettings: VaultBackupSettings {
        get async {
            await records.state.vault.settings
        }
    }

    /// Changes this vault's backup settings, and saves them to its slot like any other change: if another writer
    /// saved first, the change is made again on top of what it saved.
    ///
    /// Use `VaultStoreSession.whileOpen(_:_:)` around it, so it's only made while this vault is the open one.
    func updateBackupSettings(_ update: @escaping @Sendable (inout VaultBackupSettings) -> Void) async throws {
        try checkWrite()
        try await records.change { state in
            update(&state.vault.settings)
        }
    }
}

// MARK: - Keyrings

extension EncryptedVaultStore {
    /// This vault's own killphrase and search passphrase keyrings, as saved in its payload, or `nil` if it has none
    /// there (`VaultMetadata.keyrings`).
    var phraseKeyrings: VaultPhraseKeyrings? {
        get async {
            await records.state.vault.keyrings
        }
    }

    /// Changes this vault's keyrings in its payload, while the App Lock Password opens it, and saves them to its slot
    /// like any other change: if another writer saved first, the change is made again on top of what it saved.
    ///
    /// Once the device key opens the vault, its keyrings are in the keychain (`DevicePhraseKeyrings`): nothing
    /// changes, and it returns `nil`. Which key opens it only changes in a change's turn
    /// (`rekey(to:protection:keyrings:)`), so it's checked in this one's.
    ///
    /// Use `VaultStoreSession.whileOpen(_:_:)` around it, so it's only made while this vault is the open one.
    ///
    /// - Parameter update: The keyrings to save, from those in the payload now, or `nil` if there are none. If it
    ///   throws, nothing changes.
    /// - Returns: The keyrings as saved, or `nil` if the device key opens the vault.
    @discardableResult
    func updatePhraseKeyrings(
        _ update: @escaping @Sendable (VaultPhraseKeyrings?) throws -> VaultPhraseKeyrings,
    ) async throws -> VaultPhraseKeyrings? {
        try checkWrite()
        let persistence = persistence
        let deviceKeyProtection = EncryptedVaultFile.protection(for: .deviceKey)
        let opensWithThePassword: @Sendable () async -> Bool = {
            await persistence.file.protection != deviceKeyProtection
        }
        return try await records.change(if: opensWithThePassword) { state in
            let keyrings = try update(state.vault.keyrings)
            state.vault.keyrings = keyrings
            return keyrings
        }
    }
}
