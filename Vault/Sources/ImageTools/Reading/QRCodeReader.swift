import CoreGraphics
import Foundation
import Vision

/// Reads the text of the QR codes in a picture or a PDF, on this device, with Vision.
public enum QRCodeReader {
    /// The most pages of a PDF that are read. A Split Backup's sheet is one.
    static let maximumPages = 20
    /// How many pixels a page's longer side is drawn at: about 200 to the inch on A4, enough for the densest code Vault
    /// prints.
    private static let pageLength: CGFloat = 2400

    /// The text of every QR code in `data`, a PDF or any picture the system can open, in no particular order. None if
    /// it's neither, or has none.
    public static func codes(in data: Data) -> [String] {
        if data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil {
            return codes(inPDF: data)
        }
        return codes(using: VNImageRequestHandler(data: data))
    }

    private static func codes(inPDF data: Data) -> [String] {
        guard
            let provider = CGDataProvider(data: data as CFData),
            let document = CGPDFDocument(provider),
            document.numberOfPages > 0
        else { return [] }
        return (1 ... min(document.numberOfPages, maximumPages)).flatMap { number -> [String] in
            guard let page = document.page(at: number), let image = draw(page) else { return [] }
            return codes(using: VNImageRequestHandler(cgImage: image))
        }
    }

    private static func codes(using handler: VNImageRequestHandler) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        #if targetEnvironment(simulator)
        // Later revisions fail in the simulator, with "Could not create inference context". `VNDetectBarcodesRequest`
        // calls this one `VNDetectBarcodesRequestRevision1`, which is deprecated on a device.
        request.revision = 1
        #endif
        guard (try? handler.perform([request])) != nil else { return [] }
        return request.results?.compactMap(\.payloadStringValue) ?? []
    }

    /// The page on white, at a size that doesn't depend on what the PDF says its size is, as that could be anything.
    private static func draw(_ page: CGPDFPage) -> CGImage? {
        let box = page.getBoxRect(.cropBox)
        guard box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0 else { return nil }
        let isSideways = !page.rotationAngle.isMultiple(of: 180)
        let size = isSideways ? CGSize(width: box.height, height: box.width) : box.size
        let scale = pageLength / max(size.width, size.height)
        let pixels = CGSize(width: (size.width * scale).rounded(.up), height: (size.height * scale).rounded(.up))
        guard
            pixels.width >= 1, pixels.height >= 1,
            let context = CGContext(
                data: nil,
                width: Int(pixels.width),
                height: Int(pixels.height),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue,
            )
        else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(origin: .zero, size: pixels))
        context.scaleBy(x: scale, y: scale)
        // Only ever makes a page smaller by itself, so the scaling is done above.
        context.concatenate(page.getDrawingTransform(
            .cropBox,
            rect: CGRect(origin: .zero, size: size),
            rotate: 0,
            preserveAspectRatio: true,
        ))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
