import AuthenticationServices
import SwiftUI
import VaultFeed
import VaultMacShared

/// What the main window shows: the vault once it's unlocked, and before that, whatever has to come first.
///
/// In order: the failure screen if the vault couldn't be opened, an erase the app was stopped in the middle of
/// finishing, the first launch while there's no App Lock Password, and the lock screen while Vault is locked. Nothing
/// from the vault shows until every one of those is past.
struct VaultMacRootView: View {
    @State private var appLock = VaultMacRoot.appLockService
    @State private var interruptedErase = VaultMacRoot.interruptedErase
    #if DEBUG
    @Environment(\.openSettings) private var openSettings
    #endif

    var body: some View {
        Group {
            if let failure = VaultMacRoot.vaultStoreLoadFailure, VaultMacRoot.missingVault?.state != .erased {
                VaultMacStoreFailureView(failure: failure, missingVault: VaultMacRoot.missingVault)
            } else if let interruptedErase, interruptedErase.state != .erased {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !appLock.isPasswordSet {
                VaultMacFirstLaunchView(
                    appLock: appLock,
                    canAuthenticate: VaultMacRoot.deviceAuthenticationService.canAuthenticate,
                )
            } else if case let .locked(locked) = appLock.state {
                VaultMacLockView(
                    state: locked,
                    unlock: { await appLock.unlock() },
                    unlockWithPassword: { await appLock.unlock(password: $0) },
                    startAgain: { try await VaultMacRoot.startAgainKeepingTheVaultSetAside() },
                )
            } else {
                VaultMacMainView(
                    feed: VaultMacRoot.feedModel,
                    localSettings: VaultMacRoot.localSettings,
                    authentication: VaultMacRoot.deviceAuthenticationService,
                    keyDeriverFactory: VaultMacRoot.vaultKeyDeriverFactory,
                    externalRequests: VaultMacRoot.externalRequests,
                )
                .environment(\.vaultMacItemPreviews, .live)
                .environment(\.vaultMacClock, VaultMacRoot.clock)
                .environment(\.vaultMacCopy, VaultMacCopyAction { action in
                    await VaultMacCopier(
                        pasteboard: VaultMacRoot.pasteboard,
                        authentication: VaultMacRoot.deviceAuthenticationService,
                        appLock: VaultMacRoot.appLockService,
                    ).copy(action)
                })
            }
        }
        .frame(minWidth: 720, minHeight: 480)
        // Out here to be heard while Vault is locked: a link waits until it's unlocked. Any web page can open one, so
        // it's only kept in memory, and never logged.
        .onOpenURL { url in
            VaultMacRoot.externalRequests.open(url, appLock: appLock)
        }
        // Codes from another app wait too. The system only sends these once the user has chosen Vault there.
        .onContinueUserActivity(ASCredentialExchangeActivity) { activity in
            VaultMacRoot.externalRequests.open(activity, appLock: appLock)
        }
        #if DEBUG
        .task {
            await VaultMacScreenshotMode.run(openSettings: openSettings)
        }
        #endif
    }
}
