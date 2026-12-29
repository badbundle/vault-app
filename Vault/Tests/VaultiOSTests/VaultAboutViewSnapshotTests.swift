import Foundation
import TestHelpers
import Testing
import VaultSettings
@testable import VaultiOS

@MainActor
struct VaultAboutViewSnapshotTests {
    @Test
    func layout() {
        let sut = VaultAboutView(
            viewModel: .init(),
            appVersionText: "Version 2.0 (Build 100001)",
            memoryProtections: MemoryProtection.allCases,
        )
        .framedForTest(height: 1300)

        assertSnapshot(of: sut, as: .image)
    }

    @Test
    func layout_showingMemoryProtections() {
        let sut = VaultAboutView(
            viewModel: .init(),
            appVersionText: "Version 2.0 (Build 100001)",
            memoryProtections: MemoryProtection.allCases,
            isShowingMemoryProtections: true,
        )
        .framedForTest(height: 1400)

        assertSnapshot(of: sut, as: .image)
    }

    /// With no protection on, as in the simulator, there's no heading either.
    @Test
    func layout_withNoMemoryProtections() {
        let sut = VaultAboutView(
            viewModel: .init(),
            appVersionText: "Version 2.0 (Build 100001)",
            memoryProtections: [],
        )
        .framedForTest(height: 1200)

        assertSnapshot(of: sut, as: .image)
    }
}
