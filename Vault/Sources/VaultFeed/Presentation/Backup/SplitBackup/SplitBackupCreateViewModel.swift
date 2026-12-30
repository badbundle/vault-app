import Foundation
import FoundationExtensions
import PDFKit
import VaultBackup
import VaultCore
import VaultKeygen

/// Makes the three sheets of a Split Backup, any two of which open a backup in place of typing its password.
///
/// - **The backup password has to be typed**, and match the one that's set. Passing Face ID is never enough. Vault
/// keeps
///   the password's key but not the password, so if Face ID were enough to print sheets, someone holding an unlocked
///   iPhone could open the user's old backups, and with them items a killphrase deleted (MANIFESTO C4, C6). Asking for
///   the password gives them nothing they don't have already.
/// - **Nothing is kept:** not the password, the note or the sheets, nor any record that sheets were made. They're in
///   memory only while the page is open.
@MainActor
@Observable
public final class SplitBackupCreateViewModel {
    public enum State: Equatable {
        /// Asking for the backup password, and a note.
        case entering
        /// Deriving the key from the password typed, to compare it with the one that's set.
        case checking
        /// The sheets, each in a PDF of its own.
        case made(SplitBackupSheetsViewModel)

        public static func == (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case (.entering, .entering), (.checking, .checking): true
            case let (.made(lhs), .made(rhs)): lhs === rhs
            default: false
            }
        }
    }

    /// The most characters a note can have. In a script that takes more than a byte a character, there can be room for
    /// fewer (`isNoteTooLong`).
    public static let maximumNoteLength = 300

    public var enteredPassword = ""
    public var note = ""
    /// One of `BackupCreatePDFViewModel.Size.splitBackupSizes`.
    public var paperSize: BackupCreatePDFViewModel.Size
    public private(set) var state = State.entering
    public private(set) var error: PresentationError?
    /// Counts the attempts that failed, so each one is a change the UI sees, even with the same error as the last.
    public private(set) var failedAttemptCount = 0
    public internal(set) var permissionState: PermissionState

    private let dataModel: VaultDataModel
    private let authenticationService: DeviceAuthenticationService
    private let keyDeriverFactory: any VaultKeyDeriverFactory
    private let clock: any EpochClock
    private let files: SplitBackupTemporaryFiles
    private let derivations: BackupKeyDerivations

    public init(
        dataModel: VaultDataModel,
        authenticationService: DeviceAuthenticationService,
        keyDeriverFactory: any VaultKeyDeriverFactory,
        clock: any EpochClock,
        paperSize: BackupCreatePDFViewModel.Size,
        files: SplitBackupTemporaryFiles,
        derivations: BackupKeyDerivations = .shared,
    ) {
        self.dataModel = dataModel
        self.authenticationService = authenticationService
        self.keyDeriverFactory = keyDeriverFactory
        self.clock = clock
        self.paperSize = paperSize
        self.files = files
        self.derivations = derivations
        permissionState = authenticationService.lockedPermissionState
    }

    /// Whether the password alone is longer than a sheet has room for: hundreds of characters.
    public var isPasswordTooLong: Bool {
        enteredPassword.utf8.count > SplitBackup.maximumContentsLength
    }

    /// Whether the note is longer than a sheet has room for beside the password.
    public var isNoteTooLong: Bool {
        note.count > Self.maximumNoteLength
            || (!isPasswordTooLong
                && enteredPassword.utf8.count + note.utf8.count > SplitBackup.maximumContentsLength)
    }

    /// What's wrong with the note's length, if anything.
    public var noteProblem: String? {
        if note.count > Self.maximumNoteLength {
            "Use \(Self.maximumNoteLength) characters or fewer."
        } else if isNoteTooLong {
            "There isn't room for this note. Make it shorter."
        } else {
            nil
        }
    }

    /// Why the password can't be split, if it can't be.
    public var passwordProblem: String? {
        isPasswordTooLong ? "This password is too long for a Split Backup." : nil
    }

    public var canMakeSheets: Bool {
        permissionState == .allowed && state == .entering && enteredPassword.isNotEmpty && !isPasswordTooLong
            && !isNoteTooLong
    }

    /// Asks the user to authenticate, as every page that reads the backup key does. The password is asked for as well.
    public func onAppear() async {
        guard permissionState != .allowed else { return }
        guard authenticationService.canAuthenticate else {
            permissionState = .unavailable
            return
        }
        do {
            try await authenticationService.validateAuthentication(reason: "Authenticate to make a Split Backup.")
            permissionState = .allowed
        } catch {
            permissionState = .denied
        }
    }

    /// Drops everything typed and made. The page asks for it all again if it's opened again.
    public func didDisappear() {
        permissionState = authenticationService.lockedPermissionState
        clearSecrets()
        error = nil
        state = .entering
    }

    /// Makes the sheets, if the password typed is the backup password.
    public func makeSheets() async {
        guard canMakeSheets else { return }
        let contents = SplitBackupContents(
            password: enteredPassword,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
        )
        state = .checking
        error = nil
        do {
            try await checkIsTheBackupPassword(contents.password)
            // Cancelling can't stop a derivation that has started, so drop what it found instead.
            try Task.checkCancellation()
            guard permissionState == .allowed else { throw CancellationError() }
            let sheets = try SplitBackup.split(contents)
            state = .made(SplitBackupSheetsViewModel(
                sheets: sheets,
                createdDate: clock.currentDate,
                paperSize: paperSize,
                files: files,
            ))
            clearSecrets()
        } catch is CancellationError {
            state = .entering
        } catch let error as SplitBackupCreateError {
            fail(with: error)
        } catch {
            fail(with: .cannotMakeSheets)
        }
    }

    private func fail(with error: SplitBackupCreateError) {
        self.error = PresentationError(localizedError: error)
        failedAttemptCount += 1
        state = .entering
    }

    private func clearSecrets() {
        enteredPassword = ""
        note = ""
    }

    /// Derives the key from `password` as the stored one was derived, and compares them.
    private func checkIsTheBackupPassword(_ password: String) async throws {
        await dataModel.loadBackupPassword()
        // So this derivation doesn't run beside the one that moves an old key to a stronger derivation: each can take
        // 512 MiB.
        await dataModel.finishUpgradingBackupPassword()
        let stored: DerivedEncryptionKey
        switch dataModel.backupPassword {
        case let .fetched(key): stored = key
        case .notCreated: throw SplitBackupCreateError.noBackupPassword
        case .notFetched, .error: throw SplitBackupCreateError.cannotReadKey
        }
        let keyDeriver = keyDeriverFactory.lookupVaultKeyDeriver(signature: stored.keyDervier)
        let derived = try await derivations.derive {
            try keyDeriver.recreateEncryptionKey(password: password, salt: stored.salt)
        }
        guard derived.key == stored.key else { throw SplitBackupCreateError.wrongPassword }
    }
}

enum SplitBackupCreateError: Error, LocalizedError {
    case wrongPassword
    case noBackupPassword
    case cannotReadKey
    case cannotMakeSheets

    var errorDescription: String? {
        switch self {
        case .wrongPassword: "That isn't your backup password"
        case .noBackupPassword: "No backup password is set"
        case .cannotReadKey: "Can't check your backup password"
        case .cannotMakeSheets: "Can't make the sheets"
        }
    }

    var failureReason: String? {
        switch self {
        case .wrongPassword: "Type the backup password that's set now."
        case .noBackupPassword: "Set a backup password first."
        case .cannotReadKey, .cannotMakeSheets: "Please try again."
        }
    }
}
