import Foundation
import FoundationExtensions
import ImageTools
import PDFKit
import TestHelpers
import Testing
import VaultBackup
import VaultCore
import VaultKeygen
@testable import VaultFeed

@MainActor
struct SplitBackupCreateViewModelTests {
    private static let password = "correct horse battery"

    @Test
    func init_asksForNothingYet() {
        let store = BackupPasswordStoreMock()
        let sut = makeSUT(store: store)

        #expect(sut.permissionState == .undetermined)
        #expect(sut.state == .entering)
        #expect(sut.canMakeSheets == false)
        #expect(store.fetchPasswordCallCount == 0)
    }

    @Test
    func makeSheets_rightPassword_makesThreeSheetsAnyTwoOfWhichOpenABackup() async throws {
        let directory = try TemporaryTestDirectory()
        defer { directory.remove() }
        let sut = try makeSUT(store: storeWithPassword(), directory: directory.url)
        await sut.onAppear()
        sut.enteredPassword = Self.password
        sut.note = "  In the safe.\n"

        await sut.makeSheets()

        let sheets = try #require(sut.sheets)
        #expect(sheets.sheets.map(\.id) == [1, 2, 3])
        #expect(sut.enteredPassword == "")
        #expect(sut.note == "")
        let codes = try (1 ... 3).map { try qrCode(in: sheets.makePDF(sheetID: $0)) }
        for (first, second) in [(0, 1), (0, 2), (1, 2)] {
            let contents = try SplitBackup.contents(
                of: SplitBackupSheet(code: codes[first]),
                SplitBackupSheet(code: codes[second]),
            )
            #expect(contents == SplitBackupContents(password: Self.password, note: "In the safe."))
        }
    }

    /// Someone holding the unlocked device can pass Face ID, or know its passcode. That must never be enough to print
    /// the backup password, or they could open old backups and get back what a killphrase deleted (MANIFESTO C4, C6).
    @Test
    func makeSheets_authenticatedButWrongPassword_makesNothing() async throws {
        let sut = try makeSUT(store: storeWithPassword())
        await sut.onAppear()
        #expect(sut.permissionState == .allowed)

        #expect(sut.canMakeSheets == false, "Authenticating isn't enough")
        await sut.makeSheets()
        #expect(sut.state == .entering)

        for (index, wrong) in ["correct horse", "Correct horse battery", " "].enumerated() {
            sut.enteredPassword = wrong
            await sut.makeSheets()

            #expect(sut.state == .entering)
            #expect(sut.sheets == nil)
            #expect(sut.error?.userTitle == "That isn't your backup password")
            #expect(sut.failedAttemptCount == index + 1)
        }
    }

    @Test
    func makeSheets_notAuthenticated_makesNothing() async throws {
        let store = try storeWithPassword()
        let sut = makeSUT(store: store, authentication: .init(policy: .alwaysDeny))
        await sut.onAppear()
        #expect(sut.permissionState == .denied)
        sut.enteredPassword = Self.password

        #expect(sut.canMakeSheets == false)
        await sut.makeSheets()

        #expect(sut.state == .entering)
        #expect(store.fetchPasswordCallCount == 0)
    }

    /// A key that was carried on from v1 is still made from the same password.
    @Test
    func makeSheets_keyCarriedOnFromV1_takesTheSamePassword() async throws {
        let first = try VaultKeyDeriver.Backup.Fast.v1.createEncryptionKey(password: Self.password)
        let store = BackupPasswordStoreMock()
        let upgraded = try VaultKeyDeriver.Backup.Fast.v1ThenV2.continueDerivation(from: first)
        store.fetchPasswordHandler = { upgraded }
        let sut = makeSUT(store: store, factory: VaultKeyDeriverFactoryImpl())
        await sut.onAppear()

        sut.enteredPassword = "not it at all"
        await sut.makeSheets()
        #expect(sut.sheets == nil)

        sut.enteredPassword = Self.password
        await sut.makeSheets()
        #expect(sut.sheets != nil)
    }

    @Test
    func makeSheets_noBackupPassword_saysSo() async {
        let sut = makeSUT(store: BackupPasswordStoreMock())
        await sut.onAppear()
        sut.enteredPassword = Self.password

        await sut.makeSheets()

        #expect(sut.error?.userTitle == "No backup password is set")
        #expect(sut.state == .entering)
    }

    @Test
    func makeSheets_keyCantBeRead_saysSo() async {
        let store = BackupPasswordStoreMock()
        store.fetchPasswordHandler = { throw TestError() }
        let sut = makeSUT(store: store)
        await sut.onAppear()
        sut.enteredPassword = Self.password

        await sut.makeSheets()

        #expect(sut.error?.userTitle == "Can't check your backup password")
        #expect(sut.state == .entering)
    }

    /// The page can close while the key is being derived, which can't be stopped.
    @Test
    func makeSheets_cancelled_makesNothing() async throws {
        let sut = try makeSUT(store: storeWithPassword())
        await sut.onAppear()
        sut.enteredPassword = Self.password

        let task = Task { await sut.makeSheets() }
        task.cancel()
        await task.value

        #expect(sut.sheets == nil)
        #expect(sut.state == .entering)
        #expect(sut.error == nil)
    }

    @Test(arguments: [
        (String(repeating: "n", count: 300), nil),
        (String(repeating: "n", count: 301), "Use 300 characters or fewer."),
        // Three bytes each, which is more than there's room for.
        (String(repeating: "あ", count: 170), "There isn't room for this note. Make it shorter."),
    ])
    func note_tooLong_cantBeUsed(note: String, problem: String?) async throws {
        let sut = try makeSUT(store: storeWithPassword())
        await sut.onAppear()
        sut.enteredPassword = Self.password
        sut.note = note

        #expect(sut.noteProblem == problem)
        #expect(sut.passwordProblem == nil)
        #expect(sut.canMakeSheets == (problem == nil))
    }

    /// There's no limit on a password's length, but a sheet has only so much room. The note isn't blamed for it.
    @Test(arguments: [(508, true), (509, false)])
    func password_longerThanASheetHasRoomFor_cantBeUsed(length: Int, fits: Bool) async throws {
        let sut = try makeSUT(store: storeWithPassword())
        await sut.onAppear()
        sut.enteredPassword = String(repeating: "p", count: length)

        #expect((sut.passwordProblem == nil) == fits)
        #expect(sut.noteProblem == nil)
        #expect(sut.canMakeSheets == fits)
    }

    @Test
    func didDisappear_forgetsEverything() async throws {
        let sut = try makeSUT(store: storeWithPassword())
        await sut.onAppear()
        sut.enteredPassword = Self.password
        await sut.makeSheets()
        sut.enteredPassword = "typed again"
        sut.note = "a note"

        sut.didDisappear()

        #expect(sut.sheets == nil)
        #expect(sut.enteredPassword == "")
        #expect(sut.note == "")
        #expect(sut.permissionState == .undetermined)
    }

    // MARK: - The sheets

    /// Never a file with two of them, as it would open a backup by itself.
    @Test
    func share_writesOneSheetAndDeletesItAfterwards() async throws {
        let directory = try TemporaryTestDirectory()
        defer { directory.remove() }
        let sut = try makeSUT(store: storeWithPassword(), directory: directory.url)
        await sut.onAppear()
        sut.enteredPassword = Self.password
        await sut.makeSheets()
        let sheets = try #require(sut.sheets)
        #expect(try directory.contents() == [])

        sheets.share(sheetID: 2)
        sheets.share(sheetID: 3)

        let shared = try #require(sheets.fileBeingShared)
        #expect(shared.sheetID == 2)
        #expect(shared.url.lastPathComponent == "split-backup-\(sheets.setCode)-sheet-2.pdf")
        #expect(PDFDocument(url: shared.url)?.pageCount == 1)
        #expect(try directory.contents().count == 1)

        sheets.shareSheetFinished(completed: false)
        #expect(sheets.savedCount == 0)
        #expect(try directory.contents() == [])

        for id in 1 ... 3 {
            #expect(sheets.areAllSaved == false)
            sheets.share(sheetID: id)
            sheets.shareSheetFinished(completed: true)
        }
        #expect(sheets.areAllSaved)
        #expect(try directory.contents() == [])
    }

    @Test
    func temporaryFiles_deleteAll_deletesOnlySheets() throws {
        let directory = try TemporaryTestDirectory()
        defer { directory.remove() }
        for name in ["split-backup-ABC-DEF-sheet-1.pdf", "split-backup-notes.txt", "vault-export-1.pdf"] {
            try Data().write(to: directory.url.appending(path: name))
        }

        SplitBackupTemporaryFiles(fileManager: .default, directory: directory.url).deleteAll()

        #expect(try directory.contents().sorted() == ["split-backup-notes.txt", "vault-export-1.pdf"])
    }

    // MARK: - Helpers

    private func storeWithPassword() throws -> BackupPasswordStoreMock {
        let key = try VaultKeyDeriver.testing.createEncryptionKey(password: Self.password)
        let store = BackupPasswordStoreMock()
        store.fetchPasswordHandler = { key }
        return store
    }

    private func makeSUT(
        store: BackupPasswordStoreMock,
        authentication: DeviceAuthenticationService = .init(policy: .alwaysAllow),
        factory: any VaultKeyDeriverFactory = VaultKeyDeriverFactoryTesting(),
        directory: URL = .temporaryDirectory,
    ) -> SplitBackupCreateViewModel {
        SplitBackupCreateViewModel(
            dataModel: anyVaultDataModel(backupPasswordStore: store),
            authenticationService: authentication,
            keyDeriverFactory: factory,
            clock: EpochClockMock(currentTime: 100),
            paperSize: .a4,
            files: SplitBackupTemporaryFiles(fileManager: .default, directory: directory),
            derivations: BackupKeyDerivations(),
        )
    }

    /// The code printed on the sheet, read back off its page.
    private func qrCode(in pdf: PDFDocument) throws -> String {
        let codes = try Set(QRCodeReader.codes(in: #require(pdf.dataRepresentation())))
        #expect(codes.count == 1)
        return try #require(codes.first)
    }
}

extension SplitBackupCreateViewModel {
    fileprivate var sheets: SplitBackupSheetsViewModel? {
        if case let .made(sheets) = state {
            sheets
        } else {
            nil
        }
    }
}
