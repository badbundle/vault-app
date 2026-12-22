import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The position that a header label can be rendered in.
enum PDFLabelHeaderPosition {
    case left, right

    var textAlignment: NSTextAlignment {
        switch self {
        case .left: .left
        case .right: .right
        }
    }

    /// Where a label `width` wide starts, in a header `headerWidth` wide.
    func xPosition(width: CGFloat, headerWidth: CGFloat, margins: PlatformEdgeInsets) -> CGFloat {
        switch self {
        case .left: margins.left
        case .right: margins.left + headerWidth - width
        }
    }
}
