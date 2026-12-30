import Foundation
import Testing
@testable import VaultFeed

struct OTPCodeScanningHandlerTests {
    let sut = OTPCodeScanningHandler()

    @Test
    func hasPartialState_isFalse() {
        #expect(sut.hasPartialState == false)
    }

    @Test(arguments: ["", "invalid", "invalid://totp/issuer"])
    func decode_invalidDataReturnsInvalidCode(string: String) {
        let result = sut.decode(data: string)
        #expect(result == .continueScanning(.invalidCode))
    }

    @Test
    func decode_successCompletesWithExpectedCode() {
        let result = sut.decode(data: "otpauth://totp/issuer?secret=AA&algorithm=SHA256&digits=7&period=32")

        switch result {
        case let .endScanning(.dataRetrieved(.code(code))):
            #expect(code.data.secret.base32EncodedString == "AA======")
            #expect(code.data.algorithm == .sha256)
            #expect(code.type.kind == .totp)
            #expect(code.data.digits == .init(value: 7))
        default:
            Issue.record("Expected completedScanning, got \(result)")
        }
    }

    /// Scanned where one code was expected, it's imported instead.
    @Test
    func decode_googleAuthenticatorExport_endsWithThatPart() {
        let result = sut.decode(data: GoogleAuthenticatorLinks.part2)

        guard case let .endScanning(.dataRetrieved(.googleAuthenticatorExport(part))) = result else {
            Issue.record("Expected an export, got \(result)")
            return
        }
        #expect(part.index == 1)
        #expect(part.count == 3)
    }

    @Test
    func decode_googleAuthenticatorExportThatCantBeRead_isInvalid() {
        #expect(sut.decode(data: "otpauth-migration://offline?data=AAAA") == .continueScanning(.invalidCode))
    }
}
