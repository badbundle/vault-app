import Foundation

/// Follows the pages of items as they open and close, to say when the user has just finished with one.
///
/// Closing a page only counts if it had shown what's in the item. One closed while it was still locked, or waiting for
/// its password, didn't go well.
public struct ItemVisit: Equatable, Sendable {
    private var hasShownItem = false
    /// The user has just closed an item that opened, and hasn't gone on to anything else.
    public private(set) var isFinished = false

    public init() {}

    /// The open page showed what's in the item.
    public mutating func didShowItem() {
        hasShownItem = true
    }

    /// The page closed.
    ///
    /// - Parameter wentWell: `false` if there's another reason not to ask, such as the item having been deleted.
    public mutating func didClose(wentWell: Bool) {
        isFinished = hasShownItem && wentWell
        hasShownItem = false
    }

    /// The user went on to something else, such as another item or another app.
    public mutating func didMoveOn() {
        isFinished = false
    }
}
