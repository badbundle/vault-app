import Foundation
import Testing
@testable import VaultCore

/// The links here were made with Google's own protocol buffer library, from the published message, so the reader isn't
/// checked against a writer of Vault's own. None has a key anyone uses: each is "12345678901234567890", the test key of
/// RFC 4226.
struct GoogleAuthenticatorExportDecoderTests {
    let sut = GoogleAuthenticatorExportDecoder()
    private let secret = OTPAuthSecret(data: Data("12345678901234567890".utf8), format: .base32)

    @Test
    func decode_everyKindOfCode() throws {
        let part = try sut.decode(
            "otpauth-migration://offline?data=Cj4KFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEhdFeGFtcGxlOmFkYUBleGFtcGxlLmNvbRoHRXhhbXBsZSABKAEwAgorChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIFZ3JhY2UaBlNoYTI1NiACKAIwAgoqChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIEYWxhbhoGU2hhNTEyIAMoATACCjAKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgdjb3VudGVyGgdDb3VudGVyIAEoATABOAQQAhgBKK76p7P7%2F%2F%2F%2F%2FwE%3D",
        )

        #expect(part.exportID == -1_234_567_890)
        #expect(part.index == 0)
        #expect(part.count == 1)
        #expect(part.unsupportedAccounts == [])
        #expect(part.codes == [
            code(.totp(period: 30), .sha1, 6, issuer: "Example", accountName: "ada@example.com"),
            code(.totp(period: 30), .sha256, 8, issuer: "Sha256", accountName: "grace"),
            code(.totp(period: 30), .sha512, 6, issuer: "Sha512", accountName: "alan"),
            code(.hotp(counter: 4), .sha1, 6, issuer: "Counter", accountName: "counter"),
        ])
    }

    /// The rest of the export is still read, and the user is told which accounts are left out.
    @Test
    func decode_accountsVaultCantMakeCodesFor_areListedWithTheReason() throws {
        let part = try sut.decode(
            "otpauth-migration://offline?data=CiQKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgNtZDUaAUEgBCgBMAIKJAoUMTIzNDU2Nzg5MDEyMzQ1Njc4OTASA2FsZxoBQiAJKAEwAgonChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIGZGlnaXRzGgFDIAEoAzACCiMKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgR0eXBlGgFEIAEoAQolChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIEdHlwZRoBRSABKAEwAwoQEgVub2tleRoBRiABKAEwAgo0ChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIIbmVnYXRpdmUaAUcgASgBMAE4%2F%2F%2F%2F%2F%2F%2F%2F%2F%2F%2F%2FAQolChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIEZmluZRoBSCABKAEwAhACGAE%3D",
        )

        #expect(part.codes == [code(.totp(period: 30), .sha1, 6, issuer: "H", accountName: "fine")])
        #expect(part.unsupportedAccounts == [
            .init(issuer: "A", accountName: "md5", reason: .algorithm),
            .init(issuer: "B", accountName: "alg", reason: .algorithm),
            .init(issuer: "C", accountName: "digits", reason: .digits),
            .init(issuer: "D", accountName: "type", reason: .type),
            .init(issuer: "E", accountName: "type", reason: .type),
            .init(issuer: "F", accountName: "nokey", reason: .noKey),
            .init(issuer: "G", accountName: "negative", reason: .counter),
        ])
    }

    @Test(arguments: [
        (
            "otpauth-migration://offline?data=CioKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgNvbmUaB0V4YW1wbGUgASgBMAIKKgoUMTIzNDU2Nzg5MDEyMzQ1Njc4OTASA3R3bxoHRXhhbXBsZSABKAEwAhACGAMoTQ%3D%3D",
            0,
            ["one", "two"],
        ),
        (
            "otpauth-migration://offline?data=CiwKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgV0aHJlZRoHRXhhbXBsZSABKAEwAhACGAMgAShN",
            1,
            ["three"],
        ),
        (
            "otpauth-migration://offline?data=CisKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgRmb3VyGgdFeGFtcGxlIAEoATACCioKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgNvbmUaB0V4YW1wbGUgASgBMAIQAhgDIAIoTQ%3D%3D",
            2,
            ["four", "one"],
        ),
    ])
    func decode_partOfAnExport(link: String, index: Int, accounts: [String]) throws {
        let part = try sut.decode(link)

        #expect(part.exportID == 77)
        #expect(part.index == index)
        #expect(part.count == 3)
        #expect(part.codes.map(\.data.accountName) == accounts)
    }

    /// A later version of Google Authenticator can add fields.
    @Test
    func decode_fieldsItDoesntKnow_areSkipped() throws {
        let part = try sut.decode(
            "otpauth-migration://offline?data=CjoKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgVsYXRlchoHRXhhbXBsZSABKAEwAkIDYWJjSQUAAAAAAAAAEAIYAQ%3D%3D",
        )

        #expect(part.codes == [code(.totp(period: 30), .sha1, 6, issuer: "Example", accountName: "later")])
    }

    @Test(arguments: [
        ("Example:ada", "Example", "Example", "ada"),
        ("example: ada", "Example", "Example", "ada"),
        ("Example:ada", "", "Example", "ada"),
        ("ada", "", "", "ada"),
        ("ada", "Example", "Example", "ada"),
        ("Other:ada", "Example", "Example", "Other:ada"),
        (":ada", "", "", ":ada"),
        ("Example:", "", "", "Example:"),
        ("  ada ", " Example ", "Example", "ada"),
    ])
    func decode_label(name: String, issuer: String, expectedIssuer: String, expectedAccount: String) throws {
        let account = field(1, Data("key".utf8)) + field(2, Data(name.utf8)) + field(3, Data(issuer.utf8)) + [0x30, 2]
        let part = try sut.decode(link(field(1, account)))

        #expect(part.codes.map(\.data.issuer) == [expectedIssuer])
        #expect(part.codes.map(\.data.accountName) == [expectedAccount])
    }

    @Test
    func decode_nameThatIsntUTF8_stillHasItsKey() throws {
        let account = field(1, Data("key".utf8)) + field(2, Data("ada".utf8) + [0xFF]) + [0x30, 2]
        let part = try sut.decode(link(field(1, account)))

        #expect(part.codes.map(\.data.secret.data) == [Data("key".utf8)])
        #expect(part.codes.map(\.data.accountName) == ["ada\u{FFFD}"])
    }

    /// Left out, the algorithm and digits are what an `otpauth` link's would be.
    @Test
    func decode_algorithmAndDigitsLeftOut_areTheDefaults() throws {
        let part = try sut.decode(link(field(1, field(1, Data("key".utf8)) + [0x30, 2])))

        #expect(part.codes.map(\.data.algorithm) == [.sha1])
        #expect(part.codes.map(\.data.digits) == [6])
    }

    @Test
    func decode_base64WithoutPaddingOrPercentEncoding() throws {
        let account = field(1, Data([0xFB, 0xFF, 0xFE])) + [0x30, 2]
        let base64 = field(1, account).base64EncodedString()
        #expect(base64.contains("+") || base64.contains("/"))
        let unpadded = base64.trimmingCharacters(in: CharacterSet(charactersIn: "="))
        let urlSafe = unpadded.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")

        for data in [base64, unpadded, urlSafe] {
            let part = try sut.decode("otpauth-migration://offline?data=\(data)")
            #expect(part.codes.map(\.data.secret.data) == [Data([0xFB, 0xFF, 0xFE])])
        }
    }

    @Test(arguments: [
        "",
        "https://example.com",
        "otpauth://totp/Example:ada?secret=JBSWY3DPEHPK3PXP",
        "otpauth-migration",
    ])
    func decode_notAnExport(text: String) {
        #expect(GoogleAuthenticatorExportDecoder.isExport(text) == false)
        #expect(throws: GoogleAuthenticatorExportDecoder.DecodingError.notAnExport) {
            try sut.decode(text)
        }
    }

    @Test(arguments: [
        "otpauth-migration:",
        "otpauth-migration://offline",
        "otpauth-migration://offline?data=",
        "otpauth-migration://offline?data=****",
        "otpauth-migration://offline?other=CgA%3D",
        "otpauth-migration://online?data=CgA%3D",
    ])
    func decode_linkWithNothingToRead_isMalformed(text: String) {
        #expect(GoogleAuthenticatorExportDecoder.isExport(text))
        #expect(throws: GoogleAuthenticatorExportDecoder.DecodingError.malformed) {
            try sut.decode(text)
        }
    }

    @Test(arguments: [
        // An account longer than what's left.
        [0x0A, 0x05, 0x01],
        // One whose length doesn't fit in an `Int`.
        [0x0A, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01],
        // A number that never ends.
        [0x10, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01],
        // One larger than 64 bits.
        [0x10, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x02],
        // A number that stops short.
        [0x10, 0x80],
        // A field numbered zero.
        [0x00, 0x01],
        // A group, and a kind of field that doesn't exist.
        [0x0B],
        [0x0F],
        // A fixed-size field that stops short.
        [0x4D, 0x00],
        // An account with a key longer than the account.
        [0x0A, 0x02, 0x0A, 0x09],
        // Part 2 of 1, part 3 of 2, and parts below zero.
        [0x18, 0x01, 0x20, 0x01],
        [0x18, 0x02, 0x20, 0x02],
        [0x20, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01],
        [0x18, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01],
    ] as [[UInt8]])
    func decode_malformedPayload(bytes: [UInt8]) {
        #expect(throws: GoogleAuthenticatorExportDecoder.DecodingError.malformed) {
            try sut.decode(link(Data(bytes)))
        }
    }

    @Test
    func decode_largerThanAnyExportCouldBe_isRefused() throws {
        let account = field(1, Data("k".utf8)) + [0x30, 2]
        let most = Data(repeatElement(field(1, account), count: 100).joined())
        #expect(try sut.decode(link(most)).codes.count == 100)

        #expect(throws: GoogleAuthenticatorExportDecoder.DecodingError.tooLarge) {
            try sut.decode(link(most + field(1, account)))
        }
        #expect(throws: GoogleAuthenticatorExportDecoder.DecodingError.tooLarge) {
            // 101 parts.
            try sut.decode(link(Data([0x18, 0x65])))
        }
        #expect(throws: GoogleAuthenticatorExportDecoder.DecodingError.tooLarge) {
            try sut.decode("otpauth-migration://offline?data=" + String(repeating: "A", count: 8192))
        }
    }

    @Test
    func decode_fuzzed_neverCrashes() throws {
        let part = field(
            1,
            field(1, Data("12345678901234567890".utf8)) + field(2, Data("ada".utf8)) + [0x20, 1, 0x28, 1],
        )
            + [0x10, 2, 0x18, 3, 0x20, 1, 0x28, 77]
        for _ in 0 ..< 5000 {
            var bytes = part
            for _ in 0 ..< Int.random(in: 1 ... 6) {
                bytes[Int.random(in: bytes.indices)] = .random(in: .min ... .max)
            }
            _ = try? sut.decode(link(bytes.prefix(.random(in: 0 ... bytes.count))))
        }
    }

    // MARK: - Helpers

    private func code(
        _ type: OTPAuthType,
        _ algorithm: OTPAuthAlgorithm,
        _ digits: OTPAuthDigits,
        issuer: String,
        accountName: String,
    ) -> OTPAuthCode {
        OTPAuthCode(
            type: type,
            data: .init(
                secret: secret,
                algorithm: algorithm,
                digits: digits,
                accountName: accountName,
                issuer: issuer,
            ),
        )
    }

    /// A field of bytes, up to 127 of them.
    private func field(_ number: UInt8, _ bytes: Data) -> Data {
        Data([number << 3 | 2, UInt8(bytes.count)]) + bytes
    }

    private func link(_ payload: Data) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let data = payload.base64EncodedString().addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return "otpauth-migration://offline?data=\(data)"
    }
}
