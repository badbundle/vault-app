import Foundation
import Testing
@testable import VaultBackup
@testable import VaultFeed

struct SplitBackupScanningHandlerTests {
    private let contents = SplitBackupContents(password: "correct horse", note: "In the safe.")

    @Test
    func decode_anyTwoSheets_givesWhatTheyHold() throws {
        let sheets = try SplitBackup.split(contents).map(\.code)

        for (first, second) in [(0, 1), (0, 2), (1, 2), (2, 1), (2, 0), (1, 0)] {
            let sut = SplitBackupScanningHandler()
            #expect(sut.hasPartialState == false)

            #expect(sut.decode(data: sheets[first]) == .continueScanning(.success))
            #expect(sut.scannedSheetNumber == first + 1)
            #expect(sut.hasPartialState)
            #expect(sut.decode(data: sheets[second]) == .endScanning(.dataRetrieved(contents)))
        }
    }

    /// It stays in front of the camera, and there are two of the same code on it.
    @Test
    func decode_sameSheetAgain_isIgnored() throws {
        let sheets = try SplitBackup.split(contents)
        let sut = SplitBackupScanningHandler()

        _ = sut.decode(data: sheets[0].code)

        #expect(sut.decode(data: sheets[0].code) == .continueScanning(.ignore))
        #expect(sut.problem == nil)
        #expect(sut.setCode == sheets[0].setCode)
    }

    @Test
    func decode_sheetOfAnotherSet_isRefusedAndKeepsTheFirst() throws {
        let sheets = try SplitBackup.split(contents)
        let others = try SplitBackup.split(contents)
        let sut = SplitBackupScanningHandler()
        _ = sut.decode(data: sheets[0].code)

        #expect(sut.decode(data: others[1].code) == .continueScanning(.invalidCode))
        #expect(sut.problem == .anotherSet)
        #expect(sut.scannedSheetNumber == 1)

        #expect(sut.decode(data: sheets[1].code) == .endScanning(.dataRetrieved(contents)))
        #expect(sut.problem == nil)
    }

    /// One sheet has been swapped for a bad copy, with a good checksum, and it's scanned first.
    @Test
    func decode_badCopyFirst_twoGoodSheetsStillOpen() throws {
        let sheets = try SplitBackup.split(contents)
        let badCopy = SplitBackupSheet(
            setID: sheets[0].setID,
            number: .one,
            firstHalf: .random(count: 32),
            secondHalf: .random(count: 32),
            box: sheets[0].box,
        )
        let sut = SplitBackupScanningHandler()
        #expect(sut.decode(data: badCopy.code) == .continueScanning(.success))

        #expect(sut.decode(data: sheets[1].code) == .continueScanning(.invalidCode))
        #expect(sut.problem == .doesNotOpen)
        #expect(sut.decode(data: sheets[1].code) == .continueScanning(.ignore))

        #expect(sut.decode(data: sheets[2].code) == .endScanning(.dataRetrieved(contents)))
        #expect(sut.problem == nil)
    }

    @Test
    func startAgain_forgetsTheFirstSheet() throws {
        let sheets = try SplitBackup.split(contents)
        let others = try SplitBackup.split(contents)
        let sut = SplitBackupScanningHandler()
        _ = sut.decode(data: sheets[0].code)
        _ = sut.decode(data: others[1].code)

        sut.startAgain()

        #expect(sut.hasPartialState == false)
        #expect(sut.problem == nil)
        #expect(sut.decode(data: others[1].code) == .continueScanning(.success))
        #expect(sut.decode(data: others[2].code) == .endScanning(.dataRetrieved(contents)))
    }

    @Test
    func decode_anythingElse_saysWhatsWrong() throws {
        let sheet = try #require(SplitBackup.split(contents).first).code
        let sut = SplitBackupScanningHandler()

        #expect(sut.decode(data: "https://example.com") == .continueScanning(.invalidCode))
        #expect(sut.problem == .notASheet)
        #expect(sut.decode(data: String(sheet.dropLast(8))) == .continueScanning(.invalidCode))
        #expect(sut.problem == .damaged)
        #expect(sut.hasPartialState == false)
    }
}
