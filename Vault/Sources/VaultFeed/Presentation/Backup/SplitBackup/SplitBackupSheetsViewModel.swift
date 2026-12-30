import Foundation
import PDFKit
import VaultBackup

/// The three sheets of a new Split Backup, to print or save one at a time.
///
/// Each is a PDF of its own, and there's no way to save them together: a file with two of them would open a backup by
/// itself. They're in memory only, so once the page closes they can't be printed again, though a new set can be made.
@MainActor
@Observable
public final class SplitBackupSheetsViewModel {
    public struct Sheet: Identifiable, Equatable {
        /// 1, 2 or 3.
        public let id: Int
        /// Whether the user has finished printing, saving or sending it at least once.
        public internal(set) var isSaved = false
    }

    /// A sheet's file, while the share sheet has it.
    public struct SharedFile: Equatable {
        public let sheetID: Int
        public let url: URL
    }

    public private(set) var sheets: [Sheet]
    /// The code printed on all three.
    public let setCode: String
    public let createdDate: Date
    public private(set) var fileBeingShared: SharedFile?
    public private(set) var shareError: PresentationError?

    private let splitSheets: [SplitBackupSheet]
    private let paperSize: BackupCreatePDFViewModel.Size
    private let files: SplitBackupTemporaryFiles

    init(
        sheets: [SplitBackupSheet],
        createdDate: Date,
        paperSize: BackupCreatePDFViewModel.Size,
        files: SplitBackupTemporaryFiles,
    ) {
        splitSheets = sheets
        self.sheets = sheets.map { Sheet(id: Int($0.number.rawValue)) }
        setCode = sheets.first?.setCode ?? ""
        self.createdDate = createdDate
        self.paperSize = paperSize
        self.files = files
    }

    public var savedCount: Int {
        sheets.count(where: \.isSaved)
    }

    /// Two are enough to open a backup, but with only two made, losing either loses both.
    public var areAllSaved: Bool {
        savedCount == sheets.count
    }

    /// The sheet's PDF, one page long.
    public func makePDF(sheetID: Int) throws -> PDFDocument {
        guard let sheet = splitSheets.first(where: { Int($0.number.rawValue) == sheetID }) else {
            throw SplitBackupCreateError.cannotMakeSheets
        }
        return try SplitBackupPDFGenerator(size: paperSize.documentSize, applicationName: "Vault")
            .makePDF(sheet: sheet, created: createdDate)
    }

    /// Writes the sheet's file for the share sheet.
    public func share(sheetID: Int) {
        guard fileBeingShared == nil else { return }
        do {
            let url = try files.write(makePDF(sheetID: sheetID), named: fileName(sheetID: sheetID))
            fileBeingShared = SharedFile(sheetID: sheetID, url: url)
            shareError = nil
        } catch {
            shareError = PresentationError(
                userTitle: "Can't save the sheet",
                userDescription: "Unable to get the sheet ready to save. Please try again.",
                debugDescription: error.localizedDescription,
            )
        }
    }

    /// Deletes the sheet's file, whether or not it was saved.
    ///
    /// - Parameter completed: Whether the user finished an action, such as printing or saving to Files, rather than
    ///   closing the share sheet without doing anything.
    public func shareSheetFinished(completed: Bool) {
        guard let shared = fileBeingShared else { return }
        files.delete(shared.url)
        fileBeingShared = nil
        if completed {
            didSave(sheetID: shared.sheetID)
        }
    }

    /// The sheet was printed or saved some other way than from the share sheet, as on the Mac.
    public func didSave(sheetID: Int) {
        guard let index = sheets.firstIndex(where: { $0.id == sheetID }) else { return }
        sheets[index].isSaved = true
    }

    /// It has the set's code, and doesn't say what the sheet opens.
    public func fileName(sheetID: Int) -> String {
        "\(SplitBackupTemporaryFiles.namePrefix)\(setCode)-sheet-\(sheetID).pdf"
    }
}

/// The temporary files a Split Backup's sheets are shared from. As with a PDF backup's (`BackupPDFTemporaryFiles`),
/// each
/// exists only while the share sheet has it, and any left behind is deleted the next time the Backups page opens.
public struct SplitBackupTemporaryFiles {
    static let namePrefix = "split-backup-"

    private let fileManager: FileManager
    private let directory: URL

    public init(fileManager: FileManager, directory: URL) {
        self.fileManager = fileManager
        self.directory = directory
    }

    func write(_ document: PDFDocument, named name: String) throws -> URL {
        let url = directory.appending(path: name)
        guard document.write(to: url) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    func delete(_ url: URL) {
        try? fileManager.removeItem(at: url)
    }

    /// Deletes every sheet in the directory, and nothing else.
    public func deleteAll() {
        let contents = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in contents where url.lastPathComponent.hasPrefix(Self.namePrefix) && url.pathExtension == "pdf" {
            delete(url)
        }
    }
}
