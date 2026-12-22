import CoreImage
import Foundation
import PDFKit
import TestHelpers
import Testing
import VaultExport
@testable import VaultBackup

@MainActor
struct VaultBackupPDFGeneratorSnapshotTests {
    @Test
    func makeDocument_attachesMetadataDocumentAttributes() throws {
        let payload = makeTestingPayload(encryptedDataLength: 100)

        let sut = makeSUT()
        let pdf = try sut.makePDF(payload: payload)

        let attributes = pdf.documentAttributes as? [String: Any]
        #expect(attributes?["Creator"] as? String == "my app")
        #expect(attributes?["Author"] as? String == "my author")
        #expect(attributes?["Title"] as? String == "my document")
    }

    @Test
    func makeDocument_attachesEncryptedPayloadAsAnnotationOnFirstPage() throws {
        let payload = makeTestingPayload(encryptedDataLength: 100)

        let sut = makeSUT()
        let pdf = try sut.makePDF(payload: payload)

        let pageOne = try #require(pdf.page(at: 0))
        let annotations = pageOne.annotations
        try #require(annotations.count == 1)

        let targetAnnotation = try #require(annotations.first)

        let expected =
            "vault.backup.encrypted-vault:ewogICJFTkNSWVBUSU9OX0FVVEhfVEFHIiA6ICJJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU1qSXlNakl5TWpJeU09IiwKICAiRU5DUllQVElPTl9EQVRBIiA6ICJSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSVVZGUlVWRlJVVkZSUT09IiwKICAiRU5DUllQVElPTl9JViIgOiAicjYrdnI2K3ZyNit2cjYrdnI2K3ZyNit2cjYrdnI2K3ZyNit2cjYrdiIsCiAgIkVOQ1JZUFRJT05fVkVSU0lPTiIgOiAiMS4wLjAiLAogICJLRVlHRU5fU0FMVCIgOiAiSWlJaUlpSWlJaUlpSWc9PSIsCiAgIktFWUdFTl9TSUdOQVRVUkUiIDogInNpZ25hdHVyZSIKfQ=="
        let retrieved = targetAnnotation.contents
        #expect(retrieved == expected)
    }

    @Test
    func makeDocument_createsExpectedContent() throws {
        let payload = makeTestingPayload(encryptedDataLength: 10000)
        let sut = makeSUT()

        let pdf = try sut.makePDF(payload: payload)

        assertSnapshot(of: pdf, as: .pdf())
    }

    @Test
    func makeDocument_sizesCorrectlyToOtherSize() throws {
        let payload = makeTestingPayload(encryptedDataLength: 10000)
        let sut = makeSUT(size: A5DocumentSize())

        let pdf = try sut.makePDF(payload: payload)

        assertSnapshot(of: pdf, as: .pdf())
    }

    /// The smallest paper has the least room for the header, which has to be there in full on every page: the seal's
    /// code matches a loose page to its backup.
    @Test
    func makeDocument_smallestPaper_everyPagesHeaderIsInFull() throws {
        let payload = makeTestingPayload(encryptedDataLength: 10000)
        let sut = makeSUT(size: A5DocumentSize())

        let pdf = try sut.makePDF(payload: payload)

        let sealCode = BackupSeal(encryptedVault: payload.encryptedVault).code
        try #require(pdf.pageCount > 1)
        for index in 0 ..< pdf.pageCount {
            let text = try #require(pdf.page(at: index)?.string)
            #expect(text.contains("· Seal \(sealCode)"))
            #expect(text.contains("Page \(index + 1) of \(pdf.pageCount)"))
        }
    }

    /// Each code has its place in the backup printed around it, which mustn't stop it being read.
    @Test(arguments: [A4DocumentSize(), A5DocumentSize()] as [any PDFDocumentSize])
    func makeDocument_numbersEachCodeAndEveryCodeStillScans(size: any PDFDocumentSize) throws {
        let payload = makeTestingPayload(encryptedDataLength: 1000)
        let sut = makeSUT(size: size)

        let pdf = try sut.makePDF(payload: payload)

        try #require(pdf.pageCount == 1)
        let page = try #require(pdf.page(at: 0))
        var decoder = DataShardDecoder()
        var number = 0
        repeat {
            number += 1
            // The area the number is printed around, scanned alone, as someone holding a camera over it would. It goes
            // out past the outline, to half way to the next code.
            let printed = pdf.findString("#\(number)", withOptions: .literal).map { $0.bounds(for: page) }
            let area = try #require(printed.first, "No #\(number)")
            #expect(printed.count >= 20, "#\(number) isn't on each side at least 5 times")
            let block = printed.reduce(area) { $0.union($1) }.insetBy(dx: -4, dy: -4)
            let message = try #require(try scanQRCode(on: page, in: block))
            try decoder.add(shardData: Data(message.utf8))
            #expect(decoder.state?.collectedIndexes == Set(0 ..< number), "#\(number) is around another code")
        } while !decoder.isReadyToDecode && number < 9
        #expect(decoder.isReadyToDecode)
    }
}

// MARK: - Helpers

extension VaultBackupPDFGeneratorSnapshotTests {
    private func makeSUT(size: some PDFDocumentSize = A4DocumentSize()) -> VaultBackupPDFGenerator {
        VaultBackupPDFGenerator(
            size: size,
            documentTitle: "my document",
            applicationName: "my app",
            authorName: "my author",
        )
    }

    /// The text of the QR code in this area of the page.
    ///
    /// `CIDetector` misses some codes at some sizes, whatever is around them, so it looks at a few, as a camera does
    /// while it's moved closer.
    private func scanQRCode(on page: PDFPage, in area: CGRect) throws -> String? {
        for scale in [4, 6, 8] as [CGFloat] {
            if let message = try scanQRCode(on: page, in: area, scale: scale) {
                return message
            }
        }
        return nil
    }

    private func scanQRCode(on page: PDFPage, in area: CGRect, scale: CGFloat) throws -> String? {
        let context = try #require(CGContext(
            data: nil,
            width: Int(area.width * scale),
            height: Int(area.height * scale),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -area.minX, y: -area.minY)
        page.draw(with: .mediaBox, to: context)
        let image = try CIImage(cgImage: #require(context.makeImage()))
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh],
        )
        return detector?.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
    }

    private func makeTestingPayload(encryptedDataLength: Int) -> VaultExportPayload {
        let encryptedData = Data(repeating: 0x45, count: encryptedDataLength)
        let authData = Data(repeating: 0x23, count: 200)
        let ivData = Data(repeating: 0xAF, count: 30)
        let keySalt = Data(repeating: 0x22, count: 10)
        let userDescription = Array(repeating: "User description.", count: 20).joined(separator: " ")
        let createdDate = Date(timeIntervalSince1970: 1_706_462_841)
        return VaultExportPayload(
            encryptedVault: .init(
                version: "1.0.0",
                data: encryptedData,
                authentication: authData,
                encryptionIV: ivData,
                keygenSalt: keySalt,
                keygenSignature: "signature",
            ),
            userDescription: userDescription,
            created: createdDate,
        )
    }
}
