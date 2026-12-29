import StoreKit
import SwiftUI

extension EnvironmentValues {
    /// Whether Vault may ask for a rating. `nil` never asks, as in previews, tests and the extensions.
    @Entry public var ratingRequestPolicy: RatingRequestPolicy?
}

extension View {
    /// Asks for a rating with Apple's prompt, a while after `isReached` becomes true, if the policy allows it.
    ///
    /// For the end of something that went well, such as saving a backup or closing an item, so asking interrupts
    /// nothing. Leaving the screen, or `isReached` becoming false, before then asks nothing.
    public func asksForRating(when isReached: Bool) -> some View {
        modifier(RatingRequestModifier(isReached: isReached))
    }
}

private struct RatingRequestModifier: ViewModifier {
    let isReached: Bool
    @Environment(\.requestReview) private var requestReview
    @Environment(\.ratingRequestPolicy) private var policy

    /// Long enough to read what the screen says first.
    private static let delay: Duration = .seconds(2)

    func body(content: Content) -> some View {
        content.task(id: isReached) {
            guard isReached, policy != nil else { return }
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled, let policy, policy.shouldAsk() else { return }
            requestReview()
        }
    }
}
