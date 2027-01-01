import Combine
import CryptoEngine
import Foundation
import FoundationExtensions
import TestHelpers
import Testing
import VaultBackup
import VaultKeygen
@testable import VaultFeed

@MainActor
struct BackupKeyDecryptorViewModelTests {
    @Test
    func init_setsInitialState() throws {
        withLeakTracking {
            let sut = makeSUT()

            #expect(sut.enteredPassword == "")
            #expect(sut.decryptionKeyState == .none)
        }
    }

    @Test
    func canAttemptDecryption_falseIfPasswordEmpty() throws {
        withLeakTracking {
            let sut = makeSUT()
            sut.enteredPassword = ""

            #expect(sut.canAttemptDecryption == false)
        }
    }

    @Test
    func canAttemptDecryption_trueIfPasswordNotEmpty() throws {
        withLeakTracking {
            let sut = makeSUT()
            sut.enteredPassword = "a"

            #expect(sut.canAttemptDecryption)
        }
    }

    @Test
    func attemptDecryption_validPasswordGeneratesConsistentlyWithSalt() async throws {
        await withLeakTracking {
            let vaultApplicationPayload = VaultApplicationPayload(userDescription: "my stuff", items: [], tags: [])
            let decoder = EncryptedVaultDecoderMock()
            // returned payload implies successful decryption
            decoder.decryptAndDecodeHandler = { _, _ in vaultApplicationPayload }
            let salt = Data(hex: "1234567890")
            let vault = anyEncryptedVault(salt: salt)
            let subject = PassthroughSubject<VaultApplicationPayload, Never>()
            let sut = makeSUT(
                encryptedVault: vault,
                keyDeriverFactory: .testing,
                encryptedVaultDecoder: decoder,
                decryptedVaultSubject: subject,
            )
            sut.enteredPassword = "hello"

            await confirmation { confirmation in
                let cancel = subject.sink { payload in
                    #expect(payload == vaultApplicationPayload)
                    confirmation.confirm()
                }

                await sut.attemptDecryption()

                cancel.cancel()
            }

            #expect(sut.decryptionKeyState == .validDecryptionKey)
        }
    }

    @Test
    func generateKey_emptyPasswordGeneratesError() async throws {
        await withLeakTracking {
            let decoder = EncryptedVaultDecoderMock()
            decoder.verifyCanDecryptHandler = { _, _ in throw TestError() }
            let sut = makeSUT(encryptedVaultDecoder: decoder)
            sut.enteredPassword = ""

            await sut.attemptDecryption()

            #expect(sut.decryptionKeyState.isError)
        }
    }

    @Test
    func generateKey_keyDeriverErrorGeneratesError() async throws {
        await withLeakTracking {
            let sut = makeSUT(keyDeriverFactory: .failing)
            sut.enteredPassword = "hello"

            await sut.attemptDecryption()

            #expect(sut.decryptionKeyState.isError)
        }
    }

    @Test
    func attemptDecryption_countsEveryFailedAttempt() async throws {
        await withLeakTracking {
            let decoder = EncryptedVaultDecoderMock()
            decoder.decryptAndDecodeHandler = { _, _ in throw EncryptedVaultDecoderError.decryption }
            let sut = makeSUT(encryptedVaultDecoder: decoder)
            sut.enteredPassword = "wrong"

            await sut.attemptDecryption()
            await sut.attemptDecryption()

            // The same error both times: the count is what changes, so the second wrong password is felt too.
            #expect(sut.decryptionKeyState.isError)
            #expect(sut.failedAttemptCount == 2)
        }
    }

    @Test
    func attemptDecryption_clearsTheLastErrorWhileDecrypting() async throws {
        await withLeakTracking {
            let deriver = BlockingKeyDeriver()
            let decoder = EncryptedVaultDecoderMock()
            decoder.decryptAndDecodeHandler = { _, _ in throw EncryptedVaultDecoderError.decryption }
            let sut = makeSUT(keyDeriverFactory: blockingDeriverFactory(deriver), encryptedVaultDecoder: decoder)
            sut.enteredPassword = "wrong"
            deriver.release()
            await sut.attemptDecryption()
            #expect(sut.decryptionKeyState.isError)

            let decryption = Task { await sut.attemptDecryption() }
            while !sut.isDecrypting {
                await Task.yield()
            }

            #expect(sut.decryptionKeyState == .none)

            deriver.release()
            await decryption.value
            #expect(sut.decryptionKeyState.isError)
        }
    }

    @Test
    func attemptDecryption_cancelledDropsTheKeyWhenItArrives() async throws {
        await withLeakTracking {
            let deriver = BlockingKeyDeriver()
            let decoder = EncryptedVaultDecoderMock()
            decoder.decryptAndDecodeHandler = { _, _ in anyVaultApplicationPayload() }
            let subject = PassthroughSubject<VaultApplicationPayload, Never>()
            let sut = makeSUT(
                keyDeriverFactory: blockingDeriverFactory(deriver),
                encryptedVaultDecoder: decoder,
                decryptedVaultSubject: subject,
            )
            sut.enteredPassword = "hello"

            await confirmation(expectedCount: 0) { sent in
                let cancellable = subject.sink { _ in sent() }
                let decryption = Task { await sut.attemptDecryption() }
                while !sut.isDecrypting {
                    await Task.yield()
                }

                // The deriver can't stop part way, so the key still arrives after the cancel.
                decryption.cancel()
                deriver.release()
                await decryption.value

                cancellable.cancel()
            }

            #expect(decoder.decryptAndDecodeCallCount == 0)
            #expect(sut.decryptionKeyState == .none)
            #expect(sut.failedAttemptCount == 0)
            #expect(sut.isDecrypting == false)
        }
    }

    /// A derivation can't stop part way, so one that a cancelled attempt, or a closed screen, left running still takes
    /// its 512 MiB. Trying again, on that screen or another, waits for it to end rather than deriving beside it.
    @Test
    func attemptDecryption_whileACancelledAttemptStillDerives_waitsForItToEnd() async throws {
        await withLeakTracking {
            let deriver = CountingKeyDeriver()
            let derivations = BackupKeyDerivations()
            let decoder = EncryptedVaultDecoderMock()
            decoder.decryptAndDecodeHandler = { _, _ in anyVaultApplicationPayload() }
            let cancelled = makeSUT(
                keyDeriverFactory: blockingDeriverFactory(deriver),
                encryptedVaultDecoder: decoder,
                derivations: derivations,
            )
            let retried = makeSUT(
                keyDeriverFactory: blockingDeriverFactory(deriver),
                encryptedVaultDecoder: decoder,
                derivations: derivations,
            )
            cancelled.enteredPassword = "hello"
            retried.enteredPassword = "hello"

            let firstAttempt = Task { await cancelled.attemptDecryption() }
            while deriver.started < 1 {
                await Task.yield()
            }
            firstAttempt.cancel()
            let secondAttempt = Task { await retried.attemptDecryption() }
            // Time enough for a second derivation to start, if it were allowed to.
            let deadline = ContinuousClock.now + .milliseconds(500)
            while deriver.started < 2, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(10))
            }
            deriver.release()
            await firstAttempt.value
            deriver.release()
            await secondAttempt.value

            #expect(deriver.started == 2)
            #expect(deriver.mostAtOnce == 1)
            #expect(cancelled.decryptionKeyState == .none)
            #expect(retried.decryptionKeyState == .validDecryptionKey)
        }
    }

    /// Cancelled while it waits its turn, an attempt never derives at all.
    @Test
    func attemptDecryption_cancelledWhileWaitingItsTurn_neverDerives() async throws {
        await withLeakTracking {
            let deriver = CountingKeyDeriver()
            let derivations = BackupKeyDerivations()
            let decoder = EncryptedVaultDecoderMock()
            decoder.decryptAndDecodeHandler = { _, _ in anyVaultApplicationPayload() }
            let first = makeSUT(
                keyDeriverFactory: blockingDeriverFactory(deriver),
                encryptedVaultDecoder: decoder,
                derivations: derivations,
            )
            let waiting = makeSUT(
                keyDeriverFactory: blockingDeriverFactory(deriver),
                encryptedVaultDecoder: decoder,
                derivations: derivations,
            )
            first.enteredPassword = "hello"
            waiting.enteredPassword = "hello"
            let firstAttempt = Task { await first.attemptDecryption() }
            while deriver.started < 1 {
                await Task.yield()
            }
            let waitingAttempt = Task { await waiting.attemptDecryption() }
            while !waiting.isDecrypting {
                await Task.yield()
            }

            waitingAttempt.cancel()
            deriver.release()
            deriver.release() // for the waiting attempt, if it were let derive
            await firstAttempt.value
            await waitingAttempt.value

            #expect(deriver.started == 1)
            #expect(waiting.decryptionKeyState == .none)
        }
    }
}

// MARK: - Key derivations

extension BackupKeyDecryptorViewModelTests {
    /// Made by a newer version of Vault: it says so, rather than "Missing Key Deriver", without deriving anything.
    @Test
    func attemptDecryption_backupFromANewerVersion_saysToUpdateVault() async throws {
        await withLeakTracking {
            var vault = anyEncryptedVault()
            vault.keygenSignature = "vault.keygen.backup.secure.v3"
            let factory = VaultKeyDeriverFactoryMock()
            let sut = makeSUT(encryptedVault: vault, keyDeriverFactory: factory)
            sut.enteredPassword = "hello"

            await sut.attemptDecryption()

            guard case let .error(error) = sut.decryptionKeyState else {
                Issue.record("Unexpected state \(sut.decryptionKeyState)")
                return
            }
            #expect(error.userTitle == "Needs a Newer Version of Vault")
            #expect(error.userDescription == "This was made by a newer version of Vault. Update Vault, then try again.")
            #expect(factory.lookupVaultKeyDeriverCallCount == 0)
        }
    }

    /// The user is waiting, so deriving and decrypting run at user-initiated priority: at background priority an
    /// iPhone can keep them, and Argon2id's lane threads, to its efficiency cores.
    @Test
    func attemptDecryption_derivesAndDecryptsAtUserInitiatedPriority() async throws {
        await withLeakTracking {
            let deriver = QoSRecordingKeyDeriver()
            let factory = VaultKeyDeriverFactoryMock()
            factory.lookupVaultKeyDeriverHandler = { VaultKeyDeriver(deriver: deriver, signature: $0) }
            let decoder = EncryptedVaultDecoderMock()
            let decodingQoS = SharedMutex<qos_class_t?>(nil)
            decoder.decryptAndDecodeHandler = { _, _ in
                decodingQoS.modify { $0 = qos_class_self() }
                return anyVaultApplicationPayload()
            }
            let sut = makeSUT(keyDeriverFactory: factory, encryptedVaultDecoder: decoder)
            sut.enteredPassword = "hello"

            await sut.attemptDecryption()

            #expect(deriver.qualitiesOfService == [QOS_CLASS_USER_INITIATED])
            #expect(decodingQoS.value == QOS_CLASS_USER_INITIATED)
        }
    }

    /// A backup made with a stored v1 key moved on to v2 restores from the password: v1, then v2.
    @Test
    func attemptDecryption_backupMadeWithAKeyMovedOnToV2_recreatesThatKey() async throws {
        try await withLeakTracking {
            let stored = try VaultKeyDeriver.Backup.Fast.v1.createEncryptionKey(password: "correct horse")
            let upgraded = try VaultKeyDeriver.Backup.Fast.v1ThenV2.continueDerivation(from: stored)
            var vault = anyEncryptedVault(salt: upgraded.salt)
            vault.keygenSignature = upgraded.keyDervier.rawValue
            let decoder = EncryptedVaultDecoderMock()
            decoder.decryptAndDecodeHandler = { key, _ in
                guard key == upgraded.key else { throw TestError() }
                return anyVaultApplicationPayload()
            }
            let sut = makeSUT(
                encryptedVault: vault,
                keyDeriverFactory: VaultKeyDeriverFactoryImpl(),
                encryptedVaultDecoder: decoder,
            )
            sut.enteredPassword = "correct horse"

            await sut.attemptDecryption()

            #expect(sut.decryptionKeyState == .validDecryptionKey)
        }
    }
}

// MARK: - Split Backup

extension BackupKeyDecryptorViewModelTests {
    /// Two sheets stand in for typing the password, so what they gave opens the backup exactly as typing it would. It
    /// never shows up in the field.
    @Test
    func useSplitBackup_opensTheBackupAsTheTypedPasswordWould() async throws {
        await withLeakTracking {
            let decoder = EncryptedVaultDecoderMock()
            let keys = SharedMutex([KeyData<32>]())
            decoder.decryptAndDecodeHandler = { key, _ in
                keys.modify { $0.append(key) }
                return anyVaultApplicationPayload()
            }
            let vault = anyEncryptedVault(salt: Data(hex: "1234567890"))
            let typed = makeSUT(encryptedVault: vault, encryptedVaultDecoder: decoder)
            typed.enteredPassword = "correct horse"
            await typed.attemptDecryption()

            let sut = makeSUT(encryptedVault: vault, encryptedVaultDecoder: decoder)
            sut.enteredPassword = "something else"
            sut.useSplitBackup(SplitBackupContents(password: "correct horse", note: "In the safe."))

            #expect(sut.enteredPassword == "")
            #expect(sut.canAttemptDecryption)
            await sut.attemptDecryption()

            #expect(sut.decryptionKeyState == .validDecryptionKey)
            #expect(sut.enteredPassword == "")
            #expect(keys.value.count == 2)
            #expect(keys.value.first == keys.value.last)
        }
    }

    /// Sheets made before the backup password was changed hold the old one. Saying the password is wrong would make no
    /// sense, as nobody typed one.
    @Test
    func useSplitBackup_madeWithAnotherPassword_saysTheSheetsAreForAnother() async throws {
        await withLeakTracking {
            let decoder = EncryptedVaultDecoderMock()
            decoder.decryptAndDecodeHandler = { _, _ in throw EncryptedVaultDecoderError.decryption }
            let sut = makeSUT(encryptedVaultDecoder: decoder)
            sut.useSplitBackup(SplitBackupContents(password: "the old one", note: ""))

            await sut.attemptDecryption()

            guard case let .error(error) = sut.decryptionKeyState else {
                Issue.record("Unexpected state \(sut.decryptionKeyState)")
                return
            }
            #expect(error.userTitle == "These sheets are for a different backup password")
            #expect(sut.failedAttemptCount == 1)
        }
    }

    @Test
    func stopUsingSplitBackup_goesBackToTyping() async throws {
        await withLeakTracking {
            let decoder = EncryptedVaultDecoderMock()
            decoder.decryptAndDecodeHandler = { _, _ in throw EncryptedVaultDecoderError.decryption }
            let sut = makeSUT(encryptedVaultDecoder: decoder)
            sut.useSplitBackup(SplitBackupContents(password: "the old one", note: ""))
            await sut.attemptDecryption()

            sut.stopUsingSplitBackup()

            #expect(sut.splitBackup == nil)
            #expect(sut.decryptionKeyState == .none)
            #expect(sut.canAttemptDecryption == false)
        }
    }

    /// Once the backup is open, it's too late to change what opened it.
    @Test
    func useSplitBackup_afterTheBackupIsOpen_changesNothing() async throws {
        await withLeakTracking {
            let decoder = EncryptedVaultDecoderMock()
            decoder.decryptAndDecodeHandler = { _, _ in anyVaultApplicationPayload() }
            let sut = makeSUT(encryptedVaultDecoder: decoder)
            sut.enteredPassword = "hello"
            await sut.attemptDecryption()

            sut.useSplitBackup(SplitBackupContents(password: "another", note: ""))

            #expect(sut.splitBackup == nil)
            #expect(sut.decryptionKeyState == .validDecryptionKey)
        }
    }
}

// MARK: - Helpers

extension BackupKeyDecryptorViewModelTests {
    @MainActor
    private func makeSUT(
        encryptedVault: EncryptedVault = anyEncryptedVault(),
        keyDeriverFactory: any VaultKeyDeriverFactory = VaultKeyDeriverFactoryTesting(),
        encryptedVaultDecoder: EncryptedVaultDecoderMock = EncryptedVaultDecoderMock(),
        decryptedVaultSubject: PassthroughSubject<VaultApplicationPayload, Never> = .init(),
        derivations: BackupKeyDerivations = BackupKeyDerivations(),
    ) -> BackupKeyDecryptorViewModel {
        trackForMemoryLeaks(encryptedVaultDecoder)
        return trackForMemoryLeaks(BackupKeyDecryptorViewModel(
            encryptedVault: encryptedVault,
            keyDeriverFactory: keyDeriverFactory,
            encryptedVaultDecoder: encryptedVaultDecoder,
            decryptedVaultSubject: decryptedVaultSubject,
            derivations: derivations,
        ))
    }

    private func blockingDeriverFactory(_ deriver: some KeyDeriver<KeyData<32>>) -> VaultKeyDeriverFactoryMock {
        let factory = VaultKeyDeriverFactoryMock()
        factory.lookupVaultKeyDeriverHandler = { _ in
            VaultKeyDeriver(deriver: deriver, signature: .testing)
        }
        return factory
    }

    /// Blocks key derivation until `release()`, so tests can act while the key is being recreated.
    // swiftlint:disable:next no_unchecked_sendable
    private final class BlockingKeyDeriver: KeyDeriver, @unchecked Sendable {
        private let semaphore = DispatchSemaphore(value: 0)

        var uniqueAlgorithmIdentifier: String {
            "blocking"
        }

        func key(password _: Data, salt _: Data) throws -> KeyData<32> {
            semaphore.wait()
            return .zero()
        }

        func release() {
            semaphore.signal()
        }
    }

    /// Blocks each derivation until `release()`, counting how many start and how many run at once.
    private final class CountingKeyDeriver: KeyDeriver, Sendable {
        private let semaphore = DispatchSemaphore(value: 0)
        private let counts = SharedMutex((started: 0, running: 0, mostAtOnce: 0))

        var uniqueAlgorithmIdentifier: String {
            "counting"
        }

        var started: Int {
            counts.get(\.started)
        }

        var mostAtOnce: Int {
            counts.get(\.mostAtOnce)
        }

        func key(password _: Data, salt _: Data) throws -> KeyData<32> {
            counts.modify { counts in
                counts.started += 1
                counts.running += 1
                counts.mostAtOnce = max(counts.mostAtOnce, counts.running)
            }
            defer { counts.modify { $0.running -= 1 } }
            semaphore.wait()
            return .zero()
        }

        func release() {
            semaphore.signal()
        }
    }
}
