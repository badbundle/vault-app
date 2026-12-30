import Combine
import Foundation
import FoundationExtensions
import TestHelpers
import Testing
import VaultCore
@testable import VaultFeed

@MainActor
struct GoogleAuthenticatorImportViewModelTests {
    @Test
    func read_partsFromSeveralImages_goesOnToTheAccounts() async {
        let sut = makeSUT()

        await sut.read(qrCodes: [GoogleAuthenticatorLinks.part2])
        #expect(sut.state == .scanning)
        #expect(sut.accounts.isEmpty)

        await sut.read(qrCodes: [GoogleAuthenticatorLinks.part3, GoogleAuthenticatorLinks.part1])
        #expect(sut.state == .reviewing)
        #expect(sut.accounts.map(\.code.data.accountName) == ["one", "two", "three", "four"])
        #expect(sut.accounts.map(\.isSelected) == [true, true, true, true])
        #expect(sut.readProblem == nil)
    }

    @Test
    func read_imageThatCantBeUsed_saysWhyAndKeepsTheRest() async {
        let sut = makeSUT()
        await sut.read(qrCodes: [GoogleAuthenticatorLinks.part1])

        await sut.read(qrCodes: [])
        #expect(sut.readProblem == .noQRCode)
        await sut.read(qrCodes: ["https://example.com"])
        #expect(sut.readProblem == .notAnExport)
        await sut.read(qrCodes: [GoogleAuthenticatorLinks.anotherExport])
        #expect(sut.readProblem == .anotherExport)
        #expect(sut.scanningHandler.progress == .init(total: 3, scannedIndexes: [0]))

        await sut.read(qrCodes: [GoogleAuthenticatorLinks.part2])
        #expect(sut.readProblem == nil)
        #expect(sut.scanningHandler.progress == .init(total: 3, scannedIndexes: [0, 1]))
    }

    @Test
    func onAppear_firstPartIsTheWholeExport_goesStraightToTheAccounts() async throws {
        let sut = try makeSUT(firstPart: GoogleAuthenticatorExportDecoder().decode(GoogleAuthenticatorLinks.onlyPart))

        await sut.onAppear()

        #expect(sut.state == .reviewing)
        #expect(sut.accounts.count == 4)
    }

    @Test
    func onAppear_moreToScan_keepsScanning() async throws {
        let sut = try makeSUT(firstPart: GoogleAuthenticatorExportDecoder().decode(GoogleAuthenticatorLinks.part1))

        await sut.onAppear()

        #expect(sut.state == .scanning)
    }

    @Test
    func review_accountsVaultCantAdd_areListedApart() async {
        let sut = makeSUT()

        await sut.read(qrCodes: [GoogleAuthenticatorLinks.unsupported])

        #expect(sut.accounts.map(\.code.data.accountName) == ["fine"])
        #expect(sut.unsupportedAccounts.count == 7)
        #expect(sut.unsupportedAccounts.first?.title == "A")
        #expect(sut.unsupportedAccounts.first?.subtitle == "md5 · It uses a kind of code Vault doesn't support.")
    }

    /// Whatever it's called in Vault now.
    @Test
    func review_codeAlreadyInTheFeed_isntChosen() async throws {
        let store = try await VaultStoreEngine.records.makeStore()
        try await store.insert(item: VaultItem(
            metadata: anyVaultItemMetadata(),
            item: .otpCode(code(issuer: "Renamed", accountName: "ada")),
        ).makeWritable())
        let sut = makeSUT(dataModel: anyVaultDataModel(vaultStore: store))

        await sut.read(qrCodes: [GoogleAuthenticatorLinks.onlyPart])

        #expect(sut.accounts.map(\.isInFeed) == [true, false, false, false])
        #expect(sut.accounts.map(\.isSelected) == [false, true, true, true])
        #expect(sut.accounts.first?.subtitle == "ada@example.com · Already in Vault")
        #expect(sut.selectedCount == 3)
    }

    /// To say that a hidden code is in Vault would say there's a hidden code (MANIFESTO C5).
    @Test
    func review_codeThatOnlyASearchShows_isNeverPointedOut() async throws {
        let store = try await VaultStoreEngine.records.makeStore()
        try await store.insert(item: code(issuer: "Example", accountName: "ada@example.com")
            .wrapInAnyVaultItem(visibility: .onlySearch, searchableLevel: .onlyPassphrase).makeWritable())
        let sut = makeSUT(dataModel: anyVaultDataModel(vaultStore: store))

        await sut.read(qrCodes: [GoogleAuthenticatorLinks.onlyPart])

        #expect(sut.accounts.map(\.isInFeed) == [false, false, false, false])
        #expect(sut.accounts.map(\.isSelected) == [true, true, true, true])
    }

    @Test
    func review_vaultCantBeRead_pointsNothingOut() async {
        let store = VaultStoreStub()
        store.retrieveHandler = { _ in throw TestError() }
        let sut = makeSUT(dataModel: anyVaultDataModel(vaultStore: store))

        await sut.read(qrCodes: [GoogleAuthenticatorLinks.onlyPart])

        #expect(sut.state == .reviewing)
        #expect(sut.accounts.allSatisfy { $0.isSelected && !$0.isInFeed })
    }

    @Test
    func addSelectedAccounts_addsOnlyThoseInOneSaveWithTheNewItemDefaults() async throws {
        let editor = OTPCodeDetailEditorMock()
        let defaults = NewItemDefaults(lockNewItems: true, showNewCodesInQuickType: true)
        let sut = makeSUT(editor: editor, defaults: defaults)
        await sut.read(qrCodes: [GoogleAuthenticatorLinks.onlyPart])
        sut.accounts[1].isSelected = false

        await sut.addSelectedAccounts()

        #expect(sut.state == .done)
        #expect(editor.createCodesCallCount == 1)
        #expect(editor.createCodeCallCount == 0)
        let edits = try #require(editor.createCodesArgValues.first)
        #expect(edits.map(\.accountNameTitle) == ["ada@example.com", "alan", "counter"])
        #expect(edits.map(\.issuerTitle) == ["Example", "Sha512", "Counter"])
        #expect(edits.allSatisfy { $0.lockState.isLocked && $0.showInQuickType })
    }

    /// What's saved makes the same codes as what was scanned.
    @Test
    func addSelectedAccounts_savesEachCodeAsItWasScanned() async throws {
        let store = try await VaultStoreEngine.records.makeStore(sortOrder: .relativeOrder)
        let dataModel = anyVaultDataModel(vaultStore: store)
        let sut = makeSUT(
            dataModel: dataModel,
            editor: VaultDataModelEditorAdapter(
                dataModel: dataModel,
                keyDeriverFactory: VaultKeyDeriverFactoryImpl(),
            ),
        )
        await sut.read(qrCodes: [GoogleAuthenticatorLinks.onlyPart])
        let scanned = sut.accounts.map(\.code)

        await sut.addSelectedAccounts()

        let saved = try await store.retrieve(query: VaultStoreQuery()).items.map(\.item.otpCode)
        #expect(saved == scanned)
    }

    @Test
    func addSelectedAccounts_failedSave_canBeTriedAgain() async {
        let editor = OTPCodeDetailEditorMock()
        editor.createCodesHandler = { _ in throw TestError() }
        let sut = makeSUT(editor: editor)
        await sut.read(qrCodes: [GoogleAuthenticatorLinks.onlyPart])
        sut.accounts[0].isSelected = false

        await sut.addSelectedAccounts()

        #expect(sut.state == .reviewing)
        #expect(sut.didFailToSave)
        #expect(sut.accounts.map(\.isSelected) == [false, true, true, true])

        editor.createCodesHandler = { _ in }
        await sut.addSelectedAccounts()

        #expect(sut.state == .done)
        #expect(sut.didFailToSave == false)
    }

    @Test
    func addSelectedAccounts_noneChosen_doesNothing() async {
        let editor = OTPCodeDetailEditorMock()
        let sut = makeSUT(editor: editor)
        await sut.read(qrCodes: [GoogleAuthenticatorLinks.part1, GoogleAuthenticatorLinks.part2])
        await sut.addSelectedAccounts()
        await sut.read(qrCodes: [GoogleAuthenticatorLinks.part3])
        for index in sut.accounts.indices {
            sut.accounts[index].isSelected = false
        }

        #expect(sut.canAdd == false)
        await sut.addSelectedAccounts()

        #expect(sut.state == .reviewing)
        #expect(editor.createCodesCallCount == 0)
    }

    // MARK: - From a new code

    @Test
    func newCode_makesAnImport_andAnExistingOneDoesnt() {
        let dataModel = anyVaultDataModel()
        let newCode = OTPCodeDetailViewModel(
            mode: .creating(initialCode: nil, defaults: NewItemDefaults()),
            dataModel: dataModel,
            editor: OTPCodeDetailEditorMock(),
        )
        let existing = OTPCodeDetailViewModel(
            mode: .editing(code: uniqueCode(), metadata: anyVaultItemMetadata()),
            dataModel: dataModel,
            editor: OTPCodeDetailEditorMock(),
        )

        #expect(newCode.makeGoogleAuthenticatorImport() != nil)
        #expect(existing.makeGoogleAuthenticatorImport() == nil)
    }

    @Test
    func newCode_didImportCodes_finishesWithoutMakingOne() throws {
        let editor = OTPCodeDetailEditorMock()
        let newCode = OTPCodeDetailViewModel(
            mode: .creating(initialCode: nil, defaults: NewItemDefaults()),
            dataModel: anyVaultDataModel(),
            editor: editor,
        )
        var finishedCount = 0
        let subscription = newCode.isFinishedPublisher().sink { finishedCount += 1 }

        newCode.didImportCodes()

        withExtendedLifetime(subscription) {
            #expect(finishedCount == 1)
        }
        #expect(editor.createCodeCallCount == 0)
    }

    // MARK: - Helpers

    private func makeSUT(
        firstPart: GoogleAuthenticatorExportPart? = nil,
        dataModel: VaultDataModel? = nil,
        editor: any OTPCodeDetailEditor = OTPCodeDetailEditorMock(),
        defaults: NewItemDefaults = NewItemDefaults(),
    ) -> GoogleAuthenticatorImportViewModel {
        GoogleAuthenticatorImportViewModel(
            firstPart: firstPart,
            dataModel: dataModel ?? anyVaultDataModel(),
            editor: editor,
            defaults: defaults,
        )
    }

    private func code(issuer: String, accountName: String) -> OTPAuthCode {
        OTPAuthCode(
            type: .totp(),
            data: .init(
                secret: .init(data: Data("12345678901234567890".utf8), format: .base32),
                accountName: accountName,
                issuer: issuer,
            ),
        )
    }
}
