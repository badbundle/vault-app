import Foundation
import ImageTools
import PDFKit
import TestHelpers
import Testing
import VaultExport
@testable import VaultBackup

@MainActor
struct SplitBackupPDFGeneratorTests {
    @Test(arguments: SplitBackupSheet.Number.allCases)
    func makePDF_a4(number: SplitBackupSheet.Number) throws {
        let pdf = try makePDF(number: number, size: A4DocumentSize())

        #expect(pdf.pageCount == 1)
        assertSnapshot(of: pdf, as: .pdf(), named: "sheet\(number.rawValue)")
    }

    @Test
    func makePDF_usLetter() throws {
        let pdf = try makePDF(number: .one, size: USLetterDocumentSize())

        #expect(pdf.pageCount == 1)
        assertSnapshot(of: pdf, as: .pdf())
    }

    /// The same code on each half of the page, so damage to one leaves the other, and never a code from another sheet.
    ///
    /// Each half is read by itself, as someone scanning a damaged sheet would.
    @Test(arguments: [A4DocumentSize(), USLetterDocumentSize()] as [any PDFDocumentSize])
    func makePDF_hasTheSheetsOwnCodeTwice(size: any PDFDocumentSize) throws {
        for sheet in try Self.sheets() {
            let pdf = try makePDF(number: sheet.number, size: size)

            let page = try #require(pdf.page(at: 0))
            let halves = page.bounds(for: .mediaBox).divided(
                atDistance: page.bounds(for: .mediaBox).midX,
                from: .minXEdge,
            )
            for half in [halves.slice, halves.remainder] {
                page.setBounds(half, for: .cropBox)
                let codes = try QRCodeReader.codes(in: #require(pdf.dataRepresentation()))
                #expect(codes == [sheet.code])
            }
        }
    }

    /// A sheet is for someone who may not know what it is, but says nothing about what it opens.
    @Test
    func makePDF_saysWhatItIsAndNothingItHolds() throws {
        for sheet in try Self.sheets() {
            let pdf = try makePDF(number: sheet.number, size: A4DocumentSize())

            let text = try #require(pdf.string)
            #expect(text.contains("Split Backup, sheet \(sheet.number.rawValue) of 3"))
            #expect(text.contains("Set \(sheet.setCode)"))
            #expect(!text.contains(Self.contents.password))
            #expect(!text.contains(Self.contents.note))
            let attributes = try #require(pdf.documentAttributes as? [String: Any])
            #expect(attributes["Title"] as? String == "Split Backup, sheet \(sheet.number.rawValue) of 3")
        }
    }

    // MARK: - Helpers

    private static let contents = SplitBackupContents(password: "correct horse battery", note: "In the safe.")

    /// Always the same three sheets.
    private static func sheets() throws -> [SplitBackupSheet] {
        try SplitBackup.split(contents, randomness: .published)
    }

    private func makePDF(number: SplitBackupSheet.Number, size: any PDFDocumentSize) throws -> PDFDocument {
        let sheet = try #require(Self.sheets().first { $0.number == number })
        return try SplitBackupPDFGenerator(size: size, applicationName: "Vault")
            .makePDF(sheet: sheet, created: Date(timeIntervalSince1970: 1_706_462_841))
    }
}
