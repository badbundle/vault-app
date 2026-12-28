import Foundation
import SwiftUI

extension EnvironmentValues {
    /// Told when the page of an existing item shows what's in it, rather than that it's locked.
    ///
    /// The feed sets it, to know that the user got what they opened the item for. Without it, nothing is told.
    @Entry var itemShown: ItemShownAction?
}

/// Hears that an item's page has shown what's in the item.
struct ItemShownAction: Equatable, Sendable {
    /// Identifies who hears it, so the environment only changes when that does, not every time the closure is made
    /// again.
    var id: UUID
    var action: @MainActor () -> Void

    @MainActor
    func callAsFunction() {
        action()
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}
