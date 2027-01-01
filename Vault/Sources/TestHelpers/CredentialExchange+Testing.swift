import AuthenticationServices
import Foundation

// What another app sends through the system, for tests. The system's own types, as an app gets them.

extension ASExportedCredentialData {
    /// Everything in one account, as Apple's Passwords app sends it.
    public static func testing(items: [ASImportableItem]) -> Self {
        testing(accounts: [items])
    }

    public static func testing(accounts: [[ASImportableItem]]) -> Self {
        ASExportedCredentialData(
            accounts: accounts.map { items in
                ASImportableAccount(
                    id: Data(UUID().uuidString.utf8),
                    userName: "",
                    email: "",
                    collections: [],
                    items: items,
                )
            },
            formatVersion: .v1,
            exporterRelyingPartyIdentifier: "example.com",
            exporterDisplayName: "Another App",
            timestamp: Date(timeIntervalSince1970: 0),
        )
    }
}

extension ASImportableItem {
    public static func testing(title: String = "", credentials: [ASImportableCredential]) -> Self {
        ASImportableItem(
            id: Data(UUID().uuidString.utf8),
            created: Date(timeIntervalSince1970: 0),
            lastModified: Date(timeIntervalSince1970: 0),
            title: title,
            credentials: credentials,
        )
    }
}

extension ASImportableCredential {
    public static func testCode(
        secret: Data = Data("12345678901234567890".utf8),
        period: UInt16 = 30,
        digits: UInt16 = 6,
        userName: String? = nil,
        algorithm: TOTP.Algorithm = .sha1,
        issuer: String? = nil,
    ) -> Self {
        .totp(TOTP(
            secret: secret,
            period: period,
            digits: digits,
            userName: userName,
            algorithm: algorithm,
            issuer: issuer,
        ))
    }

    /// A user name and password.
    public static func testLogin(userName: String?) -> Self {
        .basicAuthentication(BasicAuthentication(
            userName: userName.map { ASImportableEditableField(id: nil, fieldType: .string, value: $0) },
            password: ASImportableEditableField(id: nil, fieldType: .concealedString, value: "not a real password"),
        ))
    }

    public static func testNote() -> Self {
        .note(Note(content: ASImportableEditableField(id: nil, fieldType: .string, value: "A note")))
    }

    public static func testPasskey() -> Self {
        .passkey(Passkey(
            credentialID: Data("id".utf8),
            relyingPartyIdentifier: "example.com",
            userName: "ada",
            userDisplayName: "Ada",
            userHandle: Data("ada".utf8),
            key: Data("not a real key".utf8),
        ))
    }
}
