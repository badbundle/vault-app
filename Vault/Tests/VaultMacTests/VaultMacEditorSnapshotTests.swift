import AppKit
import AuthenticationServices
import SwiftUI
import TestHelpers
import Testing
import VaultCore
import VaultSettings
@testable import VaultFeed
@testable import VaultMac

@MainActor
struct VaultMacEditorSnapshotTests {
    @Test(arguments: MacAppearance.allCases)
    func newCode(appearance: MacAppearance) throws {
        let view = try sheet(.newCode)

        assertSnapshot(
            of: view,
            as: .macWindow(width: 520, height: 620, appearance: appearance.name),
            named: appearance.rawValue,
        )
    }

    /// Filled in from a site's setup link, for the user to check and save (G119).
    @Test
    func newCodeFromLink() throws {
        let view = try sheet(.newCodeFromLink(OTPAuthCode(
            type: .totp(period: 30),
            data: .init(
                secret: .base32EncodedString("JBSWY3DPEHPK3PXP"),
                accountName: "ada@example.com",
                issuer: "Example",
            ),
        )))

        assertSnapshot(of: view, as: .macWindow(width: 520, height: 620))
    }

    @Test
    func newNote() throws {
        let view = try sheet(.newNote)

        assertSnapshot(of: view, as: .macWindow(width: 560, height: 680))
    }

    /// Each word is typed into a secure field, so none shows as it's typed.
    @Test
    func newRecoveryPhrase() throws {
        let view = try sheet(.newRecoveryPhrase)

        assertSnapshot(of: view, as: .macWindow(width: 560, height: 720))
    }

    /// The key is typed into a field that can't copy it, and checked as it's typed (G105).
    @Test
    func newPrivateKey() throws {
        let view = try sheet(.newPrivateKey)

        assertSnapshot(of: view, as: .macWindow(width: 560, height: 720))
    }

    /// An existing key stays masked until it's clicked, even in its editor.
    @Test
    func editPrivateKey() throws {
        let privateKey = PrivateKey(title: "Wallet", key: "KwdMAjGmerYanjeui5SHS7JkmpZvVipYvB2LJGU1ZxJwYvP98617")
        let key = DerivedEncryptionKey(key: .zero(), salt: Data(), keyDervier: .testing)
        let view = try sheet(.editPrivateKey(privateKey, MacTestItems.metadata(), key))

        assertSnapshot(of: view, as: .macWindow(width: 560, height: 720))
    }

    /// An existing item's editor can delete it, after asking (C6).
    @Test
    func editCode() throws {
        let item = MacTestItems.code(issuer: "Example", account: "ada@example.com")
        let code = try #require(item.item.otpCode)
        let view = try sheet(.editCode(code, item.metadata))

        assertSnapshot(of: view, as: .macWindow(width: 520, height: 620))
    }

    @Test
    func editNote() throws {
        let item = MacTestItems.note(title: "Wi-Fi", contents: "Wi-Fi\nThe router's password is under the stand.")
        let note = try #require(item.item.secureNote)
        let view = try sheet(.editNote(note, item.metadata, nil))

        assertSnapshot(of: view, as: .macWindow(width: 560, height: 680))
    }

    /// Its words are never shown while it's edited.
    @Test
    func editRecoveryPhrase() throws {
        let phrase = RecoveryPhrase(
            title: "Wallet",
            words: [
                "abandon",
                "ability",
                "able",
                "about",
                "above",
                "absent",
                "absorb",
                "abstract",
                "absurd",
                "abuse",
                "access",
                "accident",
            ],
            standard: .bip39,
            passphrase: "",
            contents: "",
        )
        let key = DerivedEncryptionKey(key: .zero(), salt: Data(), keyDervier: .testing)
        let view = try sheet(.editRecoveryPhrase(phrase, MacTestItems.metadata(), key))

        assertSnapshot(of: view, as: .macWindow(width: 560, height: 720))
    }

    /// One of an export's three images read, and what's left.
    @Test
    func googleAuthenticatorImport_readingImages() async throws {
        let viewModel = try googleAuthenticatorImport()
        // Part 1 of 3, with no accounts in it, then something else.
        await viewModel.read(qrCodes: ["otpauth-migration://offline?data=GAMoAQ", "https://example.com"])

        assertSnapshot(
            of: VaultMacGoogleAuthenticatorImportView(viewModel: viewModel, close: {}, didImport: {}),
            as: .macWindow(width: 480, height: 520),
        )
    }

    /// The accounts to choose from, and those Vault can't add.
    @Test(arguments: MacAppearance.allCases)
    func googleAuthenticatorImport_choosingCodes(appearance: MacAppearance) async throws {
        let viewModel = try googleAuthenticatorImport()
        let codes = [("GitHub", "ada@example.com"), ("", "grace@example.com")].map { issuer, accountName in
            OTPAuthCode(
                type: .totp(),
                data: .init(
                    secret: .init(data: Data(accountName.utf8), format: .base32),
                    accountName: accountName,
                    issuer: issuer,
                ),
            )
        }
        await viewModel.showReview(of: GoogleAuthenticatorExport(
            codes: codes,
            unsupportedAccounts: [.init(issuer: "Old Site", accountName: "ada", reason: .algorithm)],
        ))

        assertSnapshot(
            of: VaultMacGoogleAuthenticatorImportView(viewModel: viewModel, close: {}, didImport: {}),
            as: .macWindow(width: 480, height: 520, appearance: appearance.name),
            named: appearance.rawValue,
        )
    }

    /// Codes that another app sent: one to choose, one Vault can't add, and what was left out.
    @Test(arguments: MacAppearance.allCases)
    func credentialExchangeImport_choosingCodes(appearance: MacAppearance) async throws {
        let view = try await credentialExchangeImport {
            .testing(items: [
                .testing(title: "GitHub", credentials: [.testLogin(userName: "ada@example.com"), .testCode()]),
                .testing(title: "Old Site", credentials: [.testLogin(userName: "ada"), .testCode(digits: 0)]),
            ])
        }

        assertSnapshot(
            of: view,
            as: .macWindow(width: 480, height: 520, appearance: appearance.name),
            named: appearance.rawValue,
        )
    }

    @Test
    func credentialExchangeImport_nothingArrived() async throws {
        struct NothingForToken: Error {}
        let view = try await credentialExchangeImport { throw NothingForToken() }

        assertSnapshot(of: view, as: .macWindow(width: 480, height: 520))
    }

    private func credentialExchangeImport(
        data: @escaping @MainActor () throws -> ASExportedCredentialData,
    ) async throws -> some View {
        let (dataModel, _) = try MacTestVault.make()
        let viewModel = CredentialExchangeImportViewModel(
            token: UUID(),
            dataModel: dataModel,
            editor: VaultDataModelEditorAdapter(
                dataModel: dataModel,
                keyDeriverFactory: VaultKeyDeriverFactoryImpl(),
            ),
            defaults: NewItemDefaults(),
            importCredentials: { _ in try data() },
        )
        await viewModel.onAppear()
        return VaultMacCredentialExchangeImportView(viewModel: viewModel, close: {})
    }

    private func googleAuthenticatorImport() throws -> GoogleAuthenticatorImportViewModel {
        let (dataModel, _) = try MacTestVault.make()
        return GoogleAuthenticatorImportViewModel(
            dataModel: dataModel,
            editor: VaultDataModelEditorAdapter(
                dataModel: dataModel,
                keyDeriverFactory: VaultKeyDeriverFactoryImpl(),
            ),
            defaults: NewItemDefaults(),
        )
    }

    private func sheet(_ request: VaultMacEditorRequest) throws -> some View {
        let (dataModel, _) = try MacTestVault.make()
        return try VaultMacEditorSheet(
            request: request,
            dataModel: dataModel,
            keyDeriverFactory: VaultKeyDeriverFactoryImpl(),
            localSettings: LocalSettings(defaults: .nonPersistent()),
            close: {},
        )
    }
}
