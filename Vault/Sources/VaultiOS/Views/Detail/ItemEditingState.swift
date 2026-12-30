import SwiftUI

/// Whether the item that's open in the feed's sheet is being edited, for what must never take its place.
@MainActor
@Observable
final class ItemEditingState {
    var isEditing = false
}

extension EnvironmentValues {
    @Entry var itemEditing: ItemEditingState?
}
