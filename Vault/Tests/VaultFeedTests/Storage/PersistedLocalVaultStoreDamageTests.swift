import Foundation
import FoundationExtensions
import SQLite3
import SwiftData
import Testing
@testable import VaultFeed

/// Opening the plain store, a real SQLite file, when its files are damaged, lost or left over: rows P1 to P9 of
/// `docs/vault-storage-states.md`.
///
/// Each test checks what the app finds, and that it never makes things worse: either the store opens with what it
/// held, or its files are set aside byte for byte (`vault-primary.failed-open-…`) and an empty store opens, or, for an
/// extension, nothing is touched.
struct PersistedLocalVaultStoreDamageTests {
    /// A store damaged where SQLite reads first, its header, or cut short, can't be opened: the app sets every file
    /// aside exactly as it was and opens an empty store (P1, P2).
    @Test(arguments: [
        FileDamage.overwritten(atOffset: 0, with: Data(repeating: 0xFF, count: 16)),
        .truncated(toLength: 50),
    ])
    func open_storeDamagedInItsHeader_setsItAsideExactlyAndOpensEmpty(damage: FileDamage) async throws {
        try await withStoreDirectory { directory in
            try await Self.makeStore(in: directory, itemCount: 3)
            try damage.apply(toFileAt: Self.storeURL(in: directory))
            let before = try Self.snapshot(of: directory)

            let store = try PersistedLocalVaultStoreFactory(storageDirectory: directory).makeVaultStoreOrThrow()

            #expect(try await store.retrieve(query: .init()).items.isEmpty)
            let archive = try #require(try Self.archives(in: directory).first)
            try Self.expectSetAsideExactly(before, in: archive)
        }
    }

    /// An extension never sets a store aside: it fails to open it and leaves every file as it was (P1).
    @Test
    func openOnly_storeThatDoesntOpen_throwsAndTouchesNothing() async throws {
        try await withStoreDirectory { directory in
            try await Self.makeStore(in: directory, itemCount: 3)
            try FileDamage.overwritten(atOffset: 0, with: Data(repeating: 0xFF, count: 16))
                .apply(toFileAt: Self.storeURL(in: directory))
            let before = try Self.snapshot(of: directory)

            #expect(throws: (any Error).self) {
                try PersistedLocalVaultStoreFactory(storageDirectory: directory, recoveryMode: .openOnly)
                    .makeVaultStoreOrThrow()
            }

            #expect(try Self.snapshot(of: directory) == before)
        }
    }

    /// A store damaged in a page Core Data reads as it opens, here its metadata's, doesn't open either: it's set aside
    /// exactly as it was, and an empty store opens. The app says nothing about it until the Backups page lists the
    /// copy set aside (P3).
    @Test
    func open_storeDamagedInADataPage_setsItAsideExactlyAndOpensEmpty() async throws {
        try await withStoreDirectory { directory in
            try await Self.makeStore(in: directory, itemCount: 3)
            let storeURL = Self.storeURL(in: directory)
            let page = try Self.rootPage(of: "Z_METADATA", in: storeURL)
            try FileDamage.overwritten(atOffset: page.offset, with: Data(repeating: 0xA5, count: page.size))
                .apply(toFileAt: storeURL)
            let before = try Self.snapshot(of: directory)

            let store = try PersistedLocalVaultStoreFactory(storageDirectory: directory).makeVaultStoreOrThrow()

            #expect(try await store.retrieve(query: .init()).items.isEmpty)
            let archive = try #require(try Self.archives(in: directory).first)
            try Self.expectSetAsideExactly(before, in: archive)
        }
    }

    /// A database emptied to no bytes reads to SQLite as a new database, so a new store starts in it. There was
    /// nothing in it to lose (P4).
    @Test
    func open_emptiedStore_startsANewStoreInIt() async throws {
        try await withStoreDirectory { directory in
            try await Self.makeStore(in: directory, itemCount: 3)
            try FileDamage.emptied.apply(toFileAt: Self.storeURL(in: directory))

            let store = try PersistedLocalVaultStoreFactory(storageDirectory: directory).makeVaultStoreOrThrow()

            #expect(try await store.retrieve(query: .init()).items.isEmpty)
            #expect(try Self.archives(in: directory).isEmpty)
        }
    }

    /// The write-ahead log is lost, as a restore that brings back only the database can: what was checkpointed is
    /// still there, and what was only in the log is gone. SQLite can't tell, so neither can Vault (P5).
    @Test
    func open_storeWhoseWriteAheadLogIsLost_opensWithWhatWasCheckpointed() async throws {
        try await withStoreDirectory { directory in
            try await Self.makeStore(in: directory, itemCount: 3)
            try Self.removeSidecars(in: directory)

            let store = try PersistedLocalVaultStoreFactory(storageDirectory: directory).makeVaultStoreOrThrow()

            #expect(try await store.retrieve(query: .init()).items.count == 3)
            #expect(try Self.archives(in: directory).isEmpty)
        }
    }

    /// Shared memory left from another run, with nothing in it that matches, is rebuilt: the store opens with
    /// everything (P6).
    @Test
    func open_storeWithStaleSharedMemory_opensWithEverything() async throws {
        try await withStoreDirectory { directory in
            try await Self.makeStore(in: directory, itemCount: 3)
            try Data(repeating: 0x5A, count: 32768).write(to: Self.sidecarURL("-shm", in: directory))

            let store = try PersistedLocalVaultStoreFactory(storageDirectory: directory).makeVaultStoreOrThrow()

            #expect(try await store.retrieve(query: .init()).items.count == 3)
            #expect(try Self.archives(in: directory).isEmpty)
        }
    }

    /// The write-ahead log and shared memory without their database, as a restore that loses only the database can
    /// leave: there's no store to open, so a new one starts. The log can't be read without the database it belongs
    /// to (P7).
    @Test
    func open_sidecarsWithoutTheirDatabase_startsANewStore() async throws {
        try await withStoreDirectory { directory in
            try Data("wal".utf8).write(to: Self.sidecarURL("-wal", in: directory))
            try Data("shm".utf8).write(to: Self.sidecarURL("-shm", in: directory))

            let store = try PersistedLocalVaultStoreFactory(storageDirectory: directory).makeVaultStoreOrThrow()

            #expect(try await store.retrieve(query: .init()).items.isEmpty)
            try await store.insert(item: uniqueVaultItem().makeWritable())
            #expect(try await store.retrieve(query: .init()).items.count == 1)
        }
    }

    /// A store written by a newer version of Vault, with a model this one doesn't know, doesn't open: the app sets
    /// it aside exactly as it was and opens an empty store, so this version never writes over what that one added
    /// (P8).
    @Test
    func open_storeFromANewerVersion_setsItAsideExactlyAndOpensEmpty() async throws {
        try await withStoreDirectory { directory in
            try await Self.makeStoreWithAnotherModel(in: directory)
            let before = try Self.snapshot(of: directory)

            let store = try PersistedLocalVaultStoreFactory(storageDirectory: directory).makeVaultStoreOrThrow()

            #expect(try await store.retrieve(query: .init()).items.isEmpty)
            let archive = try #require(try Self.archives(in: directory).first)
            try Self.expectSetAsideExactly(before, in: archive)
        }
    }

    /// A store that can be read but not written, as on a volume that's become read-only: it opens with everything,
    /// and nothing is set aside or deleted (P9).
    @Test
    func open_readOnlyStore_opensWithEverythingAndSetsNothingAside() async throws {
        try await withStoreDirectory { directory in
            try await Self.makeStore(in: directory, itemCount: 3)
            let storeURL = Self.storeURL(in: directory)
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: storeURL.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: storeURL.path) }

            let result = Result {
                try PersistedLocalVaultStoreFactory(storageDirectory: directory).makeVaultStoreOrThrow()
            }

            #expect(try Self.archives(in: directory).isEmpty)
            #expect(FileManager.default.fileExists(atPath: storeURL.path))
            if case let .success(store) = result {
                #expect(try await store.retrieve(query: .init()).items.count == 3)
            }
        }
    }
}

// MARK: - Helpers

extension PersistedLocalVaultStoreDamageTests {
    static func storeURL(in directory: URL) -> URL {
        PersistedLocalVaultStoreFactory.storeFileURLs(storageDirectory: directory)[0]
    }

    static func sidecarURL(_ suffix: String, in directory: URL) -> URL {
        URL(filePath: storeURL(in: directory).path(percentEncoded: false) + suffix)
    }

    /// A real store, as the app makes it, holding three codes, copied into `directory` as one database file with
    /// nothing in a write-ahead log. The store it's copied from stays open, so no test ever damages, replaces or
    /// removes a file SQLite has open (`StoreTemplates`).
    static func makeStore(in directory: URL, itemCount: Int) async throws {
        try await copyStore(StoreTemplates.shared.plainStore(itemCount: itemCount), to: storeURL(in: directory))
    }

    /// Copies a consistent snapshot of the database at `source` to `destination`, through SQLite's own `VACUUM INTO`,
    /// which reads it as any reader would, alongside the connection that keeps it open.
    static func copyStore(_ source: URL, to destination: URL) throws {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(source.path(percentEncoded: false), &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK
        else {
            throw StoreCopyFailed(message: String(cString: sqlite3_errmsg(database)))
        }
        sqlite3_busy_timeout(database, 10000)
        let into = destination.path(percentEncoded: false).replacingOccurrences(of: "'", with: "''")
        guard sqlite3_exec(database, "VACUUM INTO '\(into)'", nil, nil, nil) == SQLITE_OK else {
            throw StoreCopyFailed(message: String(cString: sqlite3_errmsg(database)))
        }
        try switchToAWriteAheadLog(destination)
    }

    /// The copy comes out with a rollback journal. Core Data would switch it to a write-ahead log as it opens it,
    /// changing its header, so it's switched here, as the app's stores are, and its empty log and shared memory are
    /// kept beside it when it closes, as a store the app has closed has them.
    static func switchToAWriteAheadLog(_ url: URL) throws {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open(url.path(percentEncoded: false), &database) == SQLITE_OK,
              sqlite3_exec(database, "PRAGMA journal_mode=WAL", nil, nil, nil) == SQLITE_OK
        else {
            throw StoreCopyFailed(message: String(cString: sqlite3_errmsg(database)))
        }
        var persists: Int32 = 1
        sqlite3_file_control(database, "main", SQLITE_FCNTL_PERSIST_WAL, &persists)
        guard sqlite3_exec(database, "SELECT count(*) FROM sqlite_schema", nil, nil, nil) == SQLITE_OK else {
            throw StoreCopyFailed(message: String(cString: sqlite3_errmsg(database)))
        }
    }

    /// Where the first page of a table is in the database at `url`, and how big a page is.
    static func rootPage(of table: String, in url: URL) throws -> (offset: Int, size: Int) {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path(percentEncoded: false), &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK
        else {
            throw StoreCopyFailed(message: String(cString: sqlite3_errmsg(database)))
        }
        func integer(_ sql: String) throws -> Int {
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_ROW
            else {
                throw StoreCopyFailed(message: String(cString: sqlite3_errmsg(database)))
            }
            return Int(sqlite3_column_int64(statement, 0))
        }
        let size = try integer("PRAGMA page_size")
        let root = try integer("SELECT rootpage FROM sqlite_schema WHERE name = '\(table)'")
        return ((root - 1) * size, size)
    }

    struct StoreCopyFailed: Error {
        var message: String
    }

    static func removeSidecars(in directory: URL) throws {
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.removeItem(at: sidecarURL(suffix, in: directory))
        }
    }

    /// A store at the plain store's path made with a model this version of Vault doesn't have.
    static func makeStoreWithAnotherModel(in directory: URL) async throws {
        try await copyStore(StoreTemplates.shared.storeWithAnotherModel(), to: storeURL(in: directory))
    }

    /// The folders the store was set aside in.
    static func archives(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(PersistedLocalVaultStoreArchives.directoryNamePrefix) }
    }

    /// Every file the store had is in the archive with the same bytes, apart from its shared memory, which SQLite
    /// rebuilds every time it opens. Opening it may have added an empty write-ahead log beside it before it failed.
    static func expectSetAsideExactly(_ before: [String: Data], in archive: URL) throws {
        let archived = try snapshot(of: archive)
        for (name, data) in before {
            #expect(archived[name] == data, "\(name)")
        }
        for (name, data) in archived where before[name] == nil {
            #expect(data.isEmpty, "\(name) was added")
        }
    }

    /// The store's database and write-ahead log, by name, with their contents. Not its shared memory, an index SQLite
    /// rebuilds.
    static func snapshot(of directory: URL) throws -> [String: Data] {
        let names = PersistedLocalVaultStoreFactory.storeFileURLs(storageDirectory: directory).map(\.lastPathComponent)
            .filter { !$0.hasSuffix("-shm") }
        var snapshot = [String: Data]()
        for name in names {
            let url = directory.appending(path: name)
            if let data = try? Data(contentsOf: url) {
                snapshot[name] = data
            }
        }
        return snapshot
    }
}

/// A model a newer version of Vault might store, which this one doesn't know.
@Model
final class FutureVaultRecord {
    var name: String

    init(name: String) {
        self.name = name
    }
}

/// The stores this suite copies from, each made once in this process and kept open until it ends, so nothing ever
/// closes, checkpoints or removes them while SwiftData might still be using them.
private actor StoreTemplates {
    static let shared = StoreTemplates()

    private var plainStores = [Int: (store: PersistedLocalVaultStore, url: URL)]()
    private var anotherModel: (container: ModelContainer, url: URL)?

    func plainStore(itemCount: Int) async throws -> URL {
        if let made = plainStores[itemCount] {
            return made.url
        }
        let directory = try StoreTestDirectories.make()
        let store = try PersistedLocalVaultStoreFactory(storageDirectory: directory, recoveryMode: .openOnly)
            .makeVaultStoreOrThrow()
        for _ in 0 ..< itemCount {
            try await store.insert(item: uniqueVaultItem().makeWritable())
        }
        let url = PersistedLocalVaultStoreDamageTests.storeURL(in: directory)
        plainStores[itemCount] = (store, url)
        return url
    }

    func storeWithAnotherModel() throws -> URL {
        if let anotherModel {
            return anotherModel.url
        }
        let url = try PersistedLocalVaultStoreDamageTests.storeURL(in: StoreTestDirectories.make())
        let container = try ModelContainer(
            for: FutureVaultRecord.self,
            configurations: ModelConfiguration("PersistedLocalVaultStore", url: url),
        )
        let context = ModelContext(container)
        context.insert(FutureVaultRecord(name: "from a newer version"))
        try context.save()
        anotherModel = (container, url)
        return url
    }
}

/// Directories for this suite's stores, one for each test, never removed while this process runs: a SwiftData
/// store has no way to be closed, and removing its files while it's open breaks SQLite's rules for it. Each run
/// removes the directories of runs whose process has ended.
private enum StoreTestDirectories {
    private static let root: URL = {
        let root = FileManager.default.temporaryDirectory.appending(path: "PersistedLocalVaultStoreDamageTests")
        let ended = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for run in ended {
            guard let pid = Int32(run.lastPathComponent), kill(pid, 0) != 0, errno == ESRCH else { continue }
            try? FileManager.default.removeItem(at: run)
        }
        return root.appending(path: String(ProcessInfo.processInfo.processIdentifier))
    }()

    static func make() throws -> URL {
        let directory = root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

/// Runs `body` with a directory of its own, which outlives any store opened in it (`StoreTestDirectories`).
private func withStoreDirectory<T>(_ body: (URL) async throws -> T) async throws -> T {
    try await body(StoreTestDirectories.make())
}
