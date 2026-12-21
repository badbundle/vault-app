import Foundation
import FoundationExtensions
import Testing
@testable import VaultFeed

/// Unlocking an encrypted vault file that's damaged, at each place it can be damaged: rows E2 to E9 and K1 of
/// `docs/vault-storage-states.md`.
///
/// Every test checks that unlocking leaves the file exactly as it was, so nothing that can't be read is ever
/// overwritten, and what the user sees: a wrong password, or an error.
extension VaultUnlockServiceTests {
    /// A file that isn't a slot file any more, or is the wrong length, is refused before the attempt is counted or
    /// anything is derived (E2), as is one whose version is above this one, most likely a newer app's (E3).
    @Test(arguments: [
        DamageCase(.emptied, throws: .notASlotFile),
        DamageCase(.truncated(toLength: 7), throws: .notASlotFile),
        DamageCase(.truncated(toLength: 10), throws: .malformed),
        DamageCase(.truncated(toLength: VaultSlotFile.Header.length), throws: .malformed),
        DamageCase(
            .truncated(toLength: VaultSlotFile.Header.length + VaultSlotFile.minimumSlotSize),
            throws: .malformed,
        ),
        DamageCase(.truncated(toLength: fileLength - 1), throws: .malformed),
        DamageCase(.appended(Data([0])), throws: .malformed),
        DamageCase(.overwritten(atOffset: 8, with: Data([0, 2])), throws: .unsupportedVersion(2)),
    ])
    func unlock_fileThatIsntASlotFileAnyMore_throwsBeforeCountingAndLeavesTheFile(damage: DamageCase) async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])])
        let before = try sut.damageFile(damage)

        await #expect(throws: damage.error) {
            try await sut.service.unlock(password: "real")
        }

        #expect(try sut.fileSystem.contents(of: sut.file.url) == before)
        #expect(!sut.log.value.contains("count the attempt"))
        #expect(!sut.log.value.contains("derive"))
        #expect(await sut.session.isLocked)
    }

    /// A header damaged only in fields with one right value is put back as the file is read, so every password,
    /// right, duress or wrong, does the same work as with a header that isn't damaged, in the same order: the attempt
    /// counted, one derivation, a trial of every slot, and one body, held to the same deadline. The right password and
    /// the duress one open their vaults, and a wrong one is wrong, just as with the header intact. The file is left as
    /// it was (E3).
    @Test
    func unlock_headerDamagedInFieldsWithOneRightValue_doesTheSameWorkForEveryPassword() async throws {
        let regions: [SlotFileRegion?] = [nil, .magic, .version, .slotCount, .slotSize, .kdfID, .zeroGap, .reserved]
        var work = [[String]]()
        var waits = [[Duration]]()
        for region in regions {
            for password in ["real", "duress", "wrong"] {
                let real = uniqueVaultItem()
                let duress = uniqueVaultItem()
                let sut = try makeSUT(vaults: [
                    .init(password: "real", slot: realSlot, items: [real]),
                    .init(password: "duress", slot: duressSlot, items: [duress]),
                ])
                let before = try region.map { try sut.damageFile(region: $0) }
                let start = sut.clock.now

                let result = try await sut.service.unlock(password: password)

                let what = "\(region?.testDescription ?? "intact"), \(password)"
                if password == "wrong" {
                    #expect(result == .wrongPassword(reachesEraseThreshold: false), "\(what)")
                } else {
                    #expect(result == .unlocked, "\(what)")
                    let opened = try await sut.session.retrieve(query: .init()).items.map(\.id)
                    #expect(opened == [password == "real" ? real.id : duress.id], "\(what)")
                }
                if let before {
                    #expect(try sut.fileSystem.contents(of: sut.file.url) == before, "\(what)")
                }
                work.append(sut.log.value.filter { step in
                    step == "count the attempt" || step == "derive" || step.hasPrefix("try slot ")
                        || step == "open a body"
                })
                waits.append(sut.clock.sleeps.map { start.duration(to: $0) })
            }
        }

        let expected = ["count the attempt", "derive"] + VaultSlotFile.slotIndices.map { "try slot \($0)" }
            + ["open a body"]
        #expect(work.count == regions.count * 3)
        #expect(work.allSatisfy { $0 == expected })
        #expect(Set(waits).count == 1)
        #expect(waits.first == [deadline])
    }

    /// Once a vault whose header was damaged only in fields with one right value opens, its next save writes the
    /// header back as it should be (E3).
    @Test(arguments: [SlotFileRegion.magic, .version, .slotCount, .slotSize, .kdfID, .zeroGap, .reserved])
    func unlock_headerDamagedInAFieldWithOneRightValue_isWrittenBackByTheNextSave(region: SlotFileRegion) async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])])
        let intact = try #require(try sut.fileSystem.contents(of: sut.file.url)).prefix(VaultSlotFile.Header.length)
        try sut.damageFile(region: region)
        #expect(try await sut.service.unlock(password: "real") == .unlocked)

        try await sut.session.insert(item: uniqueVaultItem().makeWritable())

        let saved = try #require(try sut.fileSystem.contents(of: sut.file.url))
        #expect(saved.prefix(VaultSlotFile.Header.length) == intact)
        #expect(throws: Never.self) { try VaultSlotFile(bytes: saved) }
        #expect(try await sut.savedItemCount(inSlot: realSlot, password: "real") == 2)
    }

    /// A header damaged in what the key is derived from still reads as a header, but the right password derives
    /// another key, which opens no slot. It can't be told from a wrong password, so it's counted as one (E4). The
    /// file is left as it was.
    @Test(arguments: [SlotFileRegion.argon2Memory, .argon2Passes, .argon2Lanes, .salt])
    func unlock_headerDamagedInWhatTheKeyIsDerivedFrom_isAWrongPasswordAndLeavesTheFile(
        region: SlotFileRegion,
    ) async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])])
        let before = try sut.damageFile(region: region)

        let result = try await sut.service.unlock(password: "real")

        #expect(result == .wrongPassword(reachesEraseThreshold: false))
        #expect(try sut.fileSystem.contents(of: sut.file.url) == before)
        #expect(await sut.session.isLocked)
    }

    /// A vault whose slot nonce or key box is damaged can't be told from a slot with no vault in it: its password
    /// is wrong (E5). Every other vault in the file still opens, and the file is left as it was.
    @Test(arguments: [SlotFileRegion.slotNonce(4), .keyBox(4)])
    func unlock_slotDamagedBeforeItsBody_isAWrongPasswordForThatVaultOnly(region: SlotFileRegion) async throws {
        let duressItem = uniqueVaultItem()
        let sut = try makeSUT(vaults: [
            .init(password: "real", slot: realSlot, items: [uniqueVaultItem()]),
            .init(password: "duress", slot: duressSlot, items: [duressItem]),
        ])
        let before = try sut.damageFile(region: region)

        #expect(try await sut.service.unlock(password: "real") == .wrongPassword(reachesEraseThreshold: false))
        #expect(try await sut.service.unlock(password: "duress") == .unlocked)

        #expect(try await sut.session.retrieve(query: .init()).items == [duressItem])
        #expect(try sut.fileSystem.contents(of: sut.file.url) == before)
    }

    /// A vault whose body is damaged anywhere doesn't open: the body is one authenticated box (E6). The password
    /// was right, so the attempt isn't left counted: ten tries of the right password on a damaged vault mustn't
    /// erase it. Every other vault still opens, and the file is left as it was.
    @Test(arguments: [SlotFileRegion.bodyStart(4), .bodyMiddle(4), .slotEnd(4)])
    func unlock_bodyDamaged_throwsResetsTheCountAndLeavesTheFile(region: SlotFileRegion) async throws {
        let sut = try makeSUT(vaults: [
            .init(password: "real", slot: realSlot, items: [uniqueVaultItem()]),
            .init(password: "duress", slot: duressSlot, items: []),
        ])
        let before = try sut.damageFile(region: region)
        // The ninth wrong attempt in a row, a day ago, so this one isn't delayed: a tenth would erase.
        sut.attemptStorage.setRecord(
            count: AppLockPasswordAttemptCounter.eraseThreshold - 1,
            latestAt: sut.attemptClock.now,
        )
        sut.attemptClock.advance(by: .seconds(86400))

        await #expect(throws: VaultUnlockError.vaultUnreadable) {
            try await sut.service.unlock(password: "real")
        }

        #expect(try sut.attemptStorage.load() == nil)
        #expect(try sut.fileSystem.contents(of: sut.file.url) == before)
        #expect(await sut.session.isLocked)
        #expect(try await sut.service.unlock(password: "duress") == .unlocked)
    }

    /// Damage in another vault's slot changes nothing for this one (E7).
    @Test(arguments: [SlotFileRegion.slotNonce(11), .keyBox(11), .bodyMiddle(11), .slotEnd(15)])
    func unlock_anotherSlotDamaged_opensThisVault(region: SlotFileRegion) async throws {
        let item = uniqueVaultItem()
        let sut = try makeSUT(vaults: [
            .init(password: "real", slot: realSlot, items: [item]),
            .init(password: "duress", slot: duressSlot, items: []),
        ])
        try sut.damageFile(region: region)

        #expect(try await sut.service.unlock(password: "real") == .unlocked)
        #expect(try await sut.session.retrieve(query: .init()).items == [item])
    }

    /// A vault saved by a newer version of Vault isn't opened, so this version can't drop what that one added by
    /// saving over it (E8). The password was right, so the count is reset.
    @Test
    func unlock_vaultFromANewerVersion_throwsResetsTheCountAndLeavesTheFile() async throws {
        let payload = try VaultSlotPayload(
            version: EncryptedVaultPayload.currentVersion + 1,
            data: EncryptedVaultPayload.encode(.empty).data,
        )
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [], payload: payload)])
        let before = try sut.fileSystem.contents(of: sut.file.url)
        sut.attemptStorage.setRecord(count: 4, latestAt: sut.attemptClock.now)

        await #expect(throws: VaultUnlockError.vaultFromANewerVersion) {
            try await sut.service.unlock(password: "real")
        }

        #expect(try sut.attemptStorage.load() == nil)
        #expect(try sut.fileSystem.contents(of: sut.file.url) == before)
        #expect(await sut.session.isLocked)
    }

    /// A body that opens, holding a payload that doesn't decode even without its damaged records: not JSON, empty, cut
    /// short, missing what every payload has, or with the vault's own metadata damaged (E9). None of the vault opens,
    /// and the file is left as it was.
    @Test(arguments: [UndecodablePayload.notJSON, .empty, .cutShort, .withoutItems, .vaultMetadataDamaged])
    func unlock_payloadThatDoesntDecode_throwsResetsTheCountAndLeavesTheFile(
        payload: UndecodablePayload,
    ) async throws {
        let sut = try makeSUT(vaults: [
            .init(password: "real", slot: realSlot, items: [], payload: payload.make()),
        ])
        let before = try sut.fileSystem.contents(of: sut.file.url)
        sut.attemptStorage.setRecord(count: 4, latestAt: sut.attemptClock.now)

        await #expect(throws: VaultUnlockError.vaultUnreadable) {
            try await sut.service.unlock(password: "real")
        }

        #expect(try sut.attemptStorage.load() == nil)
        #expect(try sut.fileSystem.contents(of: sut.file.url) == before)
        #expect(await sut.session.isLocked)
        #expect(try sut.inMemoryFileSystem().setAsideNames().isEmpty)
    }

    /// A payload with an item or a tag damaged opens without it, says how many it couldn't read, and sets the file
    /// aside first, byte for byte, because the next save writes the vault back without them (E9).
    @Test(arguments: [UndecodablePayload.oneItemMissingAField, .oneTagMissingAField])
    func unlock_payloadWithARecordDamaged_opensWhatDecodesAndSetsTheFileAside(
        payload: UndecodablePayload,
    ) async throws {
        let sut = try makeSUT(vaults: [
            .init(password: "real", slot: realSlot, items: [], payload: payload.make()),
        ])
        let before = try #require(try sut.fileSystem.contents(of: sut.file.url))

        #expect(try await sut.service.unlock(password: "real") == .unlocked)

        let unreadable = try #require(await sut.session.unreadableRecords)
        let isItem = payload == .oneItemMissingAField
        #expect(unreadable == VaultUnreadableRecords(items: isItem ? 1 : 0, tags: isItem ? 0 : 1))
        #expect(try await sut.session.retrieve(query: .init()).items.count == (isItem ? 1 : 2))
        let names = try sut.inMemoryFileSystem().setAsideNames()
        #expect(names == [EncryptedVaultSetAside.fileName(for: before)])
        let copy = EncryptedVaultFixture.inMemoryDirectory.appending(path: names[0])
        #expect(try sut.fileSystem.contents(of: copy) == before)
        #expect(try sut.fileSystem.contents(of: sut.file.url) == before)
    }

    /// A vault that opened without some records can be added to, but nothing in it is changed or deleted, which would
    /// remove the copy of it kept aside, until the user allows it (E11).
    @Test
    @MainActor
    func dataModel_vaultOpenedPartWay_changesNothingUntilAllowed() async throws {
        let sut = try makeSUT(vaults: [
            .init(password: "real", slot: realSlot, items: [], payload: UndecodablePayload.oneItemMissingAField.make()),
        ])
        #expect(try await sut.service.unlock(password: "real") == .unlocked)
        let dataModel = VaultDataModel(
            vaultStore: sut.session,
            vaultTagStore: sut.session,
            vaultImporter: sut.session,
            vaultDeleter: sut.session,
            vaultKillphraseDeleter: sut.session,
            vaultOtpAutofillStore: VaultOTPAutofillStoreMock(),
            backupPasswordStore: BackupPasswordStoreMock(),
            killphraseKeyStore: StubKillphraseKeyStore(),
            killphraseRehashService: nil,
            searchPassphraseKeyStore: StubSearchPassphraseKeyStore(),
            searchPassphraseRehashService: nil,
            backupEventLogger: BackupEventLoggerMock(),
        )
        await dataModel.reloadData()
        let item = try #require(dataModel.items.first)
        #expect(dataModel.unreadableRecords != nil)

        await #expect(throws: VaultCopySetAsideError.changesNotAllowedYet) {
            try await dataModel.delete(itemID: item.id)
        }
        await #expect(throws: VaultCopySetAsideError.changesNotAllowedYet) {
            try await dataModel.deleteVault()
        }
        try await dataModel.insert(item: uniqueVaultItem().makeWritable())

        await dataModel.allowRemovingTheCopySetAside()
        try await dataModel.delete(itemID: item.id)
        #expect(try await sut.session.retrieve(query: .init()).items.count == 1)
    }

    /// A damaged vault says it opened part way from its own metadata, through a lock and the next unlock, so a
    /// killphrase that matches leaves the notice, and what it refuses, as one that matches nothing does (C2, E11).
    /// Only the deletion, and the copy it removes, differ.
    @Test
    @MainActor
    func killphrase_onAVaultThatOpenedPartWay_leavesItShownTheSameOnceItsOpenAgain() async throws {
        var shown = [String: [VaultSetAsideTests.Shown]]()
        for phrase in ["gone", "nothing"] {
            let state = try EncryptedVaultStoreTests.state(items: [
                uniqueVaultItem(killphrase: "gone"),
                uniqueVaultItem(),
            ])
            let data = try UndecodablePayload.editing(EncryptedVaultPayload.encode(state).data) { json in
                var items = json["items"] as? [[String: Any]] ?? []
                items[1]["createdDate"] = nil
                json["items"] = items
            }
            let sut = try makeSUT(
                vaults: [.init(
                    password: "real",
                    slot: realSlot,
                    items: [],
                    payload: VaultSlotPayload(version: EncryptedVaultPayload.currentVersion, data: data),
                )],
                removesCopiesSetAside: true,
            )
            #expect(try await sut.service.unlock(password: "real") == .unlocked)
            let dataModel = await VaultSetAsideTests.dataModel(on: sut.session)
            let opened = await VaultSetAsideTests.shown(by: dataModel)

            let deleted = await sut.session.deleteItems(matchingKillphrase: phrase, using: testDigester)
            await sut.service.lock()
            await dataModel.purgeVaultContents()
            #expect(try await sut.service.unlock(password: "real") == .unlocked)
            await dataModel.reloadData()

            #expect(deleted == (phrase == "gone"))
            #expect(try sut.inMemoryFileSystem().setAsideNames().isEmpty == deleted)
            shown[phrase] = await [opened, VaultSetAsideTests.shown(by: dataModel)]
        }

        let expected = VaultSetAsideTests.Shown(
            unreadable: VaultUnreadableRecords(items: 1, tags: 0),
            allowsChanges: false,
            refusesChanges: true,
        )
        #expect(shown["gone"] == [expected, expected])
        #expect(shown["nothing"] == [expected, expected])
    }

    /// Opening the same damaged vault again keeps one copy. Once it's saved, the vault opens in full, the copy stays,
    /// and the vault still says it opened without a record, so nothing in it changes until that's allowed (E11).
    @Test
    func unlock_damagedVaultAgainAndAfterSaving_keepsOneCopy() async throws {
        let sut = try makeSUT(vaults: [.init(
            password: "real",
            slot: realSlot,
            items: [],
            payload: UndecodablePayload.oneItemMissingAField.make(),
        )])
        #expect(try await sut.service.unlock(password: "real") == .unlocked)
        await sut.service.lock()
        #expect(try await sut.service.unlock(password: "real") == .unlocked)
        try await sut.session.insert(item: uniqueVaultItem().makeWritable())
        await sut.service.lock()

        #expect(try await sut.service.unlock(password: "real") == .unlocked)

        #expect(await sut.session.unreadableRecords == VaultUnreadableRecords(items: 1, tags: 0))
        #expect(try await sut.session.retrieve(query: .init()).items.count == 2)
        #expect(try sut.inMemoryFileSystem().setAsideNames().count == 1)
    }

    /// If the file can't be set aside, as on a full disk, the vault doesn't open, so nothing can save over what it
    /// couldn't read (E9).
    @Test
    func unlock_damagedVaultThatCantBeSetAside_throwsAndOpensNothing() async throws {
        let base = InMemorySlotFileSystem()
        let fileSystem = FaultInjectingSlotFileSystem(wrapping: base)
        let sut = try makeSUT(
            vaults: [.init(
                password: "real",
                slot: realSlot,
                items: [],
                payload: UndecodablePayload.oneItemMissingAField.make(),
            )],
            fileSystem: fileSystem,
        )
        let before = try base.contents(of: sut.file.url)
        fileSystem.inject(.diskFull(fromStep: 1))

        await #expect(throws: VaultUnlockError.vaultCouldntBeSetAside) {
            try await sut.service.unlock(password: "real")
        }

        #expect(await sut.session.isLocked)
        #expect(try base.contents(of: sut.file.url) == before)
        #expect(base.setAsideNames().isEmpty)
    }

    /// While the device is locked, the file, which has complete protection, can't be read: nothing is counted or
    /// derived, and once the device is unlocked the password opens the vault (K1).
    @Test
    func unlock_fileUnreadableWhileTheDeviceIsLocked_throwsWithoutCountingThenOpensOnceItsUnlocked() async throws {
        let fileSystem = InMemorySlotFileSystem()
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])],
            fileSystem: fileSystem,
        )
        fileSystem.isDeviceLocked = true

        await #expect(throws: CocoaError(.fileReadNoPermission)) {
            try await sut.service.unlock(password: "real")
        }
        #expect(!sut.log.value.contains("count the attempt"))

        fileSystem.isDeviceLocked = false
        #expect(try await sut.service.unlock(password: "real") == .unlocked)
    }
}

// MARK: - Helpers

extension VaultUnlockServiceTests {
    /// The length of a file with the smallest slots, as `makeSUT` makes.
    static let fileLength = VaultSlotFile.Header.length + VaultSlotFile.slotCount * VaultSlotFile.minimumSlotSize

    /// Damage to the file, and what reading it throws.
    struct DamageCase: Sendable, CustomTestStringConvertible {
        var damage: FileDamage?
        var region: SlotFileRegion?
        var error: VaultSlotFileError

        init(_ damage: FileDamage, throws error: VaultSlotFileError) {
            self.damage = damage
            self.error = error
        }

        init(region: SlotFileRegion, throws error: VaultSlotFileError) {
            self.region = region
            self.error = error
        }

        var testDescription: String {
            region.map { "\($0.testDescription) flipped" } ?? damage?.testDescription ?? "none"
        }
    }

    /// Payloads that open but don't decode.
    enum UndecodablePayload: CaseIterable, Sendable {
        case notJSON
        case empty
        case cutShort
        case withoutItems
        /// The vault's own metadata, with its killphrase keys and duress slots, doesn't decode.
        case vaultMetadataDamaged
        case oneItemMissingAField
        case oneTagMissingAField

        func make() throws -> VaultSlotPayload {
            let version = EncryptedVaultPayload.currentVersion
            let valid = try EncryptedVaultPayload.encode(EncryptedVaultStoreTests.state(
                items: [uniqueVaultItem(), uniqueVaultItem()],
                tags: [anyVaultItemTag()],
            )).data
            switch self {
            case .notJSON:
                return VaultSlotPayload(version: version, data: Data("not json".utf8))
            case .empty:
                return VaultSlotPayload(version: version, data: Data())
            case .cutShort:
                return VaultSlotPayload(version: version, data: valid.prefix(valid.count / 2))
            case .withoutItems:
                return try VaultSlotPayload(version: version, data: Self.editing(valid) { $0["items"] = nil })
            case .vaultMetadataDamaged:
                return try VaultSlotPayload(version: version, data: Self.editing(valid) { $0["vault"] = "damaged" })
            case .oneItemMissingAField:
                return try VaultSlotPayload(version: version, data: Self.editing(valid) { json in
                    var items = json["items"] as? [[String: Any]] ?? []
                    items[0]["createdDate"] = nil
                    json["items"] = items
                })
            case .oneTagMissingAField:
                return try VaultSlotPayload(version: version, data: Self.editing(valid) { json in
                    var tags = json["tags"] as? [[String: Any]] ?? []
                    tags[0]["title"] = nil
                    json["tags"] = tags
                })
            }
        }

        static func editing(_ data: Data, _ edit: (inout [String: Any]) -> Void) throws -> Data {
            var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            edit(&json)
            return try JSONSerialization.data(withJSONObject: json)
        }
    }
}

extension VaultUnlockServiceTests.SUT {
    /// Damages the file in place, and returns what it holds now.
    @discardableResult
    func damageFile(_ damage: VaultUnlockServiceTests.DamageCase) throws -> Data? {
        if let region = damage.region {
            return try damageFile(region: region)
        }
        return try damageFile(#require(damage.damage))
    }

    @discardableResult
    func damageFile(region: SlotFileRegion) throws -> Data? {
        let contents = try VaultSlotFile(bytes: #require(try fileSystem.contents(of: file.url)))
        return try damageFile(region.flipped(in: contents))
    }

    func inMemoryFileSystem() throws -> InMemorySlotFileSystem {
        try #require(fileSystem as? InMemorySlotFileSystem)
    }

    @discardableResult
    func damageFile(_ damage: FileDamage) throws -> Data? {
        let fileSystem = try #require(fileSystem as? InMemorySlotFileSystem)
        fileSystem.damage(file.url, damage)
        return try fileSystem.contents(of: file.url)
    }
}
