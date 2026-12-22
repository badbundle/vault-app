import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// A data block's number, such as "#3", repeated in small text along all four sides of its image, so it can be read
/// whichever way up the page is, with a thin outline around both, so it's clear where one block ends and the next
/// begins.
///
/// It's drawn around the image and never on it: a QR code's error correction makes up for modules that are covered,
/// so covering any would leave less of it for a creased or stained page.
struct DataBlockNumberBorder {
    /// How far the image is inset from each side of the block, to make room for the number.
    ///
    /// The outline and the number take the outer part. What's left is blank, and with the image's own margin it's wider
    /// than the 4 modules a QR code needs around it.
    static let inset: CGFloat = 7.5

    /// The blank space between the outline and the number.
    private static let padding: CGFloat = 1.6
    private static let outlineWidth: CGFloat = 0.4
    private static let fontSize: CGFloat = 4.5
    /// The least space between two of the numbers along a side, unless that leaves fewer than `minimumCount`.
    private static let minimumSpacing: CGFloat = 6
    /// The least times the number is on each side.
    private static let minimumCount = 5

    let number: Int

    var text: String {
        "#\(number)"
    }

    /// Draws the outline of `rect`, and the number along each side of it, reading clockwise around the image, but for
    /// the bottom, which is the same way up as the top.
    func draw(in context: CGContext, rect: CGRect) {
        drawOutline(in: context, rect: rect)
        let font = PlatformFont.monospacedDigitSystemFont(ofSize: Self.fontSize, weight: .semibold)
        let label = NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: PlatformColor.gray],
        )
        let length = rect.width - Self.inset * 2
        let sides: [(center: CGPoint, angle: CGFloat)] = [
            (CGPoint(x: rect.midX, y: rect.minY), 0),
            (CGPoint(x: rect.maxX, y: rect.midY), .pi / 2),
            (CGPoint(x: rect.minX, y: rect.midY), -.pi / 2),
        ]
        for side in sides {
            context.saveGState()
            context.translateBy(x: side.center.x, y: side.center.y)
            context.rotate(by: side.angle)
            drawRow(of: label, capTop: Self.padding, length: length, font: font)
            context.restoreGState()
        }
        context.saveGState()
        context.translateBy(x: rect.midX, y: rect.maxY)
        drawRow(of: label, capTop: -font.capHeight - Self.padding, length: length, font: font)
        context.restoreGState()
    }

    /// Draws the outline just inside `rect`.
    private func drawOutline(in context: CGContext, rect: CGRect) {
        context.saveGState()
        context.setStrokeColor(PlatformColor.lightGray.cgColor)
        context.setLineWidth(Self.outlineWidth)
        context.stroke(rect.insetBy(dx: Self.outlineWidth / 2, dy: Self.outlineWidth / 2))
        context.restoreGState()
    }

    /// Draws as many of `label` as fit, and at least `minimumCount`, spread evenly over `length`, centred on the
    /// origin. The tops of the digits are at `capTop`.
    private func drawRow(of label: NSAttributedString, capTop: CGFloat, length: CGFloat, font: PlatformFont) {
        let width = label.size().width
        let count = max(Self.minimumCount, Int((length + Self.minimumSpacing) / (width + Self.minimumSpacing)))
        // A line of text starts at its ascender, above the tops of its digits.
        let y = capTop - (font.ascender - font.capHeight)
        for index in 0 ..< count {
            let x = -length / 2 + CGFloat(index) * (length - width) / CGFloat(count - 1)
            label.draw(at: CGPoint(x: x, y: y))
        }
    }
}
