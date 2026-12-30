import Foundation
import SwiftUI
import TestHelpers
import Testing
import VaultCore
@testable import VaultFeed
@testable import VaultiOS

@MainActor
struct GoogleAuthenticatorImportViewSnapshotTests {
    /// Before the first code: how to export from Google Authenticator, and what to do with any screenshots.
    @Test
    func scanning() async {
        await snapshotScenarios(height: 1100) { makeViewModel() }
    }

    /// Two of an export's three codes scanned.
    @Test
    func scanningPartOfAnExport() async {
        await snapshotScenarios(dynamicTypeSizes: [.medium], height: 1200) {
            let viewModel = makeViewModel()
            // Parts 1 and 3 of 3, with no accounts in them.
            await viewModel.read(qrCodes: [
                "otpauth-migration://offline?data=GAMoAQ",
                "otpauth-migration://offline?data=GAMgAigB",
            ])
            return viewModel
        }
    }

    /// Everything's chosen but the code the feed already has. Those Vault can't add are listed, with the reason.
    @Test
    func reviewing() async {
        await snapshotScenarios(dynamicTypeSizes: [.xSmall, .medium, .xxLarge, .accessibility3], height: 1400) {
            let store = VaultStoreStub()
            store.retrieveHandler = { _ in
                .init(items: [VaultItem(metadata: uniqueMetadata(), item: .otpCode(code("GitHub", "ada@example.com")))])
            }
            let viewModel = makeViewModel(dataModel: anyVaultDataModel(vaultStore: store))
            await viewModel.showReview(of: export)
            return viewModel
        }
    }

    @Test
    func reviewingAfterAFailedSave() async {
        await snapshotScenarios(dynamicTypeSizes: [.medium], height: 1400) {
            let editor = OTPCodeDetailEditorMock()
            editor.createCodesHandler = { _ in throw TestError() }
            let viewModel = makeViewModel(editor: editor)
            await viewModel.showReview(of: export)
            await viewModel.review?.addSelectedAccounts()
            return viewModel
        }
    }

    @Test
    func reviewingAnEmptyExport() async {
        await snapshotScenarios(dynamicTypeSizes: [.medium]) {
            let viewModel = makeViewModel()
            await viewModel.showReview(of: GoogleAuthenticatorExport(codes: []))
            return viewModel
        }
    }
}

// MARK: - Helpers

extension GoogleAuthenticatorImportViewSnapshotTests {
    private var export: GoogleAuthenticatorExport {
        GoogleAuthenticatorExport(
            codes: [
                code("GitHub", "ada@example.com"),
                code("Example Bank", "a.very.long.account.name.that.wraps@example.com"),
                code("", "grace@example.com"),
                code("", ""),
            ],
            unsupportedAccounts: [
                .init(issuer: "Old Site", accountName: "ada", reason: .algorithm),
                .init(issuer: "", accountName: "grace", reason: .noKey),
            ],
        )
    }

    private func code(_ issuer: String, _ accountName: String) -> OTPAuthCode {
        OTPAuthCode(
            type: .totp(),
            data: .init(
                secret: .init(data: Data("\(issuer)\(accountName)".utf8), format: .base32),
                accountName: accountName,
                issuer: issuer,
            ),
        )
    }

    private func makeViewModel(
        dataModel: VaultDataModel? = nil,
        editor: any OTPCodeDetailEditor = OTPCodeDetailEditorMock(),
    ) -> GoogleAuthenticatorImportViewModel {
        GoogleAuthenticatorImportViewModel(
            dataModel: dataModel ?? anyVaultDataModel(),
            editor: editor,
            defaults: NewItemDefaults(),
        )
    }

    private func snapshotScenarios(
        dynamicTypeSizes: [DynamicTypeSize] = [.xSmall, .medium, .xxLarge],
        height: CGFloat = 1000,
        testName: String = #function,
        makeViewModel: () async -> GoogleAuthenticatorImportViewModel,
    ) async {
        for colorScheme in [ColorScheme.light, .dark] {
            for dynamicTypeSize in dynamicTypeSizes {
                let viewModel = await makeViewModel()
                // In a navigation stack, for the title and buttons.
                let view = NavigationStack {
                    GoogleAuthenticatorImportView(
                        viewModel: viewModel,
                        intervalTimer: IntervalTimerMock(),
                        didImport: {},
                    )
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
