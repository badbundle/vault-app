import Foundation
import VaultExport
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Helper for creating the data block document from an exported vault.
struct VaultExportDataBlockGenerator {
    private let payload: VaultExportPayload
    private let dataShardBuilder: DataShardBuilder

    init(payload: VaultExportPayload, dataShardBuilder: DataShardBuilder = DataShardBuilder()) {
        self.payload = payload
        self.dataShardBuilder = dataShardBuilder
    }

    func makeDocument(knownPageCount: Int) throws -> DataBlockDocument {
        var document = DataBlockDocument(
            headerGenerator: VaultExportDataBlockHeaderGenerator(
                dateCreated: payload.created,
                totalNumberOfPages: knownPageCount,
                sealCode: seal.code,
            ),
            content: [],
        )
        document.content.append(.figure(makeSealedTitleFigure()))
        for descriptionLabel in makeUserDescriptionLabels() {
            document.content.append(.title(descriptionLabel))
        }
        let encodedShards = try makeEncodedShardsFromVault()
        document.content.append(.title(makeQRCodeHelperLabel(totalCodes: encodedShards.count)))
        document.content.append(.dataBlock(encodedShards))
        return document
    }
}

extension VaultExportDataBlockGenerator {
    private var seal: BackupSeal {
        BackupSeal(encryptedVault: payload.encryptedVault)
    }

    /// The document's title, with the backup's seal in front of it and the seal's code under it, so a PDF and the
    /// seal Check a Backup shows can be matched.
    private func makeSealedTitleFigure() -> DataBlockFigure {
        let seal = seal
        let sealSize: CGFloat = 56
        let title = localized(key: "Sealed Vault Export")
        let subtitle = localized(key: "Seal \(seal.code)")
        return DataBlockFigure(
            name: "\(title), \(subtitle)",
            height: sealSize,
            padding: .init(top: 8, left: 0, bottom: 8, right: 0),
        ) { context, rect in
            let gap: CGFloat = 12
            let availableWidth = rect.width - sealSize - gap
            func makeTitleText(fontSize: CGFloat) -> NSAttributedString {
                NSAttributedString(
                    string: title,
                    attributes: [
                        .font: PlatformFont.systemFont(ofSize: fontSize, weight: .heavy),
                        .foregroundColor: PlatformColor.black,
                    ],
                )
            }
            var titleText = makeTitleText(fontSize: 26)
            if titleText.size().width > availableWidth {
                // Small paper, such as A5: shrink the title to stay on one line, with a little to spare.
                titleText = makeTitleText(fontSize: (26 * availableWidth / titleText.size().width * 0.98)
                    .rounded(.down))
            }
            let subtitleText = NSAttributedString(
                string: subtitle,
                attributes: [
                    .font: PlatformFont.monospacedSystemFont(ofSize: 14, weight: .semibold),
                    .foregroundColor: PlatformColor.gray,
                ],
            )
            let titleHeight = titleText.size().height
            let subtitleHeight = subtitleText.size().height
            let textWidth = min(
                max(titleText.size().width, subtitleText.size().width).rounded(.up),
                availableWidth,
            )

            // The seal and the text beside it are centred on the page together, as the text below them is.
            let sealX = rect.midX - (sealSize + gap + textWidth) / 2
            BackupSealArtwork(seal: seal).draw(
                in: context,
                rect: CGRect(x: sealX, y: rect.minY, width: sealSize, height: sealSize),
            )
            let textX = sealX + sealSize + gap
            let top = rect.minY + (sealSize - titleHeight - subtitleHeight) / 2
            titleText.draw(in: CGRect(x: textX, y: top, width: textWidth, height: titleHeight))
            subtitleText.draw(in: CGRect(x: textX, y: top + titleHeight, width: textWidth, height: subtitleHeight))
        }
    }

    private func makeUserDescriptionLabels() -> [DataBlockLabel] {
        payload.userDescription
            .split(separator: "\n")
            .compactMap { text in
                if text.isEmpty {
                    return nil
                }
                return .init(
                    text: String(text),
                    font: .systemFont(ofSize: 10),
                    padding: .zero,
                )
            }
    }

    /// How to import the backup, then what its seal is for.
    private func makeQRCodeHelperLabel(totalCodes: Int) -> DataBlockLabel {
        let importHelp = localized(
            key: "Your backup is contained within the following QR codes in an encrypted format. To import this backup, you should open the Vault app and scan every code during the import. In this export, there are \(totalCodes) QR codes.",
        )
        let sealHelp = localized(
            key: "Every copy of this backup has the same seal. When Vault checks or restores it, the seal it shows should match.",
        )
        return .init(
            text: "\(importHelp) \(sealHelp)",
            font: .systemFont(ofSize: 8),
            textColor: .gray,
            padding: .init(top: 12, left: 0, bottom: 8, right: 0),
        )
    }

    private func makeEncodedShardsFromVault() throws -> [Data] {
        let coder = EncryptedVaultCoder()
        let encodedVault = try coder.encode(vault: payload.encryptedVault)
        let shardEncoder = DataShardEncoder(dataShardBuilder: dataShardBuilder)
        return try shardEncoder.makeEncodedShards(fromData: encodedVault)
    }
}
