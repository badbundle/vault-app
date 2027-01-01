import Foundation
import FoundationExtensions
import VaultCore

/// Imports codes from Google Authenticator: scans its export's QR codes, shows what's in them, then adds the ones the
/// user keeps, all in one save.
@MainActor
@Observable
public final class GoogleAuthenticatorImportViewModel {
    public enum State: Equatable, Sendable {
        /// Some of the export's QR codes are still to be scanned.
        case scanning
        /// Choosing which accounts to add.
        case reviewing
        case saving
        /// The chosen accounts have been added.
        case done
    }

    /// An account in the export that can be added.
    public struct Account: Identifiable, Equatable, Sendable {
        /// A type of its own, not a bare number: the accounts are listed next to the ones that can't be added, and a
        /// `Form` on the Mac draws its rows in the wrong section if two lists in it share an ID.
        public struct ID: Hashable, Sendable {
            /// Its place in the export.
            public let index: Int
        }

        public let id: ID
        public let code: OTPAuthCode
        /// Whether the feed already shows a code with the same key. Never whether a hidden code has it, as that would
        /// say the hidden code is there (MANIFESTO C5).
        public let isInFeed: Bool
        public var isSelected: Bool
    }

    /// Why an image's QR codes couldn't be used.
    public enum ReadProblem: Equatable, Sendable {
        case noQRCode
        case notAnExport
        /// Its codes are from another export than the ones already read.
        case anotherExport
    }

    public private(set) var state = State.scanning
    public var accounts = [Account]()
    public private(set) var unsupportedAccounts = [GoogleAuthenticatorExportPart.UnsupportedAccount]()
    /// Whether adding the accounts failed, which leaves the vault as it was.
    public private(set) var didFailToSave = false
    public private(set) var readProblem: ReadProblem?
    public let scanningHandler: GoogleAuthenticatorExportScanningHandler

    private let dataModel: VaultDataModel
    private let editor: any OTPCodeDetailEditor
    private let defaults: NewItemDefaults

    /// - Parameters:
    ///   - firstPart: The first QR code, if it was scanned where a single code was expected.
    ///   - defaults: What each code starts with, as any new code does.
    public init(
        firstPart: GoogleAuthenticatorExportPart? = nil,
        dataModel: VaultDataModel,
        editor: any OTPCodeDetailEditor,
        defaults: NewItemDefaults,
    ) {
        scanningHandler = GoogleAuthenticatorExportScanningHandler(firstPart: firstPart)
        self.dataModel = dataModel
        self.editor = editor
        self.defaults = defaults
    }

    public var selectedCount: Int {
        accounts.count(where: \.isSelected)
    }

    public var canAdd: Bool {
        state == .reviewing && selectedCount > 0
    }

    /// Goes straight to the accounts if the first QR code was the only one.
    public func onAppear() async {
        guard state == .scanning, let export = scanningHandler.export else { return }
        await review(export)
    }

    /// Reads the QR codes found in images the user chose, in any order.
    public func read(qrCodes: [String]) async {
        guard state == .scanning else { return }
        readProblem = qrCodes.isEmpty ? .noQRCode : nil
        for qrCode in qrCodes {
            switch scanningHandler.decode(data: qrCode) {
            case .continueScanning(.invalidCode), .endScanning(.unrecoverableError):
                readProblem = scanningHandler.isFromAnotherExport ? .anotherExport : .notAnExport
            case .continueScanning(.success), .continueScanning(.ignore):
                break
            case let .endScanning(.dataRetrieved(export)):
                readProblem = nil
                await review(export)
                return
            }
        }
    }

    /// Shows the accounts in `export`. All are chosen but the ones the feed already has.
    public func review(_ export: GoogleAuthenticatorExport) async {
        guard state == .scanning else { return }
        // If they can't be read, nothing's pointed out, and the user can still choose.
        let codesInFeed = await Set(((try? dataModel.codesInFeed()) ?? []).map(CodeKey.init))
        accounts = export.codes.enumerated().map { index, code in
            let isInFeed = codesInFeed.contains(CodeKey(code))
            return Account(id: .init(index: index), code: code, isInFeed: isInFeed, isSelected: !isInFeed)
        }
        unsupportedAccounts = export.unsupportedAccounts
        state = .reviewing
    }

    /// Adds the chosen accounts in one save: all of them, or none if it fails.
    public func addSelectedAccounts() async {
        guard canAdd else { return }
        state = .saving
        didFailToSave = false
        do {
            try await editor.createCodes(initialEdits: accounts.filter(\.isSelected).map { account in
                .new(hydratedFromCode: account.code, defaults: defaults)
            })
            state = .done
        } catch {
            didFailToSave = true
            state = .reviewing
        }
    }

    /// What makes two codes the same: they give the same digits. Not their names, which can be changed, nor how far a
    /// counter has got.
    private struct CodeKey: Hashable {
        var secret: Data
        var algorithm: OTPAuthAlgorithm
        var digits: OTPAuthDigits
        var kind: OTPAuthType.Kind
        var period: UInt64?

        init(_ code: OTPAuthCode) {
            secret = code.data.secret.data
            algorithm = code.data.algorithm
            digits = code.data.digits
            kind = code.type.kind
            period = switch code.type {
            case let .totp(period): period
            case .hotp: nil
            }
        }
    }
}
