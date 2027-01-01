import AuthenticationServices
import Foundation
import SwiftUI
import TestHelpers
import Testing
@testable import VaultFeed
@testable import VaultiOS

@MainActor
struct CredentialExchangeImportViewSnapshotTests {
    /// Codes to choose from, one Vault can't add, and what was left out.
    @Test
    func choosingCodes() async {
        await snapshotScenarios(dynamicTypeSizes: [.xSmall, .medium, .xxLarge, .accessibility3], height: 1400) {
            .testing(items: [
                .testing(title: "GitHub", credentials: [.testLogin(userName: "ada@example.com"), .testCode()]),
                .testing(title: "Example Bank", credentials: [.testLogin(userName: "grace"), .testCode()]),
                .testing(title: "Old Site", credentials: [.testLogin(userName: "ada"), .testCode(digits: 0)]),
            ])
        }
    }

    @Test
    func noCodes() async {
        await snapshotScenarios {
            .testing(items: [.testing(title: "GitHub", credentials: [.testLogin(userName: "ada@example.com")])])
        }
    }

    @Test
    func nothingArrived() async {
        await snapshotScenarios { throw TestError() }
    }

    private func snapshotScenarios(
        dynamicTypeSizes: [DynamicTypeSize] = [.medium],
        height: CGFloat = 1000,
        testName: String = #function,
        data: @escaping @MainActor () throws -> ASExportedCredentialData,
    ) async {
        for colorScheme in [ColorScheme.light, .dark] {
            for dynamicTypeSize in dynamicTypeSizes {
                let viewModel = CredentialExchangeImportViewModel(
                    token: UUID(),
                    dataModel: anyVaultDataModel(),
                    editor: OTPCodeDetailEditorMock(),
                    defaults: NewItemDefaults(),
                    importCredentials: { _ in try data() },
                )
                await viewModel.onAppear()
                // In a navigation stack, for the title and buttons.
                let view = NavigationStack {
                    CredentialExchangeImportView(viewModel: viewModel)
                }
                .dynamicTypeSize(dynamicTypeSize)
                .framedForTest(height: height)

                assertSnapshot(
                    of: view,
                    colorScheme: colorScheme,
                    named: "\(colorScheme)_\(dynamicTypeSize)",
                    testName: testName,
                )
            }
        }
    }
}
