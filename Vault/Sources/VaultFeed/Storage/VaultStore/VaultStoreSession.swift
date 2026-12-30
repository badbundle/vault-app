import Foundation
import FoundationExtensions
import VaultCore

/// Everything a vault store does: what `VaultDataModel` reads and writes through.
public typealias CompleteVaultStore = VaultStore & VaultStoreDeleter & VaultStoreImporter &
    VaultStoreKillphraseDeleter &
    VaultTagStore

/// The vault store the app reads and writes, whichever one that is right now.
///
/// Forwards every call to its `target`, which can change while the app runs: the plain SQLite store, an unlocked
/// encrypted vault, or nothing at all while the vault is `locked` (see `docs/on-device-encryption.md`, "Store
/// session"). Everything else holds on to the session, so switching the target switches the store for all of them.
///
/// While locked, reads find nothing and writes throw `VaultStoreSessionError.locked`. Exporting throws too, rather
/// than exporting an empty vault that a backup could replace a real one with. Deleting by killphrase finds nothing,
/// exactly as it does for a phrase that matches nothing (MANIFESTO C2).
public final actor VaultStoreSession: VaultStoreDamageReporting {
    public enum Target: Sendable {
        /// Today's SQLite store, readable whenever the device is unlocked.
        case plain(any CompleteVaultStore)
        /// An encrypted vault that the app lock password has opened (`VaultUnlockService`).
        case unlocked(EncryptedVaultStore)
        /// No store: the vault is locked.
        case locked
    }

    private var target: Target
    /// Counts the times the session has locked. Something that set out to unlock at one count mustn't switch to a
    /// vault once the count has moved on (`switchTo(_:unlessLockedSince:)`).
    public private(set) var lockEpoch = 0
    /// Calls that reached a store and haven't returned yet.
    private var operationsInFlight = 0
    private var waitingForOperations = [CheckedContinuation<Void, Never>]()
    /// Everything following `openVaultChanges()`.
    private var openVaultObservers = [UUID: AsyncStream<OpenVault>.Continuation]()
    /// Counts the times the session has switched to a plain store, so each time is a different open vault
    /// (`OpenVault.plain(_:)`), even if it's the same store again.
    private var plainStoreOpenings = 0

    /// The copies of the vault file set aside, which a change removes first if they could still hold what it deletes
    /// or replaces (MANIFESTO C6). `nil` where there are none to look for.
    private let setAsideCopies: VaultSetAsideCopies?
    /// The vault that opened part way that the user has allowed changes to, though they remove the copies set aside
    /// (`allowRemovingTheCopySetAside()`). Forgotten when the session locks or switches to another target.
    private var changesAllowedTo: EncryptedVaultStore?

    public init(target: Target, setAsideCopies: VaultSetAsideCopies? = nil) {
        self.target = target
        self.setAsideCopies = setAsideCopies
    }

    /// The encrypted vault the session reads and writes, if that's what it's switched to, and the `lockEpoch` it's
    /// open in.
    var unlockedStore: (store: EncryptedVaultStore, lockEpoch: Int)? {
        if case let .unlocked(store) = target {
            (store, lockEpoch)
        } else {
            nil
        }
    }

    /// Runs `operation` as a call underway on `store`, if the session is still switched to it and hasn't locked since
    /// `lockEpoch` was `epoch`: a lock waits for it to finish, as for any other call. For work on how the vault is
    /// stored, such as moving it to another key (`VaultPasswordChangeService`).
    ///
    /// - Throws: `CancellationError` if the session has locked, or switched away from `store`, and `operation` didn't
    ///   run.
    func whileUnlocked<T: Sendable>(
        _ store: EncryptedVaultStore,
        since epoch: Int,
        _ operation: @Sendable () async throws -> T,
    ) async throws -> T {
        guard lockEpoch == epoch, case let .unlocked(current) = target, current === store else {
            throw CancellationError()
        }
        operationsInFlight += 1
        defer { operationDidFinish() }
        return try await operation()
    }

    /// How many records the open encrypted vault opened without, kept in the vault until a change to it is allowed
    /// (`EncryptedVaultStore.unreadableRecords`), or `nil`. It depends only on the vault, never on the copies set
    /// aside.
    public var unreadableRecords: VaultUnreadableRecords? {
        get async {
            guard case let .unlocked(store) = target else { return nil }
            return await store.unreadableRecords
        }
    }

    /// Allows the changes to the open vault, if it opened part way, that remove the copies set aside, once the user
    /// has confirmed it. Until then, making a duress vault from it is refused
    /// (`VaultPasswordChangeService.makeDuressVault(current:password:)`). It lasts until the session locks or switches
    /// to another target.
    public func allowRemovingTheCopySetAside() {
        changesAllowedTo = unlockedStore?.store
    }

    /// Whether `store` is the open vault, and the user has allowed changes to it that remove the copies set aside
    /// (`allowRemovingTheCopySetAside()`).
    func allowsRemovingTheCopySetAside(from store: EncryptedVaultStore) -> Bool {
        guard let allowed = changesAllowedTo, let open = unlockedStore?.store else { return false }
        return allowed === store && open === store
    }

    /// Before a change that deletes or replaces something the copies set aside could still hold: removes them, so the
    /// device keeps no memory of it (MANIFESTO C6), and forgets that the vault opened part way. If they can't be
    /// removed, it throws and the change isn't made. All of it is a call underway on the store, so a lock waits for
    /// it.
    private func removeTheCopiesSetAside(unlessTheVaultIsEmpty: Bool = false) async throws {
        let copies = setAsideCopies?.exist == true ? setAsideCopies : nil
        try await withStore { store in
            let partlyOpened = store as? EncryptedVaultStore
            let openedPartWay = await partlyOpened?.unreadableRecords != nil
            guard copies != nil || openedPartWay else { return }
            if unlessTheVaultIsEmpty {
                let hasItems = try await store.hasAnyItems
                let tags = try await store.retrieveTags()
                if !hasItems, tags.isEmpty {
                    return
                }
            }
            try copies?.removeAll()
            if openedPartWay {
                try await partlyOpened?.forgetItOpenedPartWay()
            }
        }
    }

    public var isLocked: Bool {
        if case .locked = target {
            true
        } else {
            false
        }
    }

    /// Switch to another target. New calls go to it at once; this returns once every call already made to the old
    /// one has finished, so the old store isn't in use any more.
    public func switchTo(_ newTarget: Target) async {
        target = newTarget
        changesAllowedTo = nil
        switch newTarget {
        case .locked: lockEpoch += 1
        case .plain: plainStoreOpenings += 1
        case .unlocked: break
        }
        notifyOpenVaultObservers()
        await waitForOperationsInFlight()
    }

    /// Switches to `newTarget`, unless the session has locked since `lockEpoch` was `epoch`: that lock wins.
    ///
    /// - Returns: Whether it switched.
    public func switchTo(_ newTarget: Target, unlessLockedSince epoch: Int) async -> Bool {
        guard lockEpoch == epoch else { return false }
        await switchTo(newTarget)
        return true
    }

    /// Switch to `locked`, once every call already underway has finished.
    ///
    /// - Returns: The `lockEpoch` this lock started. Something that locks the session to work on the vault, then
    ///   switches it back with `switchTo(_:unlessLockedSince:)`, passes this: reading `lockEpoch` after the lock could
    ///   miss a lock that came while this one waited.
    @discardableResult
    public func lock() async -> Int {
        target = .locked
        changesAllowedTo = nil
        lockEpoch += 1
        let epoch = lockEpoch
        notifyOpenVaultObservers()
        await waitForOperationsInFlight()
        return epoch
    }

    /// Tells everything following `openVaultChanges()` which vault is open now.
    private func notifyOpenVaultObservers() {
        let openVault = openVault
        for observer in openVaultObservers.values {
            observer.yield(openVault)
        }
    }

    private func waitForOperationsInFlight() async {
        guard operationsInFlight > 0 else { return }
        await withCheckedContinuation { continuation in
            waitingForOperations.append(continuation)
        }
    }

    /// Runs `operation` against the current store, or throws `VaultStoreSessionError.locked` if there's none.
    private func withStore<T: Sendable>(_ operation: (any CompleteVaultStore) async throws -> T) async throws -> T {
        let store: any CompleteVaultStore
        switch target {
        case let .plain(plain):
            store = plain
        case let .unlocked(encrypted):
            store = encrypted
        case .locked:
            throw VaultStoreSessionError.locked
        }
        operationsInFlight += 1
        defer { operationDidFinish() }
        return try await operation(store)
    }

    /// Runs `operation` against the current store, or gives `valueWhenLocked` if there's none.
    private func withStore<T: Sendable>(
        orWhenLocked valueWhenLocked: T,
        _ operation: (any CompleteVaultStore) async throws -> T,
    ) async throws -> T {
        guard !isLocked else { return valueWhenLocked }
        return try await withStore(operation)
    }

    private func operationDidFinish() {
        operationsInFlight -= 1
        guard operationsInFlight == 0 else { return }
        let waiting = waitingForOperations
        waitingForOperations.removeAll()
        for continuation in waiting {
            continuation.resume()
        }
    }
}

/// Why a store call failed without reaching a store.
public enum VaultStoreSessionError: Error, Equatable, Sendable {
    /// The vault is locked, so there's no store to write to.
    case locked
}

// MARK: - Reading

extension VaultStoreSession: VaultStoreReader {
    public func retrieve(
        query: VaultStoreQuery,
        searchPassphraseMatcher: (any SearchPassphraseMatcher)?,
    ) async throws -> VaultRetrievalResult<VaultItem> {
        try await withStore(orWhenLocked: .empty()) { store in
            try await store.retrieve(query: query, searchPassphraseMatcher: searchPassphraseMatcher)
        }
    }

    public var hasAnyItems: Bool {
        get async throws {
            try await withStore(orWhenLocked: false) { store in
                try await store.hasAnyItems
            }
        }
    }
}

extension VaultStoreSession: VaultTagStoreReader {
    public func retrieveTags() async throws -> [VaultItemTag] {
        try await withStore(orWhenLocked: []) { store in
            try await store.retrieveTags()
        }
    }
}

extension VaultStoreSession: VaultStoreExporter {
    public func exportVault(userDescription: String) async throws -> VaultApplicationPayload {
        try await withStore { store in
            try await store.exportVault(userDescription: userDescription)
        }
    }
}

// MARK: - Writing

extension VaultStoreSession: VaultStoreWriter {
    @discardableResult
    public func insert(item: VaultItem.Write) async throws -> Identifier<VaultItem> {
        try await withStore { store in
            try await store.insert(item: item)
        }
    }

    @discardableResult
    public func insert(items: [VaultItem.Write]) async throws -> [Identifier<VaultItem>] {
        try await withStore { store in
            try await store.insert(items: items)
        }
    }

    public func update(id: Identifier<VaultItem>, item: VaultItem.Write) async throws {
        try await removeTheCopiesSetAside()
        try await withStore { store in
            try await store.update(id: id, item: item)
        }
    }

    public func delete(id: Identifier<VaultItem>) async throws {
        try await removeTheCopiesSetAside()
        try await withStore { store in
            try await store.delete(id: id)
        }
    }
}

extension VaultStoreSession: VaultStoreHOTPIncrementer {
    @discardableResult
    public func incrementCounter(id: Identifier<VaultItem>) async throws -> UInt64? {
        try await withStore { store in
            try await store.incrementCounter(id: id)
        }
    }
}

extension VaultStoreSession: VaultStoreEncryptedItemReplacer {
    public func replaceEncryptedItem(
        id: Identifier<VaultItem>,
        _ old: EncryptedItem,
        with new: EncryptedItem,
    ) async throws -> Bool {
        // The same item, encrypted again: it replaces nothing a copy holds.
        try await withStore { store in
            try await store.replaceEncryptedItem(id: id, old, with: new)
        }
    }
}

extension VaultStoreSession: VaultStoreReorderable {
    public func reorder(items: Set<Identifier<VaultItem>>, to position: VaultReorderingPosition) async throws {
        try await withStore { store in
            try await store.reorder(items: items, to: position)
        }
    }
}

extension VaultStoreSession: VaultTagStoreWriter {
    @discardableResult
    public func insertTag(item: VaultItemTag.Write) async throws -> Identifier<VaultItemTag> {
        try await withStore { store in
            try await store.insertTag(item: item)
        }
    }

    public func updateTag(id: Identifier<VaultItemTag>, item: VaultItemTag.Write) async throws {
        try await removeTheCopiesSetAside()
        try await withStore { store in
            try await store.updateTag(id: id, item: item)
        }
    }

    public func deleteTag(id: Identifier<VaultItemTag>) async throws {
        try await removeTheCopiesSetAside()
        try await withStore { store in
            try await store.deleteTag(id: id)
        }
    }
}

extension VaultStoreSession: VaultStoreImporter {
    public func importAndMergeVault(payload: VaultApplicationPayload) async throws {
        // Into an empty vault, as after starting again, it replaces nothing.
        try await removeTheCopiesSetAside(unlessTheVaultIsEmpty: true)
        try await withStore { store in
            try await store.importAndMergeVault(payload: payload)
        }
    }

    public func importAndOverrideVault(payload: VaultApplicationPayload) async throws {
        // Into an empty vault, as after starting again, it replaces nothing.
        try await removeTheCopiesSetAside(unlessTheVaultIsEmpty: true)
        try await withStore { store in
            try await store.importAndOverrideVault(payload: payload)
        }
    }
}

extension VaultStoreSession: VaultStoreDeleter {
    public func deleteVault() async throws {
        // Never refused because the copies can't be removed: the removal is marked first, as for a killphrase, and
        // the next launch finishes it.
        let copies = setAsideCopies?.exist == true ? setAsideCopies : nil
        let isMarked = (try? copies?.markRemoval()) != nil
        do {
            try await withStore { store in
                try await store.deleteVault()
                // Nothing is left that it opened without.
                try? await (store as? EncryptedVaultStore)?.forgetItOpenedPartWay()
            }
        } catch {
            // Nothing was deleted, so the next launch mustn't remove the copies.
            if isMarked {
                try? copies?.unmarkRemoval()
            }
            throw error
        }
        guard let copies else { return }
        if (try? copies.removeAll()) != nil {
            if isMarked {
                try? copies.unmarkRemoval()
            }
        } else if !isMarked {
            // A removal that failed stays marked, for the next launch to finish.
            try? copies.markRemoval()
        }
    }
}

extension VaultStoreSession: VaultStoreKillphraseDeleter {
    @discardableResult
    public func deleteItems(matchingKillphrase: String, using matcher: any KillphraseMatcher) async -> Bool {
        // Only known to match once it has deleted, so a removal of the copies set aside is marked first, for the next
        // launch to finish if this one stops part way. All quietly, whether or not it matches (MANIFESTO C2).
        let copies = setAsideCopies?.exist == true ? setAsideCopies : nil
        let isMarked = (try? copies?.markRemoval()) != nil
        // Never throws: locked reads as "nothing matched", the same as every other way this finds nothing.
        let deleted = (try? await withStore(orWhenLocked: false) { store in
            await store.deleteItems(matchingKillphrase: matchingKillphrase, using: matcher)
        }) ?? false
        if let copies, deleted || isMarked {
            // A removal that failed stays marked, for the next launch to finish.
            let isFinished = !deleted || (try? copies.removeAll()) != nil
            if isMarked, isFinished {
                try? copies.unmarkRemoval()
            } else if !isMarked, !isFinished {
                try? copies.markRemoval()
            }
        }
        return deleted
    }
}

// MARK: - Open vault

extension VaultStoreSession {
    /// Which vault the session reads and writes.
    public enum OpenVault: Sendable {
        /// The plain store, whose settings are device-wide, as the session opened it one time.
        case plain(PlainStoreOpening)
        /// An encrypted vault the App Lock Password opened.
        case encrypted(EncryptedVaultStore)
        /// None: the vault is locked.
        case locked

        /// One time the session switched to a plain store. Each is a different open vault, even if it's the same
        /// store: something that read the settings before an erase or a conversion locked the session mustn't write
        /// them after it switches back.
        public struct PlainStoreOpening: Equatable, Sendable {
            let count: Int
        }

        /// Whether it's the same vault as `other`, opened the same time: the plain store since the same switch, or
        /// the same unlocked encrypted store. No vault is never the same as anything.
        func isSame(as other: OpenVault) -> Bool {
            switch (self, other) {
            case let (.plain(opening), .plain(otherOpening)): opening == otherOpening
            case let (.encrypted(store), .encrypted(otherStore)): store === otherStore
            default: false
            }
        }
    }

    public var openVault: OpenVault {
        switch target {
        case .plain: .plain(OpenVault.PlainStoreOpening(count: plainStoreOpenings))
        case let .unlocked(store): .encrypted(store)
        case .locked: .locked
        }
    }

    /// Runs `body` if `vault` is still the open vault, and keeps it open until `body` finishes: a lock or a switch
    /// waits for it, as for any other call.
    ///
    /// For writing a vault's own settings: something that read them from one vault mustn't save them into another
    /// that's been opened since.
    ///
    /// - Throws: `VaultStoreSessionError.locked` if `vault` isn't the open vault any more, or none is, or what `body`
    ///   throws.
    public func whileOpen<T: Sendable>(
        _ vault: OpenVault,
        _ body: @Sendable () async throws -> T,
    ) async throws -> T {
        guard !isLocked, openVault.isSame(as: vault) else { throw VaultStoreSessionError.locked }
        operationsInFlight += 1
        defer { operationDidFinish() }
        return try await body()
    }

    /// Yields the vault that's open now, then the vault that's open each time the session switches store or locks,
    /// until the stream is dropped.
    ///
    /// What follows the open vault, such as its backup settings, reloads from this.
    public func openVaultChanges() -> AsyncStream<OpenVault> {
        let (stream, continuation) = AsyncStream.makeStream(of: OpenVault.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        openVaultObservers[id] = continuation
        continuation.yield(openVault)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopObserving(id) }
        }
        return stream
    }

    private func stopObserving(_ id: UUID) {
        openVaultObservers[id] = nil
    }
}
