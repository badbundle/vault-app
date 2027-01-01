import Foundation
import ImageTools
import PDFKit
import VaultExport

/// Lays out each sheet of a Split Backup on a page of its own, in a PDF of its own: a file with two of them would open
/// a
/// backup by itself.
public struct SplitBackupPDFGenerator {
    public var size: any PDFDocumentSize
    public var applicationName: String

    public init(size: any PDFDocumentSize, applicationName: String) {
        self.size = size
        self.applicationName = applicationName
    }

    public func makePDF(sheet: SplitBackupSheet, created: Date) throws -> PDFDocument {
        let renderer = PDFDataBlockDocumentRenderer(
            documentSize: size,
            rendererFactory: PDFDocumentPageRendererFactory(
                size: size,
                applicationName: applicationName,
                authorName: applicationName,
                documentTitle: localized(key: "Split Backup, sheet \(Int(sheet.number.rawValue)) of 3"),
            ),
            imageRenderer: QRCodeImageRenderer(),
            // Two across, so each is as large as the page has room for.
            blockLayout: { VerticalTilingDataBlockLayout(bounds: $0, tilesPerRow: 2, spacing: 24) },
        )
        return try renderer
            .render(document: SplitBackupDataBlockGenerator(sheet: sheet, created: created).makeDocument())
    }
}

/// What's on a sheet.
struct SplitBackupDataBlockGenerator {
    var sheet: SplitBackupSheet
    var created: Date

    func makeDocument() -> DataBlockDocument {
        let number = Int(sheet.number.rawValue)
        // The same code twice, in case part of the page is damaged.
        let code = Data(sheet.code.utf8)
        // Text is a little taller on the Mac than on iPhone, and it all has to fit on one page of US Letter there too.
        return DataBlockDocument(
            headerGenerator: SplitBackupHeaderGenerator(created: created, setCode: sheet.setCode),
            content: [
                .title(label(localized(key: "Split Backup, sheet \(number) of 3"), size: 24, weight: .heavy, top: 0)),
                .title(label(localized(key: "Set \(sheet.setCode)"), size: 14, weight: .semibold, isGray: true)),
                .title(label(
                    localized(key: "Any two of the three sheets open a Vault backup, in place of typing its password."),
                    size: 14,
                    weight: .semibold,
                    top: 8,
                )),
                .title(label(localized(key: "This sheet isn't a backup, and does nothing on its own."), size: 12)),
                .title(label(localized(key: "To open a backup"), size: 12, weight: .bold, top: 8)),
                .title(label(
                    localized(
                        key: "1. Get another sheet of set \(sheet.setCode), and a Vault backup, printed or as a PDF.",
                    ),
                    size: 11,
                )),
                .title(label(
                    localized(key: "2. In Vault, choose Backups, then Restore, and open the backup."),
                    size: 11,
                )),
                .title(label(
                    localized(key: "3. When it asks for the password, choose Use Split Backup and scan both sheets."),
                    size: 11,
                )),
                .title(label(localized(key: "Keep it safe"), size: 12, weight: .bold, top: 8)),
                .title(label(
                    localized(
                        key: "Keep each sheet in a different place. Anyone with two of them can read the backup password, and the private note if there is one.",
                    ),
                    size: 11,
                )),
                .title(label(
                    localized(
                        key: "Recovery phrases, private keys and notes with a password of their own stay locked after a backup is opened. They need those passwords too.",
                    ),
                    size: 11,
                )),
                .title(label(
                    localized(
                        key: "These sheets open backups made with the backup password that was set when they were made, and no others.",
                    ),
                    size: 11,
                )),
                .title(label(
                    localized(key: "Both QR codes are the same. Scan either one."),
                    size: 10,
                    isGray: true,
                    top: 8,
                )),
                // For someone with two sheets and no Vault, however long from now.
                .title(label(
                    localized(
                        key: "Split Backup format \(Int(SplitBackupSheet.version)). To read the password without Vault, see docs/split-backup.md at github.com/badbundle/vault-app",
                    ),
                    size: 10,
                    isGray: true,
                    bottom: 8,
                )),
                .dataBlock([code, code]),
            ],
        )
    }

    private func label(
        _ text: String,
        size: CGFloat,
        weight: PlatformFont.Weight = .regular,
        isGray: Bool = false,
        top: CGFloat = 4,
        bottom: CGFloat = 0,
    ) -> DataBlockLabel {
        DataBlockLabel(
            text: text,
            font: .systemFont(ofSize: size, weight: weight),
            textColor: isGray ? .gray : .black,
            padding: .init(top: top, left: 0, bottom: bottom, right: 0),
        )
    }
}

private struct SplitBackupHeaderGenerator: DataBlockHeaderGenerator {
    var created: Date
    var setCode: String

    func makeHeader(pageNumber _: Int) -> DataBlockHeader? {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .none
        return DataBlockHeader(
            left: localized(key: "Created \(formatter.string(from: created))"),
            right: localized(key: "Set \(setCode)"),
        )
    }
}
