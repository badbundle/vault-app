import Foundation
import Testing
import VaultCore
@testable import VaultFeed

struct GoogleAuthenticatorExportScanningHandlerTests {
    private let link1 = GoogleAuthenticatorLinks.part1
    private let link2 = GoogleAuthenticatorLinks.part2
    private let link3 = GoogleAuthenticatorLinks.part3

    @Test
    func init_hasNoProgress() {
        let sut = GoogleAuthenticatorExportScanningHandler()

        #expect(sut.progress == nil)
        #expect(sut.export == nil)
        #expect(sut.hasPartialState == false)
    }

    @Test
    func decode_onlyPart_isTheWholeExport() throws {
        let sut = GoogleAuthenticatorExportScanningHandler()

        let export = try #require(sut.decode(data: GoogleAuthenticatorLinks.onlyPart).export)

        #expect(export.codes.map(\.data.accountName) == ["ada@example.com", "grace", "alan", "counter"])
        #expect(sut.export == export)
    }

    /// The accounts come out in Google Authenticator's order, each once, whatever order they were scanned in.
    @Test
    func decode_partsInAnyOrder_areTheExportOnceTheyAreAllScanned() throws {
        let sut = GoogleAuthenticatorExportScanningHandler()

        #expect(sut.decode(data: link3) == .continueScanning(.success))
        #expect(sut.progress == .init(total: 3, scannedIndexes: [2]))
        #expect(sut.progress?.remainingDescription == "code 1 and code 2")
        #expect(sut.hasPartialState)
        #expect(sut.decode(data: link1) == .continueScanning(.success))
        #expect(sut.export == nil)
        let export = try #require(sut.decode(data: link2).export)

        #expect(export.codes.map(\.data.accountName) == ["one", "two", "three", "four"])
        #expect(sut.progress?.remainingIndexes == [])
    }

    @Test
    func decode_samePartAgain_isIgnored() {
        let sut = GoogleAuthenticatorExportScanningHandler()
        _ = sut.decode(data: link1)

        #expect(sut.decode(data: link1) == .continueScanning(.ignore))
        #expect(sut.progress == .init(total: 3, scannedIndexes: [0]))
    }

    @Test
    func decode_partOfAnotherExport_isRefused() {
        let sut = GoogleAuthenticatorExportScanningHandler()
        _ = sut.decode(data: link1)

        #expect(sut.decode(data: GoogleAuthenticatorLinks.anotherExport) == .continueScanning(.invalidCode))
        #expect(sut.isFromAnotherExport)
        #expect(sut.progress == .init(total: 3, scannedIndexes: [0]))

        #expect(sut.decode(data: link2) == .continueScanning(.success))
        #expect(sut.isFromAnotherExport == false)
    }

    @Test(arguments: [
        "",
        "otpauth://totp/Example:ada?secret=JBSWY3DPEHPK3PXP",
        "otpauth-migration://offline?data=AAAA",
    ])
    func decode_anythingElse_isInvalidAndKeepsWhatWasScanned(text: String) {
        let sut = GoogleAuthenticatorExportScanningHandler()
        _ = sut.decode(data: link1)

        #expect(sut.decode(data: text) == .continueScanning(.invalidCode))
        #expect(sut.isFromAnotherExport == false)
        #expect(sut.progress == .init(total: 3, scannedIndexes: [0]))
    }

    @Test
    func init_firstPart_countsAsScanned() throws {
        let part = try GoogleAuthenticatorExportDecoder().decode(link2)
        let sut = GoogleAuthenticatorExportScanningHandler(firstPart: part)

        #expect(sut.progress == .init(total: 3, scannedIndexes: [1]))
        #expect(sut.decode(data: link2) == .continueScanning(.ignore))
    }
}

extension CodeScanningResult<GoogleAuthenticatorExport> {
    fileprivate var export: GoogleAuthenticatorExport? {
        guard case let .endScanning(.dataRetrieved(export)) = self else { return nil }
        return export
    }
}
