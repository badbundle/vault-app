import Foundation
import SwiftUI
import TestHelpers
import Testing
@testable import VaultCore
@testable import VaultiOS

@MainActor
struct SuggestedPasswordViewSnapshotTests {
    /// Nine letters is as long as a word gets.
    private static let longest = SuggestedPassword(
        words: ["abdominal", "crescent", "shrubbery", "unwelcome", "yesterday", "wrongness"],
    )

    @Test
    func layout() {
        for colorScheme in [ColorScheme.light, .dark] {
            for dynamicTypeSize in [DynamicTypeSize.xSmall, .medium, .xxLarge] {
                snapshot(Self.longest, colorScheme: colorScheme, dynamicTypeSize: dynamicTypeSize)
            }
        }
    }

    /// Every word stays whole at the largest text size, so there's no hyphen that isn't part of the password.
    @Test
    func layoutLargestText() {
        snapshot(Self.longest, colorScheme: .light, dynamicTypeSize: .accessibility5)
    }

    /// With no word list, it suggests nothing rather than something weaker.
    @Test
    func layoutUnavailable() {
        snapshot(nil, colorScheme: .light, dynamicTypeSize: .medium)
    }

    private func snapshot(
        _ suggestion: SuggestedPassword?,
        colorScheme: ColorScheme,
        dynamicTypeSize: DynamicTypeSize,
        testName: String = #function,
    ) {
        let view = NavigationStack {
            SuggestedPasswordView(makeSuggestion: { suggestion }, usePassword: { _ in })
        }
        .dynamicTypeSize(dynamicTypeSize)
        .framedForTest()

        assertSnapshot(
            of: view,
            colorScheme: colorScheme,
            named: "\(colorScheme)_\(dynamicTypeSize)",
            testName: testName,
        )
    }
}
