import AuthenticationServices
import Foundation
import TestHelpers
import Testing
import VaultCore
@testable import VaultFeed

@MainActor
struct CredentialExchangeImportViewModelTests {
    @Test
    func onAppear_showsTheCodesThatWereSent() async throws {
        let token = UUID()
        var askedFor = [UUID]()
        let sut = makeSUT(token: token) { token in
            askedFor.append(token)
            return .testing(items: [
                .testing(title: "Example", credentials: [.testLogin(userName: "ada"), .testCode()]),
                .testing(title: "Other", credentials: [.testCode(digits: 0)]),
            ])
        }
        #expect(sut.review == nil)

        await sut.onAppear()

        #expect(askedFor == [token])
        #expect(sut.didFail == false)
        let review = try #require(sut.review)
        #expect(review.source == .anotherApp)
        #expect(review.accounts.map(\.title) == ["Example"])
        #expect(review.accounts.map(\.isSelected) == [true])
        #expect(review.unsupportedAccounts.map(\.title) == ["Other"])
        #expect(review.leftOutCount == 1)
    }

    /// The system gives what was sent once, and a sheet can appear again.
    @Test
    func onAppear_again_doesntAskTwice() async {
        var askedCount = 0
        let sut = makeSUT { _ in
            askedCount += 1
            return .testing(items: [.testing(credentials: [.testCode()])])
        }

        await sut.onAppear()
        sut.review?.accounts[0].isSelected = false
        await sut.onAppear()

        #expect(askedCount == 1)
        #expect(sut.review?.accounts.map(\.isSelected) == [false])
    }

    @Test
    func onAppear_nothingForTheToken_saysSo() async {
        var askedCount = 0
        let sut = makeSUT { _ in
            askedCount += 1
            throw TestError()
        }

        await sut.onAppear()
        await sut.onAppear()

        #expect(askedCount == 1)
        #expect(sut.didFail)
        #expect(sut.review == nil)
    }

    @Test
    func onAppear_onlyPasswords_hasNothingToAdd() async throws {
        let sut = makeSUT { _ in
            .testing(items: [.testing(credentials: [.testLogin(userName: "ada")])])
        }

        await sut.onAppear()

        let review = try #require(sut.review)
        #expect(review.accounts == [])
        #expect(review.canAdd == false)
        #expect(review.leftOutCount == 1)
    }

    /// The code goes in with nothing of the login beside it but its user name.
    @Test
    func addSelectedAccounts_savesTheCodeAndNoPassword() async throws {
        let store = try await VaultStoreEngine.records.makeStore()
        let dataModel = anyVaultDataModel(vaultStore: store)
        let sut = makeSUT(
            dataModel: dataModel,
            editor: VaultDataModelEditorAdapter(
                dataModel: dataModel,
                keyDeriverFactory: VaultKeyDeriverFactoryImpl(),
            ),
        ) { _ in
            .testing(items: [.testing(title: "Example", credentials: [.testLogin(userName: "ada"), .testCode()])])
        }
        await sut.onAppear()

        await sut.review?.addSelectedAccounts()

        #expect(sut.review?.state == .done)
        let items = try await store.retrieve(query: VaultStoreQuery()).items
        #expect(items.map(\.item.otpCode) == [OTPAuthCode(
            type: .totp(),
            data: .init(
                secret: .init(data: Data("12345678901234567890".utf8), format: .base32),
                accountName: "ada",
                issuer: "Example",
            ),
        )])
        #expect(items.map(\.metadata.userDescription) == [""])
    }

    // MARK: - Helpers

    private func makeSUT(
        token: UUID = UUID(),
        dataModel: VaultDataModel? = nil,
        editor: any OTPCodeDetailEditor = OTPCodeDetailEditorMock(),
        importCredentials: @escaping @MainActor (UUID) async throws -> ASExportedCredentialData,
    ) -> CredentialExchangeImportViewModel {
        CredentialExchangeImportViewModel(
            token: token,
            dataModel: dataModel ?? anyVaultDataModel(),
            editor: editor,
            defaults: NewItemDefaults(),
            importCredentials: importCredentials,
        )
    }
}
