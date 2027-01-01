import AppKit
import SwiftUI
import TestHelpers
import Testing
import VaultKeygen
@testable import VaultCore
@testable import VaultFeed
@testable import VaultMac

@MainActor
struct VaultMacSuggestedPasswordSnapshotTests {
    /// Nine letters is as long as a word gets.
    private static let longest = SuggestedPassword(
        words: ["abdominal", "crescent", "shrubbery", "unwelcome", "yesterday", "wrongness"],
    )

    @Test(arguments: MacAppearance.allCases)
    func sheet(appearance: MacAppearance) {
        let view = VaultMacSuggestedPasswordSheet(makeSuggestion: { Self.longest }, usePassword: { _ in })

        assertSnapshot(
            of: view,
            as: .macWindow(width: 440, height: 260, appearance: appearance.name),
            named: appearance.rawValue,
        )
    }

    /// Every form that sets a password offers one, a duress password's the same way as the others.
    @Test(arguments: [
        (AppLockPasswordFormViewModel.Purpose.change, "change"),
        (AppLockPasswordFormViewModel.Purpose.setDuress, "setDuress"),
    ])
    func appLockForm(purpose: AppLockPasswordFormViewModel.Purpose, name: String) throws {
        let appLock = try AppLockService(
            settings: AppLockSettingsStore(userDefaults: .nonPersistent()),
            authenticationService: DeviceAuthenticationService(policy: DeviceAuthenticationPolicyAlwaysAllow()),
            passwordService: FakeAppLockPasswordService(password: "correct horse"),
            purgeSensitiveData: {},
        )
        let view = VaultMacAppLockPasswordForm(
            viewModel: AppLockPasswordFormViewModel(purpose: purpose, appLock: appLock),
            close: {},
        )

        assertSnapshot(of: view, as: .macWindow(width: 480, height: 460), named: name)
    }

    @Test
    func backupPasswordForm() throws {
        let (dataModel, _) = try MacTestVault.make()
        let viewModel = BackupKeyChangeViewModel(
            dataModel: dataModel,
            authenticationService: DeviceAuthenticationService(policy: DeviceAuthenticationPolicyAlwaysAllow()),
            deriverFactory: VaultKeyDeriverFactoryImpl(),
        )
        viewModel.permissionState = .allowed

        assertSnapshot(
            of: VaultMacBackupPasswordSheet(viewModel: viewModel, close: {}),
            as: .macWindow(width: 480, height: 360),
        )
    }

    /// The line break comes after a hyphen that's part of the password, so what's written down is what was suggested.
    @Test
    func lines_areThePasswordBrokenAfterAHyphen() {
        let lines = VaultMacSuggestedPasswordSheet.lines(of: Self.longest)

        #expect(lines == "abdominal-crescent-shrubbery-\nunwelcome-yesterday-wrongness")
        #expect(lines.replacing("\n", with: "") == Self.longest.password)
    }
}
