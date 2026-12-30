import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import ImageTools
import PDFKit
import Testing
import UniformTypeIdentifiers

struct QRCodeReaderTests {
    @Test
    func codes_picture_readsEveryCodeInIt() throws {
        let picture = try Self.png(of: ["first", "second"])

        #expect(Set(QRCodeReader.codes(in: picture)) == ["first", "second"])
    }

    @Test
    func codes_pdf_readsEveryPage() throws {
        let pdf = try Self.pdf(pages: [["one"], [], ["two", "three"]])

        #expect(Set(QRCodeReader.codes(in: pdf)) == ["one", "two", "three"])
    }

    /// Scanners often turn a page rather than its picture.
    @Test(arguments: [90, 180, 270])
    func codes_turnedPage_isRead(degrees: Int) throws {
        let pdf = try Self.pdf(pages: [["turned"]], rotation: degrees)

        #expect(QRCodeReader.codes(in: pdf) == ["turned"])
    }

    /// The page's size is whatever the file says, so it can't decide how much memory drawing it takes.
    @Test(arguments: [0.01, 1, 200])
    func codes_pageOfAnySize_isRead(scale: Double) throws {
        let pdf = try Self.pdf(pages: [["any size"]], scale: scale)

        #expect(QRCodeReader.codes(in: pdf) == ["any size"])
    }

    @Test
    func codes_longPDF_stopsAfterItsFirstPages() throws {
        let pdf = try Self.pdf(pages: (1 ... 22).map { ["page \($0)"] })

        #expect(Set(QRCodeReader.codes(in: pdf)) == Set((1 ... 20).map { "page \($0)" }))
    }

    @Test(arguments: [Data(), Data("not a picture".utf8), Data("%PDF-1.7\nbut not really".utf8)])
    func codes_anythingElse_isNone(data: Data) {
        #expect(QRCodeReader.codes(in: data) == [])
    }

    @Test
    func codes_pictureWithoutACode_isNone() throws {
        #expect(try QRCodeReader.codes(in: Self.png(of: [])) == [])
    }
}

// MARK: - Helpers

extension QRCodeReaderTests {
    private static let side: CGFloat = 300

    /// The codes side by side on white.
    private static func png(of texts: [String]) throws -> Data {
        let size = CGSize(width: side * CGFloat(max(texts.count, 1)), height: side)
        let context = try #require(CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue,
        ))
        try draw(texts, in: context, size: size)
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil,
        ))
        try CGImageDestinationAddImage(destination, #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// A page for each list of codes, `scale` times the size of the codes on it.
    private static func pdf(pages: [[String]], rotation: Int = 0, scale: CGFloat = 1) throws -> Data {
        let data = NSMutableData()
        let size = CGSize(width: side * 2, height: side)
        var box = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        let consumer = try #require(CGDataConsumer(data: data))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        for texts in pages {
            context.beginPDFPage(nil)
            context.scaleBy(x: scale, y: scale)
            try draw(texts, in: context, size: size)
            context.endPDFPage()
        }
        context.closePDF()
        guard rotation != 0 else { return data as Data }
        let document = try #require(PDFDocument(data: data as Data))
        for index in 0 ..< document.pageCount {
            document.page(at: index)?.rotation = rotation
        }
        return try #require(document.dataRepresentation())
    }

    private static func draw(_ texts: [String], in context: CGContext, size: CGSize) throws {
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        context.interpolationQuality = .none
        for (index, text) in texts.enumerated() {
            let area = CGRect(x: CGFloat(index) * side, y: 0, width: side, height: side)
            try context.draw(qrCode(of: text), in: area.insetBy(dx: 30, dy: 30))
        }
    }

    private static func qrCode(of text: String) throws -> CGImage {
        let filter = try #require(CIFilter(name: "CIQRCodeGenerator"))
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        let image = try #require(filter.outputImage)
        return try #require(CIContext().createCGImage(image, from: image.extent))
    }
}
