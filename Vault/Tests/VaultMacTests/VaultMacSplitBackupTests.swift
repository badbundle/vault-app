import AppKit
import Foundation
import FoundationExtensions
import ImageTools
import PDFKit
import struct SnapshotTesting.Snapshotting
import SwiftUI
import TestHelpers
import Testing
import VaultCore
import VaultKeygen
@testable import VaultBackup
@testable import VaultFeed
@testable import VaultMac

@MainActor
struct VaultMacSplitBackupTests {
    @Test(arguments: MacAppearance.allCases)
    func page(appearance: MacAppearance) async throws {
        let viewModel = try Self.viewModel()
        await viewModel.onAppear()

        assertSnapshot(of: Self.page(viewModel), as: Self.window(appearance), named: appearance.rawValue)
    }

    @Test(arguments: MacAppearance.allCases)
    func pageWithoutABackupPassword(appearance: MacAppearance) throws {
        let view = try Self.page(Self.viewModel(), hasBackupPassword: false)

        assertSnapshot(of: view, as: Self.window(appearance), named: appearance.rawValue)
    }

    @Test(arguments: MacAppearance.allCases)
    func pageWrongPassword(appearance: MacAppearance) async throws {
        let viewModel = try Self.viewModel()
        await viewModel.onAppear()
        viewModel.enteredPassword = "not my password"
        await viewModel.makeSheets()
        #expect(viewModel.error?.userTitle == "That isn't your backup password")

        assertSnapshot(of: Self.page(viewModel), as: Self.window(appearance), named: appearance.rawValue)
    }

    /// The sheets, one of them saved.
    @Test(arguments: MacAppearance.allCases)
    func sheets(appearance: MacAppearance) throws {
        let sheets = try SplitBackupSheetsViewModel(
            sheets: SplitBackup.split(Self.contents, randomness: Self.randomness),
            createdDate: Date(timeIntervalSince1970: 100),
            paperSize: .a4,
            files: Self.files,
        )
        sheets.didSave(sheetID: 1)

        assertSnapshot(
            of: VaultMacSplitBackupSheets(viewModel: sheets, saver: VaultMacSplitBackupSaver()),
            as: Self.window(appearance),
            named: appearance.rawValue,
        )
    }

    /// Choosing the two sheets, with one of them read.
    @Test(arguments: MacAppearance.allCases)
    func reader(appearance: MacAppearance) throws {
        let handler = SplitBackupScanningHandler()
        _ = try handler.decode(data: SplitBackup.split(Self.contents, randomness: Self.randomness)[1].code)
        let view = VaultMacSplitBackupReader(handler: handler, didRead: { _ in }, cancel: {})

        assertSnapshot(
            of: view,
            as: .macWindow(width: 440, height: 300, appearance: appearance.name),
            named: appearance.rawValue,
        )
    }

    // MARK: - Saving

    /// What's saved is the one sheet, and cancelling the panel isn't saving it.
    @Test
    func saver_save_writesTheSheet() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let sheet = try #require(SplitBackup.split(Self.contents).first)
        let pdf = try SplitBackupPDFGenerator(
            size: BackupCreatePDFViewModel.Size.a4.documentSize,
            applicationName: "Vault",
        ).makePDF(sheet: sheet, created: Date(timeIntervalSince1970: 100))

        let cancelled = VaultMacSplitBackupSaver(chooseDestination: { _ in nil })
        #expect(try cancelled.save(pdf, named: "sheet.pdf") == false)
        #expect(!FileManager.default.fileExists(atPath: url.path))

        let saver = VaultMacSplitBackupSaver(chooseDestination: { name in
            #expect(name == "sheet.pdf")
            return url
        })
        #expect(try saver.save(pdf, named: "sheet.pdf"))
        #expect(try Set(QRCodeReader.codes(in: Data(contentsOf: url))) == [sheet.code])
    }

    @Test
    func saver_save_whereItCantWrite_throws() {
        let saver = VaultMacSplitBackupSaver(chooseDestination: { _ in
            URL(filePath: "/nowhere-\(UUID().uuidString)/sheet.pdf")
        })

        #expect(throws: (any Error).self) { try saver.save(PDFDocument(), named: "sheet.pdf") }
    }

    // MARK: - Helpers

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

    private static let files = SplitBackupTemporaryFiles(fileManager: .default, directory: .temporaryDirectory)

    private static func window<Content: View>(_ appearance: MacAppearance) -> Snapshotting<Content, NSImage> {
        .macWindow(width: 560, height: 620, appearance: appearance.name)
    }

    private static func page(
        _ viewModel: SplitBackupCreateViewModel,
        hasBackupPassword: Bool = true,
    ) -> VaultMacSplitBackupPage {
        VaultMacSplitBackupPage(viewModel: viewModel, hasBackupPassword: hasBackupPassword, setUpPassword: {})
    }

    private static func viewModel() throws -> SplitBackupCreateViewModel {
        let key = try VaultKeyDeriver.testing.createEncryptionKey(password: "my password")
        let store = BackupPasswordStoreMock()
        store.fetchPasswordHandler = { key }
        let (dataModel, _) = try MacTestVault.make(backupPasswordStore: store)
        return SplitBackupCreateViewModel(
            dataModel: dataModel,
            authenticationService: DeviceAuthenticationService(policy: DeviceAuthenticationPolicyAlwaysAllow()),
            keyDeriverFactory: VaultKeyDeriverFactoryTesting(),
            clock: EpochClockMock(currentTime: 100),
            paperSize: .a4,
            files: files,
            derivations: BackupKeyDerivations(),
        )
    }
}
