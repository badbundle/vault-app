import AuthenticationServices
import CoreSpotlight
import SwiftUI
import Toasts
import VaultFeed
import VaultiOSShared
import VaultSettings

/// Entrypoint scene for the vault app.
@MainActor
public struct VaultMainScene: Scene {
    @State private var pasteboard: Pasteboard = VaultRoot.pasteboard
    @State private var localSettings: LocalSettings = VaultRoot.localSettings
    @State private var deviceAuthenticationService = VaultRoot.deviceAuthenticationService
    @State private var appLockService = VaultRoot.appLockService
    @State private var vaultDataModel: VaultDataModel = VaultRoot.vaultDataModel
    @State private var injector: VaultInjector = VaultRoot.vaultInjector
    @State private var pendingOpenItemDetail: Identifier<VaultItem>?
    /// What another app or a web page opened Vault for, until it's shown.
    @State private var externalRequests = ExternalRequestInbox()
    @State private var isRecommendingPassword: Bool
    @State private var interruptedErase = VaultRoot.interruptedErase
    #if DEBUG
    @State private var isSeedingScreenshotVault = ScreenshotMode.isEnabled
    #endif

    public init() {
        EditedTextClipboard.install(VaultRoot.pasteboard)
        // Don't wire auto-backup and widget reloads when the store failed
        // to open: the fallback store is empty, and backing it up would
        // replace a good backup with an empty vault.
        if VaultRoot.vaultStoreLoadFailureMessage == nil {
            VaultRoot.setup()
        }
        let lock = VaultRoot.appLockService
        _isRecommendingPassword = State(initialValue: VaultRoot.createdNewVault && !lock.isEnabled && lock
            .offersPassword)
    }

    public var body: some Scene {
        WindowGroup {
            // Once a missing vault is erased, the app starts on the fresh store.
            if let failureMessage = VaultRoot.vaultStoreLoadFailureMessage, VaultRoot.missingVault?.state != .erased {
                VaultStoreFailureView(
                    reason: VaultRoot.vaultStoreLoadFailureReason,
                    message: failureMessage,
                    missingVault: VaultRoot.missingVault,
                )
            } else {
                AppLockContainer(appLock: appLockService, localSettings: localSettings) {
                    if let interruptedErase, interruptedErase.state != .erased {
                        // Keeps the vault off screen until an erase the app was
                        // stopped in the middle of has finished, so the navigation
                        // view's own setup never loads the keys it deletes.
                        InterruptedEraseView(viewModel: interruptedErase)
                    } else {
                        #if DEBUG
                        if isSeedingScreenshotVault {
                            // Keeps the vault off screen until the demo data is in,
                            // so the navigation view's own setup sees the seeded vault.
                            Color.clear.task { await seedScreenshotVault() }
                        } else if let preset = UITestVault.preset {
                            // A launch that only prepares a vault for a UI test,
                            // which opens it in a launch of its own.
                            UITestVaultPreparationView(preset: preset)
                        } else {
                            mainNavigationView
                        }
                        #else
                        mainNavigationView
                        #endif
                    }
                }
                // Out here to be heard while the app is locked: what a link
                // opens waits until the app is unlocked.
                .onOpenURL { url in
                    // Any web page can open one of these. It's kept in memory only, and never logged.
                    guard !externalRequests.open(url, appLock: appLockService) else { return }
                    appLockService.performWhenUnlocked {
                        handle(url: url)
                    }
                }
                .onReceive(NotificationCenter.default
                    .publisher(for: UIApplication.didEnterBackgroundNotification))
                { _ in
                    externalRequests.drop()
                }
                // Codes from another app wait too. The system only sends these once the user has chosen Vault there.
                .onContinueUserActivity(ASCredentialExchangeActivity) { activity in
                    externalRequests.open(activity, appLock: appLockService)
                }
                // A code chosen in Spotlight opens its page (VAULT-72).
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    guard let itemID = activity.spotlightItemID else { return }
                    appLockService.performWhenUnlocked {
                        pendingOpenItemDetail = itemID
                    }
                }
                #if DEBUG
                // A screenshot scene behind the App Lock Password gets past it as someone would, by entering it.
                .onChange(of: appLockService.state, initial: true) { _, state in
                    ScreenshotMode.enterAppLockPasswordIfAsked(state, appLock: appLockService)
                }
                #endif
            }
        }
    }

    private var mainNavigationView: some View {
        VaultMainNavigationView(
            pasteboard: pasteboard,
            localSettings: localSettings,
            deviceAuthenticationService: deviceAuthenticationService,
            vaultDataModel: vaultDataModel,
            injector: injector,
            pendingOpenItemDetail: $pendingOpenItemDetail,
            // Waits for the sheet a new vault opens with, which another can't open over.
            externalRequests: isRecommendingPassword ? nil : externalRequests,
            initialSelection: initialSelection,
            ratingRequestPolicy: VaultRoot.ratingRequestPolicy,
        )
        .installToast(position: .top)
        .sheet(isPresented: $isRecommendingPassword) {
            NewVaultPasswordSheet()
        }
        .environment(appLockService)
        // Here rather than in the shared views, so the AutoFill extension doesn't show next codes.
        .environment(\.showsNextCode, localSettings.state.showsNextCode)
    }

    private var initialSelection: VaultMainNavigationView.SidebarItem {
        #if DEBUG
        if let scene = ScreenshotMode.scene {
            return scene.sidebarItem
        }
        #endif
        return .items
    }

    #if DEBUG
    private func seedScreenshotVault() async {
        do {
            let seeded = try await ScreenshotMode.seed(
                store: VaultRoot.vaultStore,
                dataModel: vaultDataModel,
                backupEventLogger: injector.backupEventLogger,
            )
            pendingOpenItemDetail = ScreenshotMode.itemToOpen(seeded)
            if ScreenshotMode.scene == .search {
                vaultDataModel.itemsSearchQuery = ScreenshotMode.hiddenItemsPassphrase
            }
            isSeedingScreenshotVault = false
        } catch {
            fatalError("Unable to seed screenshot vault: \(error)")
        }
    }
    #endif

    private func handle(url: URL) {
        guard let action = WidgetDeepLink.parse(url), action.isAllowed(in: VaultRoot.vaultAccessMode) else {
            return
        }
        switch action {
        case let .incrementHOTP(itemID):
            Task {
                // Only for a code a widget could have shown, as when the widget advances it itself.
                try? await vaultDataModel.incrementCounterIfWidgetEligible(id: .init(id: itemID))
            }
        case let .openItemDetail(itemID):
            pendingOpenItemDetail = .init(id: itemID)
        }
    }
}

extension WidgetDeepLink.Action {
    /// Whether the app follows this link from a widget now. Widgets never offer to advance a HOTP counter while only
    /// the
    /// App Lock Password opens the vault, and a link left from before it did doesn't either.
    func isAllowed(in accessMode: VaultAccessMode) -> Bool {
        switch self {
        case .incrementHOTP: accessMode.opensWithoutPassword
        case .openItemDetail: true
        }
    }
}
