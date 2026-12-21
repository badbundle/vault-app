import CryptoKit
import Foundation
import FoundationExtensions
import Testing
@testable import VaultFeed

/// Recovering at launch when the files it reads are damaged, or the keychain fails: rows J1, J2, R1 to R3, W8, C2 and
/// K2
/// to K4 of `docs/vault-storage-states.md`.
///
/// Recovery deletes files, so each test checks it deletes nothing it couldn't show was safe to delete.
struct VaultStorageRecoveryDamageTests {
    private let directory = EncryptedVaultFixture.inMemoryDirectory

    /// A storage state that doesn't read, damaged or written by a newer version, says nothing about which file is
    /// the vault. Recovery stops, and every file stays as it was (J1, J2).
    @Test(arguments: DamagedStateFile.allCases)
    func recover_stateFileThatDoesntRead_throwsAndTouchesNothing(stateFile: DamagedStateFile) throws {
        let fileSystem = InMemorySlotFileSystem()
        try makeEveryVaultFile(in: fileSystem)
        fileSystem.setContents(
            stateFile.contents,
            at: directory.appending(path: VaultStorageStateFile.fileName),
            protection: .completeUntilFirstUserAuthentication,
        )
        let before = snapshot(of: fileSystem)

        #expect(throws: (any Error).self) {
            try recovery(fileSystem).recoverAtLaunch()
        }

        #expect(snapshot(of: fileSystem) == before)
    }

    /// The extensions read a state they can't decode as not plain, so they never open the plain store then (J1).
    @Test(arguments: DamagedStateFile.allCases)
    func extensions_stateFileThatDoesntRead_isNotPlain(stateFile: DamagedStateFile) throws {
        let fileSystem = InMemorySlotFileSystem()
        fileSystem.setContents(
            stateFile.contents,
            at: directory.appending(path: VaultStorageStateFile.fileName),
            protection: .completeUntilFirstUserAuthentication,
        )

        #expect(throws: (any Error).self) {
            try VaultStorageStateFile(directory: directory, fileSystem: fileSystem).readWithoutRecovering()
        }
    }

    /// With the password on, recovery never reads the encrypted file, so a damaged one opens no failure screen
    /// here: the lock screen finds it (R1). Nothing is deleted, and a leftover device key that can't be shown to open
    /// nothing is kept.
    @Test(arguments: [FileDamage.emptied, .truncated(toLength: 100), .overwritten(atOffset: 8, with: Data([0, 2]))])
    func recover_passwordModeWithADamagedEncryptedFile_isPasswordAndDeletesNothing(damage: FileDamage) throws {
        let fileSystem = InMemorySlotFileSystem()
        let deviceKeys = InMemoryDeviceKeyStore(key: SymmetricKey(size: .bits256))
        try makeEncryptedFile(in: fileSystem)
        try VaultStorageStateFile(directory: directory, fileSystem: fileSystem).write(.init(mode: .password))
        fileSystem.damage(encryptedFileURL, damage)
        let before = snapshot(of: fileSystem)

        #expect(try recovery(fileSystem, deviceKeys: deviceKeys).recoverAtLaunch() == .password)

        #expect(snapshot(of: fileSystem) == before)
        #expect(deviceKeys.key != nil)
    }

    /// A turn off or on that was stopped part way is settled by trying the device key on the file. If the file
    /// doesn't read as a slot file, even with its header put back, recovery stops: nothing is deleted, and the
    /// journal stays (R2).
    @Test(arguments: [VaultStorageState.Transition.turningOff, .turningOn])
    func recover_turningThePasswordOffOrOnWithADamagedFile_throwsAndChangesNothing(
        transition: VaultStorageState.Transition,
    ) throws {
        let fileSystem = InMemorySlotFileSystem()
        let deviceKeys = InMemoryDeviceKeyStore(key: SymmetricKey(size: .bits256))
        try makeEncryptedFile(in: fileSystem)
        try VaultStorageStateFile(directory: directory, fileSystem: fileSystem)
            .write(.init(mode: .password, transition: transition))
        fileSystem.damage(encryptedFileURL, .truncated(toLength: 7))
        let before = snapshot(of: fileSystem)

        #expect(throws: VaultSlotFileError.notASlotFile) {
            try recovery(fileSystem, deviceKeys: deviceKeys).recoverAtLaunch()
        }

        #expect(snapshot(of: fileSystem) == before)
        #expect(deviceKeys.key != nil)
    }

    /// The conversion committed and the plain store is being deleted, but the encrypted file's header doesn't read:
    /// the plain store might be the only copy that reads, so it stays (R3).
    @Test(arguments: [SlotFileRegion.magic, .version, .slotCount, .reserved])
    func recover_deletingThePlainStoreWithADamagedEncryptedFile_deletesNothing(region: SlotFileRegion) throws {
        let fileSystem = InMemorySlotFileSystem()
        let contents = try makeEncryptedFile(in: fileSystem)
        try makePlainStoreFiles(in: fileSystem)
        try VaultStorageStateFile(directory: directory, fileSystem: fileSystem)
            .write(.init(mode: .password, transition: .deletingPlainStore(archives: [])))
        fileSystem.damage(encryptedFileURL, region.flipped(in: contents))
        let before = snapshot(of: fileSystem)

        #expect(throws: VaultStorageRecovery.Failure.plainStoreWithoutEncryptedFile) {
            try recovery(fileSystem).recoverAtLaunch()
        }

        #expect(snapshot(of: fileSystem) == before)
    }

    /// The plain store's write-ahead log or shared memory, without its database, isn't a plain store: with no
    /// journal, a stray encrypted file beside them might be the vault, so nothing is deleted (C2).
    @Test(arguments: [["-wal"], ["-shm"], ["-wal", "-shm"]])
    func recover_plainWithOnlyTheStoresSidecarsAndAnEncryptedFile_deletesNothing(suffixes: [String]) throws {
        let fileSystem = InMemorySlotFileSystem()
        try makeEncryptedFile(in: fileSystem)
        let storeURL = PersistedLocalVaultStoreFactory.storeFileURLs(storageDirectory: directory)[0]
        for suffix in suffixes {
            fileSystem.setContents(
                Data("sidecar".utf8),
                at: URL(filePath: storeURL.path + suffix),
                protection: .completeUntilFirstUserAuthentication,
            )
        }
        let before = snapshot(of: fileSystem)

        #expect(throws: VaultStorageRecovery.Failure.encryptedFileWithoutPlainStore) {
            try recovery(fileSystem).recoverAtLaunch()
        }

        #expect(snapshot(of: fileSystem) == before)
    }

    /// With the password off, recovery checks the device key is there. If the keychain fails, it stops, deleting
    /// nothing, rather than saying the key is missing (K3).
    @Test
    func recover_deviceKeyModeWithTheKeychainFailing_throwsAndDeletesNothing() throws {
        let fileSystem = InMemorySlotFileSystem()
        let deviceKeys = InMemoryDeviceKeyStore(key: SymmetricKey(size: .bits256))
        try makeEncryptedFile(in: fileSystem)
        try VaultStorageStateFile(directory: directory, fileSystem: fileSystem).write(.init(mode: .deviceKey))
        deviceKeys.failToRead()
        let before = snapshot(of: fileSystem)

        #expect(throws: InMemoryDeviceKeyStore.Failure.self) {
            try recovery(fileSystem, deviceKeys: deviceKeys).recoverAtLaunch()
        }

        #expect(snapshot(of: fileSystem) == before)
    }

    /// With the password off and no device key, as after an unencrypted computer backup was restored onto another
    /// iPhone, recovery reports the key missing, and deletes nothing (K2).
    @Test
    func recover_deviceKeyModeWithoutTheKey_reportsItMissingAndDeletesNothing() throws {
        let fileSystem = InMemorySlotFileSystem()
        try makeEncryptedFile(in: fileSystem)
        try VaultStorageStateFile(directory: directory, fileSystem: fileSystem).write(.init(mode: .deviceKey))
        let before = snapshot(of: fileSystem)

        #expect(throws: VaultStorageRecovery.Failure.deviceKeyMissing) {
            try recovery(fileSystem).recoverAtLaunch()
        }

        #expect(snapshot(of: fileSystem) == before)
    }

    /// A turn off or on stopped part way, while the keychain fails: recovery can't tell which form the vault is in,
    /// so it stops, and the journal stays for the next launch (K4).
    @Test
    func recover_turningThePasswordOffWithTheKeychainFailing_throwsAndChangesNothing() throws {
        let fileSystem = InMemorySlotFileSystem()
        let deviceKeys = InMemoryDeviceKeyStore(key: SymmetricKey(size: .bits256))
        try makeEncryptedFile(in: fileSystem)
        try VaultStorageStateFile(directory: directory, fileSystem: fileSystem)
            .write(.init(mode: .password, transition: .turningOff))
        deviceKeys.failToRead()
        let before = snapshot(of: fileSystem)

        #expect(throws: InMemoryDeviceKeyStore.Failure.self) {
            try recovery(fileSystem, deviceKeys: deviceKeys).recoverAtLaunch()
        }

        #expect(snapshot(of: fileSystem) == before)
    }

    /// Reading the directory fails, as it does on storage that's failing: recovery stops before deleting anything
    /// (W8).
    @Test(arguments: [VaultStorageState.Mode.plain, .password])
    func recover_directoryUnreadable_throwsAndDeletesNothing(mode: VaultStorageState.Mode) throws {
        let base = InMemorySlotFileSystem()
        try makeEveryVaultFile(in: base)
        try VaultStorageStateFile(directory: directory, fileSystem: base)
            .write(.init(mode: mode, transition: mode == .plain ? .encrypting : nil))
        let fileSystem = FaultInjectingSlotFileSystem(wrapping: base)
        fileSystem.inject(.failEvery(stepNamed: "list directory", fromStep: 1), errorCode: .EIO)
        let before = snapshot(of: base)

        #expect(throws: POSIXError(.EIO)) {
            try recovery(fileSystem).recoverAtLaunch()
        }

        #expect(snapshot(of: base) == before)
    }
}

// MARK: - Helpers

extension VaultStorageRecoveryDamageTests {
    /// State files that don't decode.
    enum DamagedStateFile: CaseIterable, Sendable {
        case empty
        case notJSON
        case cutShort
        /// A mode a newer version of Vault added.
        case unknownMode
        /// A transition a newer version of Vault added.
        case unknownTransition

        var contents: Data {
            switch self {
            case .empty: Data()
            case .notJSON: Data("not json".utf8)
            case .cutShort: Data(#"{"mode":"pass"#.utf8)
            case .unknownMode: Data(#"{"mode":"hardwareKey"}"#.utf8)
            case .unknownTransition: Data(#"{"mode":"password","transition":{"rekeying":{}}}"#.utf8)
            }
        }
    }

    private var encryptedFileURL: URL {
        directory.appending(path: EncryptedVaultFile.fileName)
    }

    /// A real encrypted file, with every slot random.
    @discardableResult
    private func makeEncryptedFile(in fileSystem: InMemorySlotFileSystem) throws -> VaultSlotFile {
        let contents = try VaultSlotFile(kdfParameters: EncryptedVaultFixture.kdfParameters)
        try fileSystem.createFile(at: encryptedFileURL, contents: contents.bytes)
        return contents
    }

    /// Stand-ins for the plain store's database and its sidecars.
    private func makePlainStoreFiles(in fileSystem: InMemorySlotFileSystem) throws {
        for url in PersistedLocalVaultStoreFactory.storeFileURLs(storageDirectory: directory) {
            try fileSystem.createFile(
                at: url,
                contents: Data("plain".utf8),
                protection: .completeUntilFirstUserAuthentication,
            )
        }
    }

    /// The encrypted file, a temp file, and the plain store.
    private func makeEveryVaultFile(in fileSystem: InMemorySlotFileSystem) throws {
        try makeEncryptedFile(in: fileSystem)
        try fileSystem.createFile(
            at: directory.appending(path: EncryptedVaultFile.temporaryFilePrefix + "a"),
            contents: Data("temp".utf8),
        )
        try makePlainStoreFiles(in: fileSystem)
    }

    /// Every file's name and contents.
    private func snapshot(of fileSystem: InMemorySlotFileSystem) -> [String: Data?] {
        Dictionary(uniqueKeysWithValues: fileSystem.fileNames(in: directory).map { name in
            (name, try? fileSystem.contents(of: directory.appending(path: name)))
        })
    }

    private func recovery(
        _ fileSystem: any SlotFileSystem,
        deviceKeys: InMemoryDeviceKeyStore = InMemoryDeviceKeyStore(),
    ) -> VaultStorageRecovery {
        VaultStorageRecovery(
            directory: directory,
            fileSystem: fileSystem,
            deviceKeyStore: deviceKeys,
            attemptStorage: VaultStorageRecoveryTests.attempts(count: nil),
        )
    }
}
