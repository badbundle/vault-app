import Foundation
import Testing
import VaultCore
@testable import VaultFeed

struct SetupLinkTests {
    @Test
    func init_setupLink_isItsCode() throws {
        let link = try SetupLink(url: url(
            "otpauth://totp/Example:ada@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example&algorithm=SHA256&digits=8&period=60",
        ))

        #expect(try link == .code(OTPAuthCode(
            type: .totp(period: 60),
            data: .init(
                secret: .base32EncodedString("JBSWY3DPEHPK3PXP"),
                algorithm: .sha256,
                digits: .init(value: 8),
                accountName: "ada@example.com",
                issuer: "Example",
            ),
        )))
    }

    /// A URL's scheme is the same in any case.
    @Test
    func init_schemeInCapitals_isStillASetupLink() throws {
        let link = try SetupLink(url: url("OTPAUTH://totp/ada?secret=JBSWY3DPEHPK3PXP"))

        guard case .code = link else {
            Issue.record("Expected a code")
            return
        }
    }

    @Test(arguments: [
        "vault://otp/5E4B1B1C-3D0F-4B0E-9B0E-0D3C2A8B5C7D/detail",
        "https://example.com/?secret=JBSWY3DPEHPK3PXP",
        "apple-otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP",
        "otpauth-migration://offline?data=AA",
    ])
    func init_anyOtherLink_isNil(string: String) throws {
        #expect(try SetupLink(url: url(string)) == nil)
    }

    /// The same checks as a scanned code's (G77), and a code with no key is no use at all.
    @Test(arguments: [
        "otpauth://",
        "otpauth://totp",
        "otpauth://totp/ada",
        "otpauth://totp/ada?secret=",
        "otpauth://totp/ada?secret=not!base32",
        "otpauth://steam/ada?secret=JBSWY3DPEHPK3PXP",
        "otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP&period=0",
        "otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP&digits=999999",
        "otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP&algorithm=MD4",
        "otpauth://hotp/ada?secret=JBSWY3DPEHPK3PXP&counter=18446744073709551615",
    ])
    func init_malformedLink_isUnusable(string: String) throws {
        #expect(try SetupLink(url: url(string)) == .unusable)
    }

    @Test
    func init_longerThanTheLongestQRCode_isUnusable() throws {
        let start = "otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP&issuer="
        let longest = start + String(repeating: "a", count: SetupLink.maximumLength - start.count)

        #expect(try SetupLink(url: url(longest)) != .unusable)
        #expect(try SetupLink(url: url(longest + "a")) == .unusable)
    }

    /// Any web page can open a link, so it can't be a way to lose what the user is typing.
    @Test
    func outcome_whileAnItemIsBeingEdited_isIgnored() throws {
        let link = try #require(SetupLink(url: url("otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP")))

        #expect(link.outcome(isEditingItem: true) == .ignored)
        #expect(SetupLink.unusable.outcome(isEditingItem: true) == .ignored)
    }

    @Test
    func outcome_whileNothingIsBeingEdited_isANewCodeOrUnusable() throws {
        let link = try #require(SetupLink(url: url("otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP")))
        guard case let .code(code) = link else {
            Issue.record("Expected a code")
            return
        }

        #expect(link.outcome(isEditingItem: false) == .newCode(code))
        #expect(SetupLink.unusable.outcome(isEditingItem: false) == .unusable)
    }

    private func url(_ string: String) throws -> URL {
        try #require(URL(string: string))
    }
}
