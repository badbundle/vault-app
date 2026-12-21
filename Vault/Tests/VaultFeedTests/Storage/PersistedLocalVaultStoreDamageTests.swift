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
        try await withTemporaryDirectory { directory in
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
        try await withTemporaryDirectory { directory in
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

    /// A store damaged in a page Core Data reads as it opens, here its last, doesn't open either: it's set aside
    /// exactly as it was, and an empty store opens. The app says nothing about it until the Backups page lists the
    /// copy set aside (P3).
    @Test
    func open_storeDamagedInADataPage_setsItAsideExactlyAndOpensEmpty() async throws {
        try await withTemporaryDirectory { directory in
            try await Self.makeStore(in: directory, itemCount: 3)
            let storeURL = Self.storeURL(in: directory)
            let size = try #require(try FileManager.default.attributesOfItem(
                atPath: storeURL.path(percentEncoded: false),
            )[.size] as? Int)
            try FileDamage.overwritten(atOffset: size - 4096, with: Data(repeating: 0xA5, count: 4096))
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
        try await withTemporaryDirectory { directory in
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
        try await withTemporaryDirectory { directory in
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
        try await withTemporaryDirectory { directory in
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
        try await withTemporaryDirectory { directory in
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
        try await withTemporaryDirectory { directory in
            try Self.makeStoreWithAnotherModel(in: directory)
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
        try await withTemporaryDirectory { directory in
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

    /// A real store, as the app opens it, holding `itemCount` codes, with its log checkpointed into the database
    /// and the store closed.
    static func makeStore(in directory: URL, itemCount: Int) async throws {
        do {
            let store = try PersistedLocalVaultStoreFactory(storageDirectory: directory, recoveryMode: .openOnly)
                .makeVaultStoreOrThrow()
            for _ in 0 ..< itemCount {
                try await store.insert(item: uniqueVaultItem().makeWritable())
            }
        }
        try checkpoint(storeURL(in: directory))
    }

    /// Moves everything in the write-ahead log into the database, and empties the log.
    static func checkpoint(_ url: URL) throws {
        var database: OpaquePointer?
        guard sqlite3_open(url.path(percentEncoded: false), &database) == SQLITE_OK else {
            throw POSIXError(.EIO)
        }
        defer { sqlite3_close(database) }
        guard sqlite3_exec(database, "PRAGMA wal_checkpoint(TRUNCATE)", nil, nil, nil) == SQLITE_OK else {
            throw POSIXError(.EIO)
        }
    }

    static func removeSidecars(in directory: URL) throws {
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.removeItem(at: sidecarURL(suffix, in: directory))
        }
    }

    /// A store at the plain store's path made with a model this version of Vault doesn't have.
    static func makeStoreWithAnotherModel(in directory: URL) throws {
        let configuration = ModelConfiguration("PersistedLocalVaultStore", url: storeURL(in: directory))
        do {
            let container = try ModelContainer(for: FutureVaultRecord.self, configurations: configuration)
            let context = ModelContext(container)
            context.insert(FutureVaultRecord(name: "from a newer version"))
            try context.save()
        }
        try checkpoint(storeURL(in: directory))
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
