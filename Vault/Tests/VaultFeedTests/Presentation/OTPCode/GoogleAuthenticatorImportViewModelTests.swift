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
        #expect(sut.review == nil)

        await sut.read(qrCodes: [GoogleAuthenticatorLinks.part3, GoogleAuthenticatorLinks.part1])
        #expect(sut.review?.source == .googleAuthenticator)
        #expect(sut.review?.accounts.map(\.code.data.accountName) == ["one", "two", "three", "four"])
        #expect(sut.review?.accounts.map(\.isSelected) == [true, true, true, true])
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

        #expect(sut.review?.accounts.count == 4)
    }

    @Test
    func onAppear_moreToScan_keepsScanning() async throws {
        let sut = try makeSUT(firstPart: GoogleAuthenticatorExportDecoder().decode(GoogleAuthenticatorLinks.part1))

        await sut.onAppear()

        #expect(sut.review == nil)
    }

    @Test
    func review_accountsVaultCantAdd_areListedApart() async {
        let sut = makeSUT()

        await sut.read(qrCodes: [GoogleAuthenticatorLinks.unsupported])

        #expect(sut.review?.accounts.map(\.code.data.accountName) == ["fine"])
        #expect(sut.review?.unsupportedAccounts.count == 7)
        #expect(sut.review?.unsupportedAccounts.first?.title == "A")
        #expect(sut.review?.unsupportedAccounts.first?
            .subtitle == "md5 · It uses a kind of code Vault doesn't support.")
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
        let review = try #require(sut.review)
        let scanned = review.accounts.map(\.code)

        await review.addSelectedAccounts()

        let saved = try await store.retrieve(query: VaultStoreQuery()).items.map(\.item.otpCode)
        #expect(saved == scanned)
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
}
