import Foundation
import FoundationExtensions
import TestHelpers
import Testing
import VaultCore
@testable import VaultFeed

@MainActor
struct CodeImportReviewViewModelTests {
    @Test
    func init_choosesEveryCode() async {
        let sut = await makeSUT()

        #expect(sut.state == .reviewing)
        #expect(sut.accounts.map(\.code) == Self.codes)
        #expect(sut.accounts.map(\.isSelected) == [true, true, true])
        #expect(sut.selectedCount == 3)
        #expect(sut.canAdd)
    }

    /// Whatever it's called in Vault now.
    @Test
    func init_codeAlreadyInTheFeed_isntChosen() async throws {
        let store = try await VaultStoreEngine.records.makeStore()
        try await store.insert(item: VaultItem(
            metadata: anyVaultItemMetadata(),
            item: .otpCode(Self.code(issuer: "Renamed", accountName: "ada", key: "1")),
        ).makeWritable())
        let sut = await makeSUT(dataModel: anyVaultDataModel(vaultStore: store))

        #expect(sut.accounts.map(\.isInFeed) == [true, false, false])
        #expect(sut.accounts.map(\.isSelected) == [false, true, true])
        #expect(sut.accounts.first?.subtitle == "ada@example.com · Already in Vault")
        #expect(sut.selectedCount == 2)
    }

    /// To say that a hidden code is in Vault would say there's a hidden code (MANIFESTO C5).
    @Test
    func init_codeThatOnlyASearchShows_isNeverPointedOut() async throws {
        let store = try await VaultStoreEngine.records.makeStore()
        try await store.insert(item: Self.codes[0]
            .wrapInAnyVaultItem(visibility: .onlySearch, searchableLevel: .onlyPassphrase).makeWritable())
        let sut = await makeSUT(dataModel: anyVaultDataModel(vaultStore: store))

        #expect(sut.accounts.map(\.isInFeed) == [false, false, false])
        #expect(sut.accounts.map(\.isSelected) == [true, true, true])
    }

    @Test
    func init_vaultCantBeRead_pointsNothingOut() async {
        let store = VaultStoreStub()
        store.retrieveHandler = { _ in throw TestError() }
        let sut = await makeSUT(dataModel: anyVaultDataModel(vaultStore: store))

        #expect(sut.state == .reviewing)
        #expect(sut.accounts.map(\.isInFeed) == [false, false, false])
        #expect(sut.accounts.map(\.isSelected) == [true, true, true])
    }

    @Test
    func addSelectedAccounts_addsOnlyThoseInOneSaveWithTheNewItemDefaults() async throws {
        let editor = OTPCodeDetailEditorMock()
        let defaults = NewItemDefaults(lockNewItems: true, showNewCodesInQuickType: true)
        let sut = await makeSUT(editor: editor, defaults: defaults)
        sut.accounts[1].isSelected = false

        await sut.addSelectedAccounts()

        #expect(sut.state == .done)
        #expect(editor.createCodesCallCount == 1)
        #expect(editor.createCodeCallCount == 0)
        let edits = try #require(editor.createCodesArgValues.first)
        #expect(edits.map(\.accountNameTitle) == ["ada@example.com", ""])
        #expect(edits.map(\.issuerTitle) == ["Example", "Nameless Account"])
        #expect(edits.map(\.lockState.isLocked) == [true, true])
        #expect(edits.map(\.showInQuickType) == [true, true])
    }

    @Test
    func addSelectedAccounts_failedSave_canBeTriedAgain() async {
        let editor = OTPCodeDetailEditorMock()
        editor.createCodesHandler = { _ in throw TestError() }
        let sut = await makeSUT(editor: editor)
        sut.accounts[0].isSelected = false

        await sut.addSelectedAccounts()

        #expect(sut.state == .reviewing)
        #expect(sut.didFailToSave)
        #expect(sut.accounts.map(\.isSelected) == [false, true, true])

        editor.createCodesHandler = { _ in }
        await sut.addSelectedAccounts()

        #expect(sut.state == .done)
        #expect(sut.didFailToSave == false)
    }

    @Test
    func addSelectedAccounts_noneChosen_doesNothing() async {
        let editor = OTPCodeDetailEditorMock()
        let sut = await makeSUT(editor: editor)
        for index in sut.accounts.indices {
            sut.accounts[index].isSelected = false
        }

        #expect(sut.canAdd == false)
        await sut.addSelectedAccounts()

        #expect(sut.state == .reviewing)
        #expect(editor.createCodesCallCount == 0)
    }

    // MARK: - Wording

    @Test
    func titles_areTheSiteThenTheAccount() async {
        let sut = await makeSUT()

        #expect(sut.accounts.map(\.title) == ["Example", "grace", "Nameless Account"])
        #expect(sut.accounts.map(\.subtitle) == ["ada@example.com", nil, nil])
    }

    /// It's only ever said to have come from Google Authenticator if it did.
    @Test
    func messages_nameTheAppOnlyIfItsKnown() async {
        let known = await makeSUT(source: .googleAuthenticator)
        let unknown = await makeSUT(source: .anotherApp)

        for message in [known.checkFirstMessage, known.keepUsingMessage] {
            #expect(message.contains("Google Authenticator"))
        }
        for message in [unknown.checkFirstMessage, unknown.keepUsingMessage, unknown.emptyMessage] {
            #expect(message.contains("other app"))
            #expect(!message.contains("Google"))
        }
    }

    @Test
    func leftOutMessage_saysHowManyIfAnyWere() async throws {
        #expect(await makeSUT(leftOutCount: 0).leftOutMessage == nil)
        let one = try #require(await makeSUT(leftOutCount: 1).leftOutMessage)
        #expect(one.hasPrefix("1 other thing was left out."))
        let several = try #require(await makeSUT(leftOutCount: 12).leftOutMessage)
        #expect(several.hasPrefix("12 other things were left out."))
    }

    // MARK: - Helpers

    private static let codes = [
        code(issuer: "Example", accountName: "ada@example.com", key: "1"),
        code(issuer: "", accountName: "grace", key: "2"),
        code(issuer: "Nameless Account", accountName: "", key: "3"),
    ]

    private func makeSUT(
        source: CodeImportReviewViewModel.Source = .anotherApp,
        leftOutCount: Int = 0,
        dataModel: VaultDataModel? = nil,
        editor: any OTPCodeDetailEditor = OTPCodeDetailEditorMock(),
        defaults: NewItemDefaults = NewItemDefaults(),
    ) async -> CodeImportReviewViewModel {
        await CodeImportReviewViewModel(
            source: source,
            codes: Self.codes,
            leftOutCount: leftOutCount,
            dataModel: dataModel ?? anyVaultDataModel(),
            editor: editor,
            defaults: defaults,
        )
    }

    private static func code(issuer: String, accountName: String, key: String) -> OTPAuthCode {
        OTPAuthCode(
            type: .totp(),
            data: .init(secret: .init(data: Data(key.utf8), format: .base32), accountName: accountName, issuer: issuer),
        )
    }
}
