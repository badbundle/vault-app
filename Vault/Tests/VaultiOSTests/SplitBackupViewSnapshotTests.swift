import CryptoEngine
import Foundation
import FoundationExtensions
import SwiftUI
import TestHelpers
import Testing
import VaultKeygen
@testable import VaultBackup
@testable import VaultFeed
@testable import VaultiOS

/// Making a Split Backup, and scanning one.
@MainActor
struct SplitBackupViewSnapshotTests {
    @Test
    func layout() async {
        await snapshotScenarios {
            let viewModel = makeViewModel()
            await viewModel.onAppear()
            return SplitBackupView(viewModel: viewModel)
        }
    }

    /// Before Face ID, nothing asks for the password.
    @Test
    func layoutLocked() async {
        await snapshotScenarios {
            SplitBackupView(viewModel: makeViewModel(policy: .alwaysDeny))
        }
    }

    @Test
    func layoutWrongPassword() async {
        await snapshotScenarios {
            let viewModel = makeViewModel()
            await viewModel.onAppear()
            viewModel.enteredPassword = "not my password"
            viewModel.note = "The recovery phrase's password is in the blue notebook."
            await viewModel.makeSheets()
            #expect(viewModel.error != nil)
            return SplitBackupView(viewModel: viewModel)
        }
    }

    @Test
    func layoutNoteTooLong() async {
        await snapshotScenarios {
            let viewModel = makeViewModel()
            await viewModel.onAppear()
            viewModel.enteredPassword = "my password"
            viewModel.note = String(repeating: "Too long. ", count: 31)
            return SplitBackupView(viewModel: viewModel)
        }
    }

    /// The sheets, one of them saved.
    @Test
    func layoutSheets() async {
        await snapshotScenarios {
            let sheets = try makeSheets()
            sheets.didSave(sheetID: 1)
            return NavigationStack { Form { SplitBackupSheetsSections(viewModel: sheets) } }
        }
    }

    @Test
    func layoutSheetsAllSaved() async {
        await snapshotScenarios {
            let sheets = try makeSheets()
            for sheet in sheets.sheets {
                sheets.didSave(sheetID: sheet.id)
            }
            return NavigationStack { Form { SplitBackupSheetsSections(viewModel: sheets) } }
        }
    }

    // MARK: - Scanning

    @Test
    func scanner() async {
        await snapshotScenarios {
            makeScanner(handler: SplitBackupScanningHandler())
        }
    }

    @Test
    func scannerOneSheetScanned() async {
        await snapshotScenarios {
            let handler = SplitBackupScanningHandler()
            _ = try handler.decode(data: SplitBackup.split(Self.contents, randomness: Self.randomness)[1].code)
            return makeScanner(handler: handler)
        }
    }

    @Test
    func scannerSheetOfAnotherSet() async {
        await snapshotScenarios {
            let handler = SplitBackupScanningHandler()
            _ = try handler.decode(data: SplitBackup.split(Self.contents, randomness: Self.randomness)[0].code)
            _ = try handler.decode(data: SplitBackup.split(Self.contents)[1].code)
            return makeScanner(handler: handler)
        }
    }
}

// MARK: - Helpers

extension SplitBackupViewSnapshotTests {
    private static let contents = SplitBackupContents(password: "password", note: "In the safe.")

    /// So the set's code is the same every time.
    private static let randomness = SplitBackup.Randomness(
        setID: Data(0x51 ..< 0x61),
        secret: Data(16 ..< 48),
        a12: Data(48 ..< 80),
        a13: Data(80 ..< 112),
        a23: Data(112 ..< 144),
        nonce: Data(144 ..< 156),
    )

    private func makeViewModel(policy: some DeviceAuthenticationPolicy = .alwaysAllow) -> SplitBackupCreateViewModel {
        let store = BackupPasswordStoreMock()
        store.fetchPasswordHandler = { try VaultKeyDeriver.testing.createEncryptionKey(password: "my password") }
        return SplitBackupCreateViewModel(
            dataModel: anyVaultDataModel(backupPasswordStore: store),
            authenticationService: DeviceAuthenticationService(policy: policy),
            keyDeriverFactory: VaultKeyDeriverFactoryTesting(),
            clock: EpochClockMock(currentTime: 100),
            paperSize: .a4,
            files: Self.files,
            derivations: BackupKeyDerivations(),
        )
    }

    private func makeSheets() throws -> SplitBackupSheetsViewModel {
        try SplitBackupSheetsViewModel(
            sheets: SplitBackup.split(Self.contents, randomness: Self.randomness),
            createdDate: Date(timeIntervalSince1970: 100),
            paperSize: .a4,
            files: Self.files,
        )
    }

    private static let files = SplitBackupTemporaryFiles(fileManager: .default, directory: .temporaryDirectory)

    private func makeScanner(handler: SplitBackupScanningHandler) -> some View {
        NavigationStack {
            SplitBackupScannerView(intervalTimer: IntervalTimerMock(), handler: handler) { _ in }
        }
    }

    /// Snapshots a fresh view in each appearance, at the smallest, default and a large text size.
    private func snapshotScenarios(
        testName: String = #function,
        makeView: () async throws -> some View,
    ) async {
        for colorScheme in [ColorScheme.light, .dark] {
            for dynamicTypeSize in [DynamicTypeSize.xSmall, .medium, .xxLarge] {
                do {
                    let snapshottingView = try await makeView()
                        .dynamicTypeSize(dynamicTypeSize)
                        .framedForTest()

                    assertSnapshot(
                        of: snapshottingView,
                        colorScheme: colorScheme,
                        named: "\(colorScheme)_\(dynamicTypeSize)",
                        testName: testName,
                    )
                } catch {
                    Issue.record(error)
                }
            }
        }
    }
}
