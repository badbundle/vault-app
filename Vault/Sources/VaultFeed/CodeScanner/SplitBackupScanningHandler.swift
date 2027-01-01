import Foundation
import FoundationExtensions
import VaultBackup

/// Scans any two of the three sheets of a Split Backup, which give the backup password.
@Observable
public final class SplitBackupScanningHandler: CodeScanningHandler {
    /// Why the last code scanned couldn't be used.
    public enum Problem: Equatable, Sendable {
        /// It isn't a Split Backup sheet's.
        case notASheet
        /// It's a sheet's, but was misread or changed.
        case damaged
        /// It was made by a newer version of Vault.
        case newerVersion
        /// It's from another set than the first sheet.
        case anotherSet
        /// It's from the same set as the first sheet, but the two don't open together: one of them isn't what Vault
        /// printed.
        case doesNotOpen

        /// What to tell the user.
        public var explanation: String {
            switch self {
            case .notASheet: "That isn't a Split Backup sheet."
            case .damaged: "That sheet can't be read. Try the other QR code on it, or another sheet."
            case .newerVersion: "That sheet was made by a newer version of Vault. Update Vault to use it."
            case .anotherSet: "That sheet is from a different set. The codes printed on them have to match."
            case .doesNotOpen: "Those sheets don't open together. Scan the third sheet, or start again."
            }
        }
    }

    /// The sheets of one set that have been scanned: one, unless what's on one of them isn't what Vault printed.
    private var scanned = [SplitBackupSheet]()
    /// More than a set has, so a bad copy of a sheet doesn't get in the way of two good ones.
    private static let maximumScannedCount = 8
    /// Why the last code scanned couldn't be used, until another can.
    public private(set) var problem: Problem?

    public init() {}

    /// The number of the sheet that's been scanned, once one has.
    public var scannedSheetNumber: Int? {
        scanned.first.map { Int($0.number.rawValue) }
    }

    /// The set the scanned sheet is from.
    public var setCode: String? {
        scanned.first?.setCode
    }

    public var hasPartialState: Bool {
        scanned.isNotEmpty
    }

    public func decode(data: String) -> CodeScanningResult<SplitBackupContents> {
        let sheet: SplitBackupSheet
        do {
            sheet = try SplitBackupSheet(code: data)
        } catch {
            problem = switch error {
            case .notASheet: .notASheet
            case .damaged: .damaged
            case .newerVersion: .newerVersion
            }
            return .continueScanning(.invalidCode)
        }
        guard let first = scanned.first else {
            scanned = [sheet]
            problem = nil
            return .continueScanning(.success)
        }
        guard !scanned.contains(sheet) else {
            // Still in front of the camera, or the other of the two codes on it.
            return .continueScanning(.ignore)
        }
        guard sheet.isFromTheSameSet(as: first) else {
            problem = .anotherSet
            return .continueScanning(.invalidCode)
        }
        // With any of the others: if one of them has been swapped for a bad copy, two good ones still open.
        for other in scanned {
            if let contents = try? SplitBackup.contents(of: other, sheet) {
                problem = nil
                return .endScanning(.dataRetrieved(contents))
            }
        }
        if scanned.count < Self.maximumScannedCount {
            scanned.append(sheet)
        }
        problem = .doesNotOpen
        return .continueScanning(.invalidCode)
    }

    /// Forgets the sheet that's been scanned, to start again with another set.
    public func startAgain() {
        scanned = []
        problem = nil
    }

    public func makeSimulatedHandler() -> some SimulatedCodeScanningHandler<SplitBackupContents> {
        SimulatedSplitBackupScanningHandler()
    }
}

final class SimulatedSplitBackupScanningHandler: SimulatedCodeScanningHandler {
    func decodeSimulated() -> CodeScanningResult<SplitBackupContents> {
        .endScanning(.dataRetrieved(SplitBackupContents(password: "password", note: "This is an example note.")))
    }
}
