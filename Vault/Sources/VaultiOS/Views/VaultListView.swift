import Combine
import SwiftUI
import Toasts
import VaultCore
import VaultFeed
import VaultRatings
import VaultSettings

@MainActor
struct VaultListView<
    Generator: VaultItemPreviewViewGenerator<VaultItem.Payload>,
>: View {
    var localSettings: LocalSettings
    var viewGenerator: Generator
    var copyActionHandler: any VaultItemCopyActionHandler
    var previewActionHandler: any VaultItemPreviewActionHandler
    @Binding var pendingOpenItemDetail: Identifier<VaultItem>?
    var setupLinks: SetupLinkInbox?
    let openDetailSubject = PassthroughSubject<VaultItemEncryptionPayload, Never>()

    init(
        localSettings: LocalSettings,
        viewGenerator: Generator,
        copyActionHandler: any VaultItemCopyActionHandler,
        previewActionHandler: any VaultItemPreviewActionHandler,
        pendingOpenItemDetail: Binding<Identifier<VaultItem>?> = .constant(nil),
        setupLinks: SetupLinkInbox? = nil,
    ) {
        self.localSettings = localSettings
        self.viewGenerator = viewGenerator
        self.copyActionHandler = copyActionHandler
        self.previewActionHandler = previewActionHandler
        _pendingOpenItemDetail = pendingOpenItemDetail
        self.setupLinks = setupLinks
    }

    @Environment(VaultDataModel.self) private var dataModel
    @Environment(Pasteboard.self) var pasteboard: Pasteboard
    @Environment(DeviceAuthenticationService.self) var authenticationService
    @State private var vaultItemFeedState = VaultItemFeedState()
    @State private var modal: Modal?
    @State private var navigationPath = NavigationPath()
    /// The item the user has open, or has just closed, to ask for a rating a moment after.
    @State private var itemVisit = ItemVisit()
    @State private var itemShownID = UUID()
    /// Whether the item in the sheet is being edited, which a setup link never replaces.
    @State private var itemEditing = ItemEditingState()
    @State private var isShowingUnusableLink = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.presentToast) private var presentToast

    enum Modal: Hashable, IdentifiableSelf {
        case detail(Identifier<VaultItem>, VaultItem, DerivedEncryptionKey?)
        /// The new-item sheet, on the choice of what to make, or on making `CreatingItem` straight away.
        case creatingItem(CreatingItem?)
        /// The new-item sheet, on a code filled in from a site's setup link.
        case codeFromLink(OTPAuthCode)
    }

    var body: some View {
        VaultItemFeedView(
            localSettings: localSettings,
            viewGenerator: interactableViewGenerator(),
            state: vaultItemFeedState,
        )
        // An empty vault offers each kind of item, in the order of the new-item sheet, to start making.
        .offeringToAddItems { modal = .creatingItem($0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    modal = .creatingItem(nil)
                } label: {
                    Label("Add Item", systemImage: "plus")
                }
            }
        }
        .sheet(item: $modal, onDismiss: nil) { visible in
            switch visible {
            case let .detail(_, storedCode, encryptionKey):
                NavigationStack(path: $navigationPath) {
                    VaultDetailEditView(
                        storedItem: storedCode,
                        previewGenerator: viewGenerator,
                        copyActionHandler: copyActionHandler,
                        openInEditMode: vaultItemFeedState.isEditing,
                        openDetailSubject: openDetailSubject,
                        encryptionKey: encryptionKey,
                        navigationPath: $navigationPath,
                    )
                }
                // An item's page, filling a window held open like a book, is kept to one page of it.
                .keepsToOnePageOfTheCrease()
                .environment(\.itemShown, ItemShownAction(id: itemShownID) { itemVisit.didShowItem() })
                .environment(\.itemEditing, itemEditing)
            case let .creatingItem(item):
                // Choosing the kind of item is the sheet's first step, unless it was chosen already.
                newItemSheet(CreateItemFlow(creatingItem: item))
            case let .codeFromLink(code):
                newItemSheet(CreateItemFlow(creatingItem: .otpCode), initialCode: code)
            }
        }
        .alert(SetupLink.unusableTitle, isPresented: $isShowingUnusableLink) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(SetupLink.unusableMessage)
        }
        .onReceive(openDetailSubject, perform: { vaultItemEncryptedPayload in
            let item = vaultItemEncryptedPayload.decryptedItem
            modal = .detail(item.id, item, vaultItemEncryptedPayload.encryptionKey)
        })
        .onChange(of: modal) { oldValue, newValue in
            // When the detail modal is dismissed, exit editing mode.
            itemEditing.isEditing = false
            if newValue == nil {
                vaultItemFeedState.isEditing = false
                itemVisit.didClose(wentWell: isGoodMomentToAskForRating(afterClosing: oldValue))
            } else {
                itemVisit.didMoveOn()
            }
        }
        .onChange(of: scenePhase) { _, newValue in
            viewGenerator.scenePhaseDidChange(to: newValue)
            if newValue != .active {
                // Coming back is for something else, perhaps in a hurry, so it's too late to ask.
                itemVisit.didMoveOn()
            }
        }
        .asksForRating(when: itemVisit.isFinished)
        .onAppear {
            viewGenerator.didAppear()
            openPendingItemDetailIfPossible()
            openSetupLinkIfReady()
        }
        .onChange(of: setupLinks?.ready) { _, _ in
            openSetupLinkIfReady()
        }
        .onChange(of: pendingOpenItemDetail) { _, _ in
            openPendingItemDetailIfPossible()
        }
        .onChange(of: dataModel.items.map(\.id)) { _, _ in
            openPendingItemDetailIfPossible()
        }
    }

    /// Not after deleting the item, nor while the feed says that some of the vault couldn't be read.
    private func isGoodMomentToAskForRating(afterClosing modal: Modal?) -> Bool {
        guard case let .detail(id, _, _) = modal else { return false }
        return dataModel.code(id: id) != nil && dataModel.unreadableRecords == nil
    }

    func interactableViewGenerator()
        -> VaultItemMenuDecoratorViewGenerator<VaultItemOnTapDecoratorViewGenerator<Generator>>
    {
        let tapHandler = tapHandler
        let tappable = VaultItemOnTapDecoratorViewGenerator(generator: viewGenerator) { id in
            try await tapHandler.tap(
                id,
                isEditing: vaultItemFeedState.isEditing,
                codeTapAction: localSettings.state.codeTapAction,
            )
        }
        return VaultItemMenuDecoratorViewGenerator(generator: tappable) { id, behaviour in
            tapHandler.menuActions(for: id, isEditing: behaviour != .normal)
        } perform: { action, id in
            try await tapHandler.perform(action, on: id)
        }
    }

    private var tapHandler: VaultItemTapHandler {
        VaultItemTapHandler(
            previewActionHandler: previewActionHandler,
            authenticationService: authenticationService,
            copy: { pasteboard.copy($0) },
            showDetails: { id in
                guard let item = dataModel.code(id: id) else { return }
                modal = .detail(id, item, nil)
            },
        )
    }

    private func newItemSheet(_ flow: CreateItemFlow, initialCode: OTPAuthCode? = nil) -> some View {
        NavigationStack(path: $navigationPath) {
            CreateItemFlowView(
                previewGenerator: viewGenerator,
                copyActionHandler: copyActionHandler,
                navigationPath: $navigationPath,
                flow: flow,
                initialCode: initialCode,
            )
        }
        .keepsToOnePageOfTheCrease()
    }

    /// Fills in a new code from a site's setup link, for the user to check and save. It's never saved for them, and
    /// never takes the place of an item that's being edited or made.
    private func openSetupLinkIfReady() {
        guard let link = setupLinks?.take() else { return }
        switch link.outcome(isEditingItem: isEditingItem) {
        case let .newCode(code):
            modal = .codeFromLink(code)
        case .ignored:
            presentToast(ToastValue(
                icon: Image(systemName: "pencil.circle.fill"),
                message: SetupLink.ignoredTitle,
            ))
            AccessibilityNotification.Announcement(SetupLink.ignoredMessage).post()
        case .unusable where modal != nil:
            // An alert can't show over the item's sheet.
            presentToast(ToastValue(icon: Image(systemName: "link"), message: SetupLink.unusableTitle))
        case .unusable:
            isShowingUnusableLink = true
        }
    }

    private var isEditingItem: Bool {
        switch modal {
        case .creatingItem, .codeFromLink: true
        case .detail: itemEditing.isEditing
        case nil: false
        }
    }

    private func openPendingItemDetailIfPossible() {
        guard let id = pendingOpenItemDetail,
              let item = dataModel.code(id: id)
        else { return }

        pendingOpenItemDetail = nil
        #if DEBUG
        // A screenshot scene opens an encrypted demo item as its password would, with the key it was decrypted with.
        if let decrypted = ScreenshotMode.decryptedItem, decrypted.decryptedItem.id == id {
            modal = .detail(id, decrypted.decryptedItem, decrypted.encryptionKey)
            return
        }
        #endif
        modal = .detail(id, item, nil)
    }
}
