import CryptoKit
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
        var vault = state.vault
        vault.openedPartWay = salvaged.unreadable
        #expect(salvaged.state.vault == vault)
    }

    /// A vault that opened part way before, and has lost more records since, counts them all.
    @Test
    func decodeSalvaging_vaultThatOpenedPartWayBefore_addsToWhatItCounted() throws {
        var state = try EncryptedVaultStoreTests.state(items: [uniqueVaultItem(), uniqueVaultItem()])
        state.vault.openedPartWay = VaultUnreadableRecords(items: 2, tags: 1)
        let data = try VaultUnlockServiceTests.UndecodablePayload.editing(
            EncryptedVaultPayload.encode(state).data,
        ) { json in
            var items = json["items"] as? [[String: Any]] ?? []
            items[0]["id"] = "not a UUID"
            json["items"] = items
        }

        let salvaged = try EncryptedVaultPayload.decodeSalvaging(
            VaultSlotPayload(version: EncryptedVaultPayload.currentVersion, data: data),
        )

        #expect(salvaged.unreadable == VaultUnreadableRecords(items: 1, tags: 0))
        #expect(salvaged.state.vault.openedPartWay == VaultUnreadableRecords(items: 3, tags: 1))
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

// MARK: - Removing the copies

extension VaultSetAsideTests {
    /// What a change does to the copies set aside.
    enum Change: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case deleteItem, updateItem, deleteVault, override, merge, killphrase

        var testDescription: String {
            rawValue
        }
    }

    /// A session on a vault holding one item with a killphrase, encrypted or plain, with a copy of a vault file set
    /// aside and the device key kept for it.
    struct RemovalHarness {
        let fileSystem: InMemorySlotFileSystem
        let deviceKeys: InMemoryDeviceKeyStore
        let copies: VaultSetAsideCopies
        let session: VaultStoreSession
        let item: VaultItem
        /// The encrypted vault, read without faults, or `nil` for a plain one.
        let fixture: EncryptedVaultFixture?
        /// What the session's changes reach the files through, when made with faults.
        let faults: FaultInjectingSlotFileSystem?

        static func make(
            plain: Bool,
            items: [VaultItem] = [uniqueVaultItem(killphrase: "gone")],
            openedPartWay: VaultUnreadableRecords? = nil,
            withFaults: Bool = false,
        ) async throws -> RemovalHarness {
            let fileSystem = InMemorySlotFileSystem()
            let directory = EncryptedVaultFixture.inMemoryDirectory
            let faults = withFaults ? FaultInjectingSlotFileSystem(wrapping: fileSystem) : nil
            let reached: any SlotFileSystem = faults ?? fileSystem
            let deviceKeys = InMemoryDeviceKeyStore()
            try deviceKeys.keepDeviceKeyForSetAsideCopies(SymmetricKey(size: .bits256))
            try EncryptedVaultSetAside(directory: directory, fileSystem: fileSystem).keep(Data("an older file".utf8))
            let copies = VaultSetAsideCopies(directory: directory, fileSystem: reached, deviceKeyStore: deviceKeys)
            let target: VaultStoreSession.Target
            var encrypted: EncryptedVaultFixture?
            if plain {
                let store = try PersistedLocalVaultStore.inMemory()
                for item in items {
                    try await store.insert(item: item.makeWritable())
                }
                target = .plain(store)
            } else {
                var state = try EncryptedVaultStoreTests.state(items: items)
                state.vault.openedPartWay = openedPartWay
                let fixture = try EncryptedVaultFixture(fileSystem: fileSystem, state: state)
                target = try await .unlocked(fixture.through(reached).openStore())
                encrypted = fixture
            }
            let session = VaultStoreSession(target: target, setAsideCopies: copies)
            // Only items shown always are listed: one shown only in search is the one it was made with.
            let listed = try await session.retrieve(query: .init()).items.first
            let item = try #require(listed ?? (plain ? nil : items.first))
            return RemovalHarness(
                fileSystem: fileSystem,
                deviceKeys: deviceKeys,
                copies: copies,
                session: session,
                item: item,
                fixture: encrypted,
                faults: faults,
            )
        }

        func make(_ change: Change) async throws {
            switch change {
            case .deleteItem: try await session.delete(id: item.id)
            case .updateItem: try await session.update(id: item.id, item: uniqueVaultItem().makeWritable())
            case .deleteVault: try await session.deleteVault()
            case .override: try await session.importAndOverrideVault(payload: anyVaultApplicationPayload())
            case .merge: try await session.importAndMergeVault(payload: anyVaultApplicationPayload())
            case .killphrase: #expect(await session.deleteItems(matchingKillphrase: "gone", using: testDigester))
            }
        }
    }

    /// Every change that deletes or replaces something the copies could still hold removes them first, and the
    /// device key kept for them, in an encrypted vault and in the plain one starting again leaves (MANIFESTO C6).
    @Test(arguments: Change.allCases, [false, true])
    func change_thatDeletesOrReplaces_removesTheCopiesAndTheirKey(change: Change, plain: Bool) async throws {
        let harness = try await RemovalHarness.make(plain: plain)

        try await harness.make(change)

        #expect(harness.fileSystem.setAsideNames().isEmpty)
        #expect(harness.deviceKeys.setAsideKey == nil)
        #expect(!harness.copies.exist)
    }

    /// Adding an item, a killphrase that matches nothing, or restoring into an empty vault, as after starting again,
    /// deletes nothing, so the copies stay, and no removal is left marked.
    @Test(arguments: [false, true])
    func change_thatDeletesNothing_keepsTheCopies(plain: Bool) async throws {
        let harness = try await RemovalHarness.make(plain: plain)
        try await harness.session.insert(item: uniqueVaultItem().makeWritable())
        #expect(await !harness.session.deleteItems(matchingKillphrase: "nothing", using: testDigester))
        let empty = try await RemovalHarness.make(plain: plain, items: [uniqueVaultItem()])
        try await empty.session.delete(id: empty.item.id)
        try EncryptedVaultSetAside(directory: EncryptedVaultFixture.inMemoryDirectory, fileSystem: empty.fileSystem)
            .keep(Data("kept again".utf8))
        try await empty.session.importAndOverrideVault(payload: anyVaultApplicationPayload())

        #expect(harness.fileSystem.setAsideNames().count == 1)
        #expect(harness.deviceKeys.setAsideKey != nil)
        #expect(!harness.fileSystem.fileNames(in: EncryptedVaultFixture.inMemoryDirectory)
            .contains(VaultSetAsideCopies.markerName))
        #expect(empty.fileSystem.setAsideNames().count == 1)
    }

    /// When the copies can't be removed, the change isn't made.
    @Test
    func change_whenTheCopiesCantBeRemoved_isntMade() async throws {
        let harness = try await RemovalHarness.make(plain: false, withFaults: true)
        let copyName = EncryptedVaultSetAside.fileName(for: Data("an older file".utf8))
        try #require(harness.faults).inject(.failEvery(stepNamed: "remove \(copyName)", fromStep: 1))

        await #expect(throws: (any Error).self) {
            try await harness.session.delete(id: harness.item.id)
        }

        #expect(try await harness.session.retrieve(query: .init()).items.count == 1)
    }

    /// Emptying the vault is never refused because the copies can't be removed. If neither the removal nor its mark
    /// could be written first, the removal is marked once the vault is empty, for the next launch to finish.
    @Test
    func deleteVault_whenTheMarkAndTheRemovalFail_marksTheRemovalAfterwards() async throws {
        let harness = try await RemovalHarness.make(plain: false, withFaults: true)
        let copyName = EncryptedVaultSetAside.fileName(for: Data("an older file".utf8))
        let faults = try #require(harness.faults)
        faults.inject(.failTheFirst(stepsNamed: [
            "create \(VaultSetAsideCopies.markerName)",
            "remove \(copyName)",
        ]))

        try await harness.session.deleteVault()

        faults.inject(nil)
        #expect(faults.log.filter { $0 == "create \(VaultSetAsideCopies.markerName)" }.count == 2)
        #expect(try #require(harness.fixture).savedState().items.isEmpty)
        #expect(harness.fileSystem.setAsideNames().count == 1)
        try VaultSetAsideCopies(
            directory: EncryptedVaultFixture.inMemoryDirectory,
            fileSystem: harness.fileSystem,
            deviceKeyStore: harness.deviceKeys,
        ).finishAMarkedRemoval()
        #expect(harness.fileSystem.setAsideNames().isEmpty)
        #expect(!harness.fileSystem.fileNames(in: EncryptedVaultFixture.inMemoryDirectory)
            .contains(VaultSetAsideCopies.markerName))
    }

    /// Emptying the vault that fails deletes nothing, so it leaves no removal marked for the next launch, and the
    /// copies stay.
    @Test
    func deleteVault_thatFails_leavesNoRemovalMarked() async throws {
        let harness = try await RemovalHarness.make(plain: false, withFaults: true)
        let faults = try #require(harness.faults)
        faults.inject(.failEvery(stepNamed: "create temp", fromStep: 1))

        await #expect(throws: (any Error).self) {
            try await harness.session.deleteVault()
        }

        faults.inject(nil)
        #expect(faults.log.contains("create \(VaultSetAsideCopies.markerName)"))
        #expect(!harness.fileSystem.fileNames(in: EncryptedVaultFixture.inMemoryDirectory)
            .contains(VaultSetAsideCopies.markerName))
        #expect(try #require(harness.fixture).savedState().items.count == 1)
        #expect(harness.fileSystem.setAsideNames().count == 1)
        #expect(harness.deviceKeys.setAsideKey != nil)
    }

    /// A killphrase stopped, or failing, at any step leaves the vault with what it matched, or the copies removed once
    /// the next launch finishes what it marked.
    @Test(arguments: [false, true])
    func killphrase_stoppedAtAnyStep_neverLeavesTheCopiesOnceItsDeleted(failsInstead: Bool) async throws {
        let clean = try await RemovalHarness.make(plain: false, withFaults: true)
        let faults = try #require(clean.faults)
        let before = faults.log.count
        try await clean.make(.killphrase)
        let stepCount = faults.log.count - before
        #expect(stepCount > 4)

        for step in 1 ... stepCount {
            let harness = try await RemovalHarness.make(plain: false, withFaults: true)
            let injector = try #require(harness.faults)
            injector.inject(failsInstead ? .fail(atSteps: [step]) : .crash(atStep: step))

            _ = await harness.session.deleteItems(matchingKillphrase: "gone", using: testDigester)
            injector.inject(nil)
            try VaultSetAsideCopies(
                directory: EncryptedVaultFixture.inMemoryDirectory,
                fileSystem: harness.fileSystem,
                deviceKeyStore: harness.deviceKeys,
            ).finishAMarkedRemoval()

            let isDeleted = try #require(harness.fixture).savedState().items.isEmpty
            #expect(!isDeleted || harness.fileSystem.setAsideNames().isEmpty, "stopped at step \(step)")
        }
    }
}

// MARK: - A vault that opened part way

extension VaultSetAsideTests {
    static func dataModel(on session: VaultStoreSession) async -> VaultDataModel {
        let dataModel = VaultDataModel(
            vaultStore: session,
            vaultTagStore: session,
            vaultImporter: session,
            vaultDeleter: session,
            vaultKillphraseDeleter: session,
            vaultOtpAutofillStore: VaultOTPAutofillStoreMock(),
            backupPasswordStore: BackupPasswordStoreMock(),
            killphraseKeyStore: StubKillphraseKeyStore(),
            killphraseRehashService: nil,
            searchPassphraseKeyStore: StubSearchPassphraseKeyStore(),
            searchPassphraseRehashService: nil,
            backupEventLogger: BackupEventLoggerMock(),
        )
        await dataModel.reloadData()
        return dataModel
    }

    /// What shows of a vault that opened part way after a killphrase: the notice and what it refuses.
    struct Shown: Equatable {
        var unreadable: VaultUnreadableRecords?
        var allowsChanges: Bool
        var refusesChanges: Bool
    }

    static func shown(by dataModel: VaultDataModel) async -> Shown {
        let refuses: Bool
        do {
            try dataModel.checkKeepingTheCopySetAside()
            refuses = false
        } catch {
            refuses = true
        }
        return Shown(
            unreadable: dataModel.unreadableRecords,
            allowsChanges: dataModel.allowsRemovingTheCopySetAside,
            refusesChanges: refuses,
        )
    }

    /// The vault says it opened part way from its own metadata, whether or not the copies are still there, so a
    /// killphrase that matches leaves the notice, and what it refuses, as one that matches nothing does.
    @Test
    func killphrase_matchingOrNot_leavesTheVaultShownTheSame() async throws {
        let openedPartWay = VaultUnreadableRecords(items: 1, tags: 0)
        var shown = [Shown]()
        for phrase in ["gone", "nothing"] {
            let harness = try await RemovalHarness.make(plain: false, openedPartWay: openedPartWay)
            let dataModel = await Self.dataModel(on: harness.session)
            let deleted = await harness.session.deleteItems(matchingKillphrase: phrase, using: testDigester)
            #expect(deleted == (phrase == "gone"))
            #expect(harness.fileSystem.setAsideNames().isEmpty == deleted)
            await dataModel.reloadData()
            shown.append(await Self.shown(by: dataModel))
        }

        #expect(shown[0] == shown[1])
        #expect(shown[0] == Shown(unreadable: openedPartWay, allowsChanges: false, refusesChanges: true))
    }

    /// Until it's allowed, nothing in a vault that opened part way is changed, deleted or restored over, and the
    /// copies stay; adding to it, or encrypting an item again, is fine. Once allowed, the first change removes the
    /// copies and forgets that it opened part way.
    @Test
    func dataModel_openedPartWay_refusesChangesUntilAllowed() async throws {
        let harness = try await RemovalHarness.make(plain: false, openedPartWay: .init(items: 1, tags: 0))
        let dataModel = await Self.dataModel(on: harness.session)
        let tagID = try await harness.session.insertTag(item: anyVaultItemTag().makeWritable())
        let refused: [@MainActor () async throws -> Void] = [
            { try await dataModel.update(itemID: harness.item.id, data: uniqueVaultItem().makeWritable()) },
            { try await dataModel.delete(itemID: harness.item.id) },
            { try await dataModel.update(tagID: tagID, data: anyVaultItemTag().makeWritable()) },
            { try await dataModel.delete(tagID: tagID) },
            { try await dataModel.importMerge(payload: anyVaultApplicationPayload()) },
            { try await dataModel.importOverride(payload: anyVaultApplicationPayload()) },
            { try await dataModel.deleteVault() },
        ]
        for change in refused {
            await #expect(throws: VaultCopySetAsideError.changesNotAllowedYet) {
                try await change()
            }
        }
        try await dataModel.insert(item: uniqueVaultItem().makeWritable())
        #expect(harness.fileSystem.setAsideNames().count == 1)

        await dataModel.allowRemovingTheCopySetAside()
        try await dataModel.delete(itemID: harness.item.id)

        #expect(harness.fileSystem.setAsideNames().isEmpty)
        #expect(await harness.session.unreadableRecords == nil)
    }

    /// Restoring over a vault holding only items shown in search still removes the copies: it isn't empty.
    @Test
    func override_vaultWithOnlySearchItems_removesTheCopies() async throws {
        let harness = try await RemovalHarness.make(plain: false, items: [uniqueVaultItem(visibility: .onlySearch)])

        try await harness.session.importAndOverrideVault(payload: anyVaultApplicationPayload())

        #expect(harness.fileSystem.setAsideNames().isEmpty)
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
        #expect(records.summary.contains("aside, still encrypted"))
    }

    @Test(arguments: [
        (VaultUnlockError.vaultUnreadable, AppUnlockFailure.vaultUnreadable),
        (.vaultCouldntBeSetAside, .vaultCouldntKeepACopy),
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

    /// Only a version above this one's is from a newer version of Vault: one below the first is damaged.
    @Test(arguments: [
        (UInt32(0), VaultUnlockError.vaultUnreadable),
        (EncryptedVaultPayload.currentVersion + 1, .vaultFromANewerVersion),
    ])
    func forAVaultThatDidntOpen_versionOnlyNewerAboveThisOne(version: UInt32, error: VaultUnlockError) {
        let mapped = VaultUnlockError
            .forAVaultThatDidntOpen(EncryptedVaultStoreError.unsupportedPayloadVersion(version))
        #expect(mapped as? VaultUnlockError == error)
    }
}

// MARK: - Starting again with the password off, and erasing

extension VaultSetAsideTests {
    /// With the password off, starting again keeps the device key for the copy, apart from the device key, so the
    /// copy can still be opened; an erase deletes both.
    @Test
    func startAgain_withThePasswordOff_keepsTheDeviceKeyForTheCopy() async throws {
        try await withTemporaryDirectory { directory in
            let harness = try await VaultEraseHarness.deviceKeyDevice(in: directory)
            let key = try #require(try harness.deviceKeys.deviceKey())

            try await harness.makeEraser().startAgainKeepingTheVaultSetAside()

            #expect(try harness.deviceKeys.deviceKey() == nil)
            #expect(harness.deviceKeys.setAsideKey.map { $0 == key } == true)
            #expect(try EncryptedVaultSetAside(directory: directory, fileSystem: LiveSlotFileSystem()).copies()
                .count == 1)

            try await harness.makeEraser().erase()

            #expect(harness.deviceKeys.setAsideKey == nil)
            #expect(try EncryptedVaultSetAside(directory: directory, fileSystem: LiveSlotFileSystem()).copies().isEmpty)
        }
    }

    /// Starting again never takes over an erase that was stopped part way: that erase deletes what it meant to.
    @Test
    func startAgain_afterAnEraseStoppedPartWay_throwsAndKeepsNothing() async throws {
        try await withTemporaryDirectory { directory in
            let harness = try await VaultEraseHarness.encryptedDevice(in: directory)
            var state = try harness.stateFile.read()
            state.transition = .erasing
            try harness.stateFile.write(state)

            await #expect(throws: VaultEraserError.anEraseIsUnfinished) {
                try await harness.makeEraser().startAgainKeepingTheVaultSetAside()
            }
            try await harness.makeEraser().erase()

            #expect(try EncryptedVaultSetAside(directory: directory, fileSystem: LiveSlotFileSystem()).copies().isEmpty)
        }
    }

    /// An erase that finds a start again running, here asked for while it reloads the widgets, waits for it and then
    /// runs in full.
    @Test
    func erase_whileStartingAgain_runsInFull() async throws {
        try await withTemporaryDirectory { directory in
            let harness = try await VaultEraseHarness.encryptedDevice(in: directory)
            let eraser = SharedMutex<VaultEraser?>(nil)
            let erasing = SharedMutex<Task<Void, any Error>?>(nil)
            let made = harness.makeEraser(whileReloadingWidgets: {
                guard let eraser = eraser.get({ $0 }) else { return }
                erasing.modify { running in
                    running = running ?? Task { _ = try await eraser.erase() }
                }
            })
            eraser.modify { $0 = made }

            try await made.startAgainKeepingTheVaultSetAside()
            try await #require(erasing.get { $0 }).value

            #expect(try EncryptedVaultSetAside(directory: directory, fileSystem: LiveSlotFileSystem()).copies().isEmpty)
        }
    }
}
