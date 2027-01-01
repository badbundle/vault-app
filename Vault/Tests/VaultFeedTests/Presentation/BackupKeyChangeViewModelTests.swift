import CryptoEngine
import Foundation
import FoundationExtensions
import TestHelpers
import Testing
import VaultCore
import VaultKeygen
@testable import VaultFeed

@MainActor
struct BackupKeyChangeViewModelTests {
    @Test
    func init_hasNoSideEffects() {
        let store = BackupPasswordStoreMock()
        let dataModel = anyVaultDataModel(backupPasswordStore: store)
        _ = makeSUT(dataModel: dataModel)

        #expect(store.fetchPasswordCallCount == 0)
        #expect(store.setCallCount == 0)
    }

    /// The user is waiting, so the key is derived at user-initiated priority, not background.
    @Test
    func saveEnteredPassword_derivesAtUserInitiatedPriority() async {
        let deriver = QoSRecordingKeyDeriver()
        let factory = VaultKeyDeriverFactoryMock()
        factory.makeVaultBackupKeyDeriverHandler = { VaultKeyDeriver(deriver: deriver, signature: .testing) }
        let sut = makeSUT(deriverFactory: factory)
        sut.newlyEnteredPassword = "a long password"
        sut.newlyEnteredPasswordConfirm = "a long password"

        await sut.saveEnteredPassword()

        #expect(sut.newPassword == .success)
        #expect(deriver.qualitiesOfService == [QOS_CLASS_USER_INITIATED])
    }

    /// A suggested password meets the rules, but it has to be typed again before it can be set: that shows it was
    /// written down.
    @Test
    func useSuggestedPassword_fillsOnlyThePassword() throws {
        let sut = makeSUT()
        sut.newlyEnteredPassword = "typed before"
        sut.newlyEnteredPasswordConfirm = "typed before"
        let suggestion = try #require(SuggestedPassword.random()).password

        sut.useSuggestedPassword(suggestion)

        #expect(sut.newlyEnteredPassword == suggestion)
        #expect(sut.newPasswordProblem == nil)
        #expect(sut.newlyEnteredPasswordConfirm.isEmpty)
        #expect(!sut.canSetBackupPassword)

        sut.newlyEnteredPasswordConfirm = suggestion

        #expect(sut.canSetBackupPassword)
    }

    @Test
    func init_initialPermissionStateLoading() {
        let sut = makeSUT()

        #expect(sut.permissionState == .undetermined)
    }

    @Test
    func onAppear_permissonStateAllowedIfNoError() async {
        let authenticationService = DeviceAuthenticationService(policy: .alwaysAllow)
        let sut = makeSUT(authenticationService: authenticationService)

        await sut.onAppear()

        #expect(sut.permissionState == .allowed)
    }

    @Test
    func onAppear_permissionStateDeniedIfError() async {
        let authenticationService = DeviceAuthenticationService(policy: .alwaysDeny)
        let sut = makeSUT(authenticationService: authenticationService)

        await sut.onAppear()

        #expect(sut.permissionState == .denied)
    }

    /// With no passcode there's nothing to authenticate with, so the sheet says a passcode is needed instead of
    /// asking for authentication that can only fail.
    @Test
    func onAppear_withoutAPasscode_isUnavailableWithoutAsking() async {
        let policy = DeviceAuthenticationPolicyMock(
            canAuthenicateWithPasscode: false,
            canAuthenticateWithBiometrics: false,
        )
        let sut = makeSUT(authenticationService: DeviceAuthenticationService(policy: policy))

        await sut.onAppear()

        #expect(sut.permissionState == .unavailable)
        #expect(policy.authenticateWithBiometricsCallCount == 0)
        #expect(policy.authenticateWithPasscodeCallCount == 0)
    }

    @Test
    func init_withoutAPasscode_isUnavailable() {
        let sut = makeSUT(authenticationService: DeviceAuthenticationService(policy: .cannotAuthenticate))

        #expect(sut.permissionState == .unavailable)
    }

    @Test
    func onAppear_allowedLoadsCurrentPasswordStatus() async {
        let store = BackupPasswordStoreMock()
        let metadata = BackupPasswordMetadata(lastSetDate: Date(timeIntervalSince1970: 1_700_000_000))
        store.fetchPasswordMetadataHandler = { metadata }
        let dataModel = anyVaultDataModel(backupPasswordStore: store)
        let sut = makeSUT(dataModel: dataModel)

        await sut.onAppear()

        #expect(sut.currentPasswordStatus == .set(metadata))
        #expect(store.fetchPasswordCallCount == 0)
    }

    @Test
    func onAppear_deniedDoesNotLoadCurrentPasswordStatus() async {
        let store = BackupPasswordStoreMock()
        store.fetchPasswordMetadataHandler = { .init(lastSetDate: nil) }
        let dataModel = anyVaultDataModel(backupPasswordStore: store)
        let sut = makeSUT(
            dataModel: dataModel,
            authenticationService: DeviceAuthenticationService(policy: .alwaysDeny),
        )

        await sut.onAppear()

        #expect(sut.currentPasswordStatus == .unknown)
        #expect(store.fetchPasswordMetadataCallCount == 0)
    }

    @Test
    func loadExistingPassword_callsLoadFromDataModel() async {
        let store = BackupPasswordStoreMock()
        let password = randomBackupPassword()
        store.fetchPasswordHandler = { password }
        let dataModel = anyVaultDataModel(backupPasswordStore: store)
        let sut = makeSUT(dataModel: dataModel)

        await sut.loadExistingPassword()

        #expect(store.fetchPasswordCallCount == 1)
    }

    @Test
    func saveEnteredPassword_isPasswordConfirmErrorIfPasswordsDoNotMatch() async {
        let sut = makeSUT()

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "world peace"

        await sut.saveEnteredPassword()

        #expect(sut.newPassword == .passwordConfirmError)
    }

    @Test
    func saveEnteredPassword_isKeygenErrorIfGenerationError() async {
        let deriverFactory = VaultKeyDeriverFactoryMock()
        deriverFactory.makeVaultBackupKeyDeriverHandler = {
            VaultKeyDeriver(deriver: KeyDeriverErroring(), signature: .testing)
        }
        let sut = makeSUT(deriverFactory: deriverFactory)

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        await sut.saveEnteredPassword()

        #expect(sut.newPassword == .keygenError)
    }

    @Test
    func saveEnteredPassword_successSetsNewPasswordStateToSuccess() async {
        let sut = makeSUT()

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        await sut.saveEnteredPassword()

        #expect(sut.newPassword == .success)
    }

    @Test
    func saveEnteredPassword_successUpdatesCurrentPasswordStatus() async {
        let store = BackupPasswordStoreMock()
        let metadata = BackupPasswordMetadata(lastSetDate: Date(timeIntervalSince1970: 1_700_000_000))
        store.fetchPasswordMetadataHandler = { metadata }
        let sut = makeSUT(dataModel: anyVaultDataModel(backupPasswordStore: store))

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        await sut.saveEnteredPassword()

        #expect(sut.currentPasswordStatus == .set(metadata))
    }

    @Test
    func saveEnteredPassword_firstPasswordDoesNotReplaceExisting() async {
        let store = BackupPasswordStoreMock()
        store.fetchPasswordMetadataHandler = { nil }
        let dataModel = anyVaultDataModel(backupPasswordStore: store)
        let sut = makeSUT(dataModel: dataModel)
        await sut.onAppear()
        store.fetchPasswordMetadataHandler = { .init(lastSetDate: nil) }

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        await sut.saveEnteredPassword()

        #expect(sut.didReplaceExistingPassword == false)
    }

    @Test
    func saveEnteredPassword_replacingPasswordReplacesExisting() async {
        let store = BackupPasswordStoreMock()
        store.fetchPasswordMetadataHandler = { .init(lastSetDate: Date(timeIntervalSince1970: 1_700_000_000)) }
        let dataModel = anyVaultDataModel(backupPasswordStore: store)
        let sut = makeSUT(dataModel: dataModel)
        await sut.onAppear()

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        await sut.saveEnteredPassword()

        #expect(sut.didReplaceExistingPassword == true)
    }

    /// Coming back to the sheet after setting a password, even where the stored password's own
    /// attributes can't be read without authenticating.
    @Test
    func reopeningAfterSettingPassword_showsCurrentPasswordAndReplacesIt() async {
        let storage = InMemorySecureStorage(canReadAttributesWithoutAuthentication: false)
        let store = BackupPasswordStoreImpl(secureStorage: storage, clock: EpochClockMock(currentTime: 1_700_000_000))
        let dataModel = anyVaultDataModel(backupPasswordStore: store)
        let first = makeSUT(dataModel: dataModel)
        await first.onAppear()
        first.newlyEnteredPassword = "hello there"
        first.newlyEnteredPasswordConfirm = "hello there"
        await first.saveEnteredPassword()
        first.didDisappear()

        let reopened = makeSUT(dataModel: dataModel)
        await reopened.onAppear()
        #expect(reopened.currentPasswordStatus == .set(.init(lastSetDate: Date(timeIntervalSince1970: 1_700_000_000))))

        reopened.newlyEnteredPassword = "hello again"
        reopened.newlyEnteredPasswordConfirm = "hello again"
        await reopened.saveEnteredPassword()
        #expect(reopened.didReplaceExistingPassword == true)
    }

    @Test
    func saveEnteredPassword_keygenErrorDoesNotReplaceExisting() async {
        let store = BackupPasswordStoreMock()
        store.fetchPasswordMetadataHandler = { .init(lastSetDate: nil) }
        let deriverFactory = VaultKeyDeriverFactoryMock()
        deriverFactory.makeVaultBackupKeyDeriverHandler = {
            VaultKeyDeriver(deriver: KeyDeriverErroring(), signature: .testing)
        }
        let sut = makeSUT(dataModel: anyVaultDataModel(backupPasswordStore: store), deriverFactory: deriverFactory)
        await sut.onAppear()

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        await sut.saveEnteredPassword()

        #expect(sut.didReplaceExistingPassword == false)
    }

    @Test
    func saveEnteredPassword_successResetsEnteredPassword() async {
        let sut = makeSUT()

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        await sut.saveEnteredPassword()

        #expect(sut.newlyEnteredPassword == "")
        #expect(sut.newlyEnteredPasswordConfirm == "")
    }

    @Test
    func saveEnteredPassword_cancelledBeforeStore_setsKeygenCancelledAndDoesNotStore() async {
        let store = BackupPasswordStoreMock()
        let dataModel = anyVaultDataModel(backupPasswordStore: store)
        let sut = makeSUT(dataModel: dataModel)

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        let task = Task { await sut.saveEnteredPassword() }
        // Cancel before the task body has had a chance to run: the save
        // must observe the cancellation and never replace the stored
        // backup password.
        task.cancel()
        await task.value

        #expect(sut.newPassword == .keygenCancelled)
        #expect(store.setCallCount == 0)
    }

    @Test
    func saveEnteredPassword_cancelled_clearsEnteredPasswords() async {
        let sut = makeSUT()

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        let task = Task { await sut.saveEnteredPassword() }
        task.cancel()
        await task.value

        #expect(sut.newlyEnteredPassword == "")
        #expect(sut.newlyEnteredPasswordConfirm == "")
    }

    @Test
    func saveEnteredPassword_keygenError_clearsEnteredPasswords() async {
        let deriverFactory = VaultKeyDeriverFactoryMock()
        deriverFactory.makeVaultBackupKeyDeriverHandler = {
            VaultKeyDeriver(deriver: KeyDeriverErroring(), signature: .testing)
        }
        let sut = makeSUT(deriverFactory: deriverFactory)

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        await sut.saveEnteredPassword()

        #expect(sut.newlyEnteredPassword == "")
        #expect(sut.newlyEnteredPasswordConfirm == "")
    }

    @Test
    func saveEnteredPassword_passwordConfirmError_retainsEnteredPasswords() async {
        let sut = makeSUT()

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "world peace"

        await sut.saveEnteredPassword()

        // The user is mid-correction with the view still frontmost, so
        // the entered text deliberately survives this error.
        #expect(sut.newlyEnteredPassword == "hello there")
        #expect(sut.newlyEnteredPasswordConfirm == "world peace")
    }

    // MARK: - Password rules

    /// A new backup password follows the App Lock Password's rules: at least 8 characters, and not only numbers.
    @Test(arguments: [
        ("", nil),
        ("short", .tooShort),
        ("1234567", .tooShort),
        ("12345678", .onlyNumbers),
        ("1234 5678", .onlyNumbers),
        ("password", nil),
        ("four random words", nil),
    ] as [(String, AppLockPasswordRules.Problem?)])
    func newPassword_followsTheAppLockPasswordsRules(password: String, problem: AppLockPasswordRules.Problem?) {
        let sut = makeSUT()

        sut.newlyEnteredPassword = password
        sut.newlyEnteredPasswordConfirm = password

        #expect(sut.newPasswordProblem == problem)
        #expect(sut.canSetBackupPassword == (password.isNotEmpty && problem == nil))
    }

    @Test
    func saveEnteredPassword_breakingTheRules_setsNothing() async {
        let store = BackupPasswordStoreMock()
        let sut = makeSUT(dataModel: anyVaultDataModel(backupPasswordStore: store))
        sut.newlyEnteredPassword = "12345678"
        sut.newlyEnteredPasswordConfirm = "12345678"

        await sut.saveEnteredPassword()

        #expect(sut.newPassword == .initial)
        #expect(store.setCallCount == 0)
    }

    @Test
    func didDisappear_clearsEnteredPasswords() {
        let sut = makeSUT()

        sut.newlyEnteredPassword = "hello there"
        sut.newlyEnteredPasswordConfirm = "hello there"

        sut.didDisappear()

        #expect(sut.newlyEnteredPassword == "")
        #expect(sut.newlyEnteredPasswordConfirm == "")
    }
}

// MARK: - Helpers

extension BackupKeyChangeViewModelTests {
    @MainActor
    private func makeSUT(
        dataModel: VaultDataModel = VaultDataModel(
            vaultStore: VaultStoreStub(),
            vaultTagStore: VaultTagStoreStub(),
            vaultImporter: VaultStoreImporterMock(),
            vaultDeleter: VaultStoreDeleterMock(),
            vaultKillphraseDeleter: VaultStoreKillphraseDeleterMock(),
            vaultOtpAutofillStore: VaultOTPAutofillStoreMock(),
            backupPasswordStore: BackupPasswordStoreMock(),
            killphraseKeyStore: StubKillphraseKeyStore(),
            killphraseRehashService: nil,
            searchPassphraseKeyStore: StubSearchPassphraseKeyStore(),
            searchPassphraseRehashService: nil,
            backupEventLogger: BackupEventLoggerMock(),
        ),
        authenticationService: DeviceAuthenticationService =
            DeviceAuthenticationService(policy: DeviceAuthenticationPolicyAlwaysAllow()),
        deriverFactory: any VaultKeyDeriverFactory = .testing,
    ) -> BackupKeyChangeViewModel {
        BackupKeyChangeViewModel(
            dataModel: dataModel,
            authenticationService: authenticationService,
            deriverFactory: deriverFactory,
        )
    }

    private func anyBackupPassword() -> DerivedEncryptionKey {
        DerivedEncryptionKey(key: .repeating(byte: 0x45), salt: Data(), keyDervier: .testing)
    }

    private func randomBackupPassword() -> DerivedEncryptionKey {
        DerivedEncryptionKey(key: .random(), salt: Data(), keyDervier: .testing)
    }

    private struct KeyDeriverErroring: KeyDeriver {
        var uniqueAlgorithmIdentifier: String {
            "err"
        }

        func key(password _: Data, salt _: Data) throws -> KeyData<32> {
            struct Err: Error {}
            throw Err()
        }
    }
}
