import Foundation
import FoundationExtensions
import Testing
@testable import VaultFeed

/// Copies of the encrypted vault file set aside: what decodes when a vault is damaged, starting again keeping the
/// vault aside, and that an erase and a killphrase delete every copy (G108 to G110 in `docs/security-model.md`).
@MainActor
struct VaultSetAsideTests {}

// MARK: - Decoding what decodes

extension VaultSetAsideTests {
    /// The items and tags that decode are kept, in order, and the rest are counted.
    @Test
    func decodeSalvaging_leavesOutAndCountsOnlyTheRecordsThatDontDecode() throws {
        let items = [uniqueVaultItem(), uniqueVaultItem(), uniqueVaultItem()]
        let tags = [anyVaultItemTag(), anyVaultItemTag()]
        let state = try EncryptedVaultStoreTests.state(items: items, tags: tags)
        let data = try VaultUnlockServiceTests.UndecodablePayload.editing(
            EncryptedVaultPayload.encode(state).data,
        ) { json in
            var items = json["items"] as? [[String: Any]] ?? []
            items[1]["id"] = "not a UUID"
            json["items"] = items
            var tags = json["tags"] as? [[String: Any]] ?? []
            tags[0] = ["title": 42]
            json["tags"] = tags
        }

        let salvaged = try EncryptedVaultPayload.decodeSalvaging(
            VaultSlotPayload(version: EncryptedVaultPayload.currentVersion, data: data),
        )

        #expect(salvaged.unreadable == VaultUnreadableRecords(items: 1, tags: 1))
        #expect(salvaged.state.items == [state.items[0], state.items[2]])
        #expect(salvaged.state.tags == [state.tags[1]])
        #expect(salvaged.state.vault == state.vault)
    }

    /// A payload that decodes in full is read as `decode(_:)` reads it, with nothing counted.
    @Test
    func decodeSalvaging_wholePayload_isTheVault() throws {
        let state = try EncryptedVaultStoreTests.state(items: [uniqueVaultItem()], tags: [anyVaultItemTag()])

        let salvaged = try EncryptedVaultPayload.decodeSalvaging(EncryptedVaultPayload.encode(state))

        #expect(salvaged.state == state)
        #expect(salvaged.unreadable == .none)
    }

    /// A newer payload is never salvaged: this version would drop what that one added.
    @Test
    func decodeSalvaging_newerVersion_throws() throws {
        let payload = try VaultSlotPayload(
            version: EncryptedVaultPayload.currentVersion + 1,
            data: VaultUnlockServiceTests.UndecodablePayload.oneItemMissingAField.make().data,
        )

        #expect(throws: EncryptedVaultStoreError.unsupportedPayloadVersion(EncryptedVaultPayload.currentVersion + 1)) {
            try EncryptedVaultPayload.decodeSalvaging(payload)
        }
    }
}

// MARK: - Killphrases

extension VaultSetAsideTests {
    /// A killphrase that fires deletes every copy set aside too: each is an older copy of every vault in the file, so
    /// it could hold what was just deleted (MANIFESTO C6).
    /// Deleting an item, or emptying the vault, deletes every copy set aside: the device keeps no memory of what was
    /// deleted (MANIFESTO C6).
    @Test(arguments: [false, true])
    func delete_deletesEveryCopySetAside(emptiesTheVault: Bool) async throws {
        let item = uniqueVaultItem()
        let fixture = try EncryptedVaultFixture(state: EncryptedVaultStoreTests.state(items: [item]))
        let fileSystem = try #require(fixture.file.fileSystem as? InMemorySlotFileSystem)
        try EncryptedVaultSetAside(directory: fixture.file.directory, fileSystem: fileSystem).keep(fixture.bytes())
        let sut = try await fixture.openStore()

        if emptiesTheVault {
            try await sut.deleteVault()
        } else {
            try await sut.delete(id: item.id)
        }

        #expect(fileSystem.setAsideNames().isEmpty)
    }

    @Test
    func killphrase_thatFires_deletesEveryCopySetAside() async throws {
        let item = uniqueVaultItem(killphrase: "gone")
        let fixture = try EncryptedVaultFixture(state: EncryptedVaultStoreTests.state(items: [item]))
        let fileSystem = try #require(fixture.file.fileSystem as? InMemorySlotFileSystem)
        try EncryptedVaultSetAside(directory: fixture.file.directory, fileSystem: fileSystem).keep(fixture.bytes())
        let sut = try await fixture.openStore()

        #expect(await sut.deleteItems(matchingKillphrase: "gone", using: testDigester))

        #expect(fileSystem.setAsideNames().isEmpty)
    }

    /// A phrase that matches nothing leaves the copies set aside as they are (MANIFESTO C2).
    @Test
    func killphrase_thatMatchesNothing_leavesTheCopiesSetAside() async throws {
        let fixture = try EncryptedVaultFixture(state: EncryptedVaultStoreTests.state(items: [
            uniqueVaultItem(killphrase: "red"),
        ]))
        let fileSystem = try #require(fixture.file.fileSystem as? InMemorySlotFileSystem)
        try EncryptedVaultSetAside(directory: fixture.file.directory, fileSystem: fileSystem).keep(fixture.bytes())
        let sut = try await fixture.openStore()

        #expect(await !sut.deleteItems(matchingKillphrase: "nothing", using: testDigester))

        #expect(fileSystem.setAsideNames().count == 1)
    }
}

// MARK: - Setting aside

extension VaultSetAsideTests {
    /// A copy cut short, as a crash while copying leaves it, is replaced with the whole file.
    @Test
    func keep_copyCutShort_replacesIt() throws {
        let fixture = try EncryptedVaultFixture()
        let fileSystem = try #require(fixture.file.fileSystem as? InMemorySlotFileSystem)
        let bytes = try fixture.bytes()
        let setAside = EncryptedVaultSetAside(directory: fixture.file.directory, fileSystem: fileSystem)
        let url = try setAside.keep(bytes)
        fileSystem.damage(url, .truncated(toLength: 100))

        try setAside.keep(bytes)

        #expect(try fileSystem.contents(of: url) == bytes)
        #expect(fileSystem.protection(of: url) == .complete)
    }
}

// MARK: - Erasing and starting again

extension VaultSetAsideTests {
    /// An erase removes every vault, and every copy set aside is one (G18).
    @Test
    func erase_removesEveryCopySetAside() async throws {
        try await withTemporaryDirectory { directory in
            let harness = try await VaultEraseHarness.encryptedDevice(in: directory)
            try Data("copy".utf8).write(to: directory.appending(path: EncryptedVaultSetAside.fileNamePrefix + "a"))

            try await harness.erase()

            try await harness.expectErased()
        }
    }

    /// Starting again after a vault didn't open sets the vault file aside, byte for byte, keeps the copies set aside
    /// before, and erases everything else as an erase does.
    @Test
    func startAgain_setsTheVaultFileAsideAndErasesEverythingElse() async throws {
        try await withTemporaryDirectory { directory in
            let harness = try await VaultEraseHarness.encryptedDevice(in: directory)
            let before = try harness.encryptedFileBytes()
            let earlier = directory.appending(path: EncryptedVaultSetAside.fileNamePrefix + "earlier")
            try Data("earlier".utf8).write(to: earlier)

            try await harness.makeEraser().startAgainKeepingTheVaultSetAside()

            let copy = directory.appending(path: EncryptedVaultSetAside.fileName(for: before))
            #expect(try Data(contentsOf: copy) == before)
            #expect(try Data(contentsOf: earlier) == Data("earlier".utf8))
            let others = try harness.fileNames().subtracting([copy.lastPathComponent, earlier.lastPathComponent])
            #expect(others.isSubset(of: VaultStorageRecoveryTests.plainStoreNames))
            #expect(await !harness.session.isLocked)
            #expect(try await harness.session.retrieve(query: .init()).items.isEmpty)
            for key in VaultIdentifiers.SecureStorageKey.allCases
                where VaultEraseHarness.keptKeychainItems[key] == nil
            {
                #expect(await !harness.isStored(key), "\(key)")
            }
        }
    }

    /// The app stops at any step of starting again. The vault file is always somewhere, as it was: still the vault
    /// file, or set aside. An erase the next launch finishes keeps it set aside.
    @Test
    func startAgain_stoppedAtAnyStep_neverLosesTheVaultFile() async throws {
        let stepCount = try await withTemporaryDirectory { directory in
            let harness = try await VaultEraseHarness.encryptedDevice(in: directory)
            harness.fileSystem.inject(nil)
            try await harness.makeEraser().startAgainKeepingTheVaultSetAside()
            return harness.fileSystem.log.filter { $0 != "unlock" }.count
        }
        #expect(stepCount > 5)

        for step in 1 ... stepCount {
            try await withTemporaryDirectory { directory in
                let harness = try await VaultEraseHarness.encryptedDevice(in: directory)
                let before = try harness.encryptedFileBytes()
                harness.fileSystem.inject(.crash(atStep: step))

                _ = try? await harness.makeEraser().startAgainKeepingTheVaultSetAside()
                _ = try await harness.relaunch()

                let places = [EncryptedVaultFile.fileName, EncryptedVaultSetAside.fileName(for: before)]
                let isKept = places.contains { (try? Data(contentsOf: directory.appending(path: $0))) == before }
                #expect(isKept, "stopped at step \(step)")
            }
        }
    }

    @Test(arguments: [
        (VaultUnreadableRecords(items: 1, tags: 0), "1 item in this vault couldn't be read."),
        (VaultUnreadableRecords(items: 3, tags: 0), "3 items in this vault couldn't be read."),
        (VaultUnreadableRecords(items: 0, tags: 2), "2 tags in this vault couldn't be read."),
        (VaultUnreadableRecords(items: 2, tags: 1), "2 items and 1 tag in this vault couldn't be read."),
    ])
    func summary_saysHowManyCouldntBeReadAndThatTheVaultIsKept(records: VaultUnreadableRecords, start: String) {
        #expect(records.summary.hasPrefix(start))
        #expect(records.summary.contains("set aside on this device, still encrypted"))
    }

    @Test(arguments: [
        (VaultUnlockError.vaultUnreadable, AppUnlockFailure.vaultUnreadable),
        (.vaultCouldntBeSetAside, .vaultUnreadable),
        (.vaultFromANewerVersion, .vaultFromANewerVersion),
        (.deviceKeyOpensNoVault, .failed),
    ])
    func forOpening_saysWhyTheVaultDidntOpen(error: VaultUnlockError, failure: AppUnlockFailure) {
        #expect(AppUnlockFailure.forOpening(error) == failure)
    }

    @Test
    func forOpening_anyOtherError_isAFailure() {
        struct Other: Error {}
        #expect(AppUnlockFailure.forOpening(Other()) == .failed)
    }
}
