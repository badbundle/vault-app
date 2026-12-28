import StoreKit
import SwiftUI

extension EnvironmentValues {
    /// Whether Vault may ask for a rating. `nil` never asks, as in previews, tests and the extensions.
    @Entry public var ratingRequestPolicy: RatingRequestPolicy?
}

extension View {
    /// Asks for a rating with Apple's prompt, a while after `isReached` becomes true, if the policy allows it.
    ///
    /// For the end of something that went well, such as saving a backup. Leaving the screen, or `isReached` becoming
    /// false, before then asks nothing.
    ///
    /// - Parameters:
    ///   - moment: What went well.
    ///   - isReached: Whether it has.
    public func asksForRating(after moment: RatingMoment, when isReached: Bool) -> some View {
        modifier(RatingRequestModifier(moment: moment, isReached: isReached))
    }
}

private struct RatingRequestModifier: ViewModifier {
    let moment: RatingMoment
    let isReached: Bool
    @Environment(\.requestReview) private var requestReview
    @Environment(\.ratingRequestPolicy) private var policy

    /// Long enough to read what the screen says first.
    private static let delay: Duration = .seconds(2)

    func body(content: Content) -> some View {
        content.task(id: isReached) {
            guard isReached, policy != nil else { return }
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled, let policy, policy.shouldAsk(after: moment) else { return }
            requestReview()
        }
    }
}
