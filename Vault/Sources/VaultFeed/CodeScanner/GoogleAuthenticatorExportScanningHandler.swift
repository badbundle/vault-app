import Foundation
import VaultCore

/// Scans the QR codes of an export from Google Authenticator, in any order, until it has them all.
///
/// A code that's been scanned already is ignored. One from another export is refused, as the two would be mixed up.
@Observable
public final class GoogleAuthenticatorExportScanningHandler: CodeScanningHandler {
    public struct Progress: Equatable, Sendable {
        public var total: Int
        public var scannedIndexes: Set<Int>

        public var remainingIndexes: Set<Int> {
            Set(0 ..< total).subtracting(scannedIndexes)
        }
    }

    private var parts = [Int: GoogleAuthenticatorExportPart]()
    /// Whether the last code scanned was refused for being from another export, until another is scanned.
    public private(set) var isFromAnotherExport = false

    /// - Parameter firstPart: One that's been scanned already, somewhere a single code was expected.
    public init(firstPart: GoogleAuthenticatorExportPart? = nil) {
        if let firstPart {
            parts[firstPart.index] = firstPart
        }
    }

    /// How much of the export has been scanned, or `nil` before the first code.
    public var progress: Progress? {
        guard let part = parts.values.first else { return nil }
        return Progress(total: part.count, scannedIndexes: Set(parts.keys))
    }

    /// The whole export, once every code has been scanned.
    public var export: GoogleAuthenticatorExport? {
        guard let progress, progress.remainingIndexes.isEmpty else { return nil }
        return GoogleAuthenticatorExport(parts: parts.values.sorted { $0.index < $1.index })
    }

    public var hasPartialState: Bool {
        parts.isNotEmpty
    }

    public func decode(data: String) -> CodeScanningResult<GoogleAuthenticatorExport> {
        guard let part = try? GoogleAuthenticatorExportDecoder().decode(data) else {
            isFromAnotherExport = false
            return .continueScanning(.invalidCode)
        }
        if let first = parts.values.first {
            guard part.exportID == first.exportID, part.count == first.count else {
                isFromAnotherExport = true
                return .continueScanning(.invalidCode)
            }
        }
        isFromAnotherExport = false
        guard parts[part.index] == nil else {
            return .continueScanning(.ignore)
        }
        parts[part.index] = part
        if let export {
            return .endScanning(.dataRetrieved(export))
        } else {
            return .continueScanning(.success)
        }
    }

    public func makeSimulatedHandler() -> some SimulatedCodeScanningHandler<GoogleAuthenticatorExport> {
        SimulatedGoogleAuthenticatorExportScanningHandler()
    }
}

/// The accounts in an export from Google Authenticator, from all of its QR codes.
public struct GoogleAuthenticatorExport: Equatable, Hashable, Sendable {
    /// In the order Google Authenticator has them, each once.
    public var codes: [OTPAuthCode]
    /// The accounts Vault can't make codes for.
    public var unsupportedAccounts: [GoogleAuthenticatorExportPart.UnsupportedAccount]

    public init(
        codes: [OTPAuthCode],
        unsupportedAccounts: [GoogleAuthenticatorExportPart.UnsupportedAccount] = [],
    ) {
        self.codes = codes
        self.unsupportedAccounts = unsupportedAccounts
    }

    init(parts: [GoogleAuthenticatorExportPart]) {
        var seen = Set<OTPAuthCode>()
        codes = parts.flatMap(\.codes).filter { seen.insert($0).inserted }
        unsupportedAccounts = parts.flatMap(\.unsupportedAccounts)
    }
}

final class SimulatedGoogleAuthenticatorExportScanningHandler: SimulatedCodeScanningHandler {
    func decodeSimulated() -> CodeScanningResult<GoogleAuthenticatorExport> {
        .endScanning(.dataRetrieved(GoogleAuthenticatorExport(codes: ["ada", "grace"].map { name in
            OTPAuthCode(
                type: .totp(),
                data: .init(
                    secret: .init(data: Data(name.utf8), format: .base32),
                    accountName: "\(name)@example.com",
                    issuer: "Example",
                ),
            )
        })))
    }
}
