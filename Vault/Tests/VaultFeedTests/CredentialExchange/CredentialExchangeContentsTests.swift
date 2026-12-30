import AuthenticationServices
import Foundation
import TestHelpers
import Testing
import VaultCore
@testable import VaultFeed

struct CredentialExchangeContentsTests {
    @Test(arguments: [
        (ASImportableCredential.TOTP.Algorithm.sha1, OTPAuthAlgorithm.sha1),
        (.sha256, .sha256),
        (.sha512, .sha512),
    ])
    func init_code_isAsItWasSent(sent: ASImportableCredential.TOTP.Algorithm, expected: OTPAuthAlgorithm) {
        let sut = CredentialExchangeContents(.testing(items: [
            .testing(title: "Not used", credentials: [
                .testCode(period: 60, digits: 8, userName: "ada@example.com", algorithm: sent, issuer: "Example"),
            ]),
        ]))

        #expect(sut.codes == [OTPAuthCode(
            type: .totp(period: 60),
            data: .init(
                secret: .init(data: Data("12345678901234567890".utf8), format: .base32),
                algorithm: expected,
                digits: .init(value: 8),
                accountName: "ada@example.com",
                issuer: "Example",
            ),
        )])
        #expect(sut.unsupportedAccounts == [])
        #expect(sut.otherCount == 0)
    }

    /// Apple's Passwords app sends a code's names with its login, not with the code.
    @Test(arguments: [nil, "", " \n"])
    func init_codeWithNoNames_takesItsItems(name: String?) {
        let sut = CredentialExchangeContents(.testing(items: [
            .testing(title: " Example ", credentials: [
                .testLogin(userName: "ada@example.com"),
                .testCode(userName: name, issuer: name),
            ]),
        ]))

        #expect(sut.codes.map(\.data.issuer) == ["Example"])
        #expect(sut.codes.map(\.data.accountName) == ["ada@example.com"])
    }

    @Test
    func init_nothingHasAName_hasNone() {
        let sut = CredentialExchangeContents(.testing(items: [
            .testing(credentials: [.testLogin(userName: nil), .testCode()]),
        ]))

        #expect(sut.codes.map(\.data.issuer) == [""])
        #expect(sut.codes.map(\.data.accountName) == [""])
    }

    @Test
    func init_severalAccountsAndItems_keepsTheirOrder() {
        let sut = CredentialExchangeContents(.testing(accounts: [
            [
                .testing(credentials: [.testCode(issuer: "One"), .testCode(issuer: "Two")]),
                .testing(credentials: [.testCode(issuer: "Three")]),
            ],
            [],
            [.testing(credentials: [.testCode(issuer: "Four")])],
        ]))

        #expect(sut.codes.map(\.data.issuer) == ["One", "Two", "Three", "Four"])
    }

    /// The system only checks the shape of what's sent. One that's no use doesn't stop the others.
    @Test(arguments: [
        (
            ASImportableCredential.testCode(secret: Data(), userName: "ada", issuer: "Bad"),
            UnsupportedCodeAccount.Reason.noKey,
        ),
        (.testCode(digits: 0, userName: "ada", issuer: "Bad"), .digits),
        (.testCode(digits: 11, userName: "ada", issuer: "Bad"), .digits),
        (.testCode(digits: .max, userName: "ada", issuer: "Bad"), .digits),
        (.testCode(period: 0, userName: "ada", issuer: "Bad"), .period),
    ])
    func init_codeVaultCantMake_isListedWithTheReason(
        code: ASImportableCredential,
        reason: UnsupportedCodeAccount.Reason,
    ) {
        let sut = CredentialExchangeContents(.testing(items: [
            .testing(credentials: [code]),
            .testing(credentials: [.testCode(issuer: "Good")]),
        ]))

        #expect(sut.unsupportedAccounts == [.init(issuer: "Bad", accountName: "ada", reason: reason)])
        #expect(sut.codes.map(\.data.issuer) == ["Good"])
    }

    /// Any code it takes can make its digits.
    @Test(arguments: [(1, 1), (10, .max)] as [(UInt16, UInt16)])
    func init_codeAtTheLimits_makesDigits(digits: UInt16, period: UInt16) throws {
        let sut = CredentialExchangeContents(.testing(items: [
            .testing(credentials: [.testCode(period: period, digits: digits)]),
        ]))

        let code = try #require(sut.codes.first)
        #expect(code.type == .totp(period: UInt64(period)))
        let rendered = try TOTPAuthCode(period: UInt64(period), data: code.data).renderCode(epochSeconds: 59)
        #expect(rendered.count == Int(digits))
    }

    /// Vault only holds codes: a password isn't kept, nor what it was for.
    @Test
    func init_everythingElse_isOnlyCounted() {
        let sut = CredentialExchangeContents(.testing(items: [
            .testing(title: "Example", credentials: [.testLogin(userName: "ada"), .testPasskey()]),
            .testing(title: "A Note", credentials: [.testNote()]),
        ]))

        #expect(sut.codes == [])
        #expect(sut.unsupportedAccounts == [])
        #expect(sut.otherCount == 3)
    }
}
