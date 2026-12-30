import Combine
import Foundation
import FoundationExtensions
import VaultBackup
import VaultKeygen

@MainActor
@Observable
public final class BackupKeyDecryptorViewModel {
    public enum DecryptionKeyState: Equatable, Hashable {
        case none
        case error(PresentationError)
        case validDecryptionKey

        public var isSuccess: Bool {
            switch self {
            case .validDecryptionKey: true
            case .none, .error: false
            }
        }

        public var isError: Bool {
            switch self {
            case .error: true
            case .none, .validDecryptionKey: false
            }
        }
    }

    public var enteredPassword = ""
    /// What two sheets of a Split Backup gave, used in place of a password typed in. The password in it is never shown
    /// or put in the field.
    public private(set) var splitBackup: SplitBackupContents?
    public private(set) var decryptionKeyState: DecryptionKeyState = .none
    public private(set) var isDecrypting = false
    /// Counts the attempts that failed, so each one is a change the UI sees, even with the same error as the last.
    public private(set) var failedAttemptCount = 0
    private let decryptedVaultSubject: PassthroughSubject<VaultApplicationPayload, Never>

    private let encryptedVault: EncryptedVault
    private let keyDeriverFactory: any VaultKeyDeriverFactory
    private let encryptedVaultDecoder: any EncryptedVaultDecoder<KeyData<32>>
    private let derivations: BackupKeyDerivations

    public init(
        encryptedVault: EncryptedVault,
        keyDeriverFactory: any VaultKeyDeriverFactory,
        encryptedVaultDecoder: any EncryptedVaultDecoder<KeyData<32>>,
        decryptedVaultSubject: PassthroughSubject<VaultApplicationPayload, Never>,
        derivations: BackupKeyDerivations = .shared,
    ) {
        self.encryptedVault = encryptedVault
        self.keyDeriverFactory = keyDeriverFactory
        self.encryptedVaultDecoder = encryptedVaultDecoder
        self.decryptedVaultSubject = decryptedVaultSubject
        self.derivations = derivations
    }

    private struct MissingPasswordError: Error, LocalizedError {
        var errorDescription: String? {
            "Password Required"
        }

        var failureReason: String? {
            "The password cannot be empty"
        }
    }

    /// The seal of the backup being opened, so the user can see it's the one they meant: it matches the seal printed
    /// on its PDF. It comes from the encrypted backup only (`BackupSeal`).
    public var seal: BackupSeal {
        BackupSeal(encryptedVault: encryptedVault)
    }

    public var canAttemptDecryption: Bool {
        password.isNotEmpty
    }

    private var password: String {
        splitBackup?.password ?? enteredPassword
    }

    /// Opens the backup with the password two sheets gave, exactly as if it had been typed.
    public func useSplitBackup(_ contents: SplitBackupContents) {
        guard !isDecrypting, !decryptionKeyState.isSuccess else { return }
        enteredPassword = ""
        splitBackup = contents
        decryptionKeyState = .none
    }

    /// Goes back to typing the password.
    public func stopUsingSplitBackup() {
        guard !isDecrypting, !decryptionKeyState.isSuccess else { return }
        splitBackup = nil
        decryptionKeyState = .none
    }

    /// The sheets are fine, but they hold a password this backup wasn't made with.
    private struct SplitBackupIsForAnotherPasswordError: Error, LocalizedError {
        var errorDescription: String? {
            "These sheets are for a different backup password"
        }

        var failureReason: String? {
            "This backup was made with another password than the one on these sheets."
        }
    }

    public func attemptDecryption() async {
        do {
            let password = password
            guard password.isNotEmpty else { throw MissingPasswordError() }
            decryptionKeyState = .none
            isDecrypting = true
            defer { isDecrypting = false }
            let signature = try VaultKeyDeriver.Signature(tryFromString: encryptedVault.keygenSignature)
            let keyDeriver = keyDeriverFactory.lookupVaultKeyDeriver(signature: signature)
            let salt = encryptedVault.keygenSalt
            // After any derivation an earlier attempt left running, on this screen or another: one at a time.
            let generatedKey = try await derivations.derive {
                try keyDeriver.recreateEncryptionKey(password: password, salt: salt)
            }
            // Cancelling only stops the key deriver between its stages, so a cancelled attempt can still finish
            // deriving the key. Drop it here, before it decrypts the backup or reaches the import.
            try Task.checkCancellation()
            // Decrypting a large backup takes a while too.
            let vaultApplicationPayload = try await Task.userInitiated { [encryptedVaultDecoder, encryptedVault] in
                try encryptedVaultDecoder.decryptAndDecode(key: generatedKey.key, encryptedVault: encryptedVault)
            }
            try Task.checkCancellation()
            decryptionKeyState = .validDecryptionKey
            decryptedVaultSubject.send(vaultApplicationPayload)
        } catch is CancellationError {
            // The user cancelled, so there's nothing to say.
            decryptionKeyState = .none
        } catch EncryptedVaultDecoderError.decryption where splitBackup != nil {
            decryptionKeyState = .error(.init(localizedError: SplitBackupIsForAnotherPasswordError()))
            failedAttemptCount += 1
        } catch let error as any LocalizedError {
            decryptionKeyState = .error(.init(localizedError: error))
            failedAttemptCount += 1
        } catch {
            decryptionKeyState = .error(PresentationError(
                userTitle: "Password Generation Error",
                userDescription: "Please try again.",
                debugDescription: error.localizedDescription,
            ))
            failedAttemptCount += 1
        }
    }
}
