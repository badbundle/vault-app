import SwiftUI
import VaultFeed
import VaultMacShared
import VaultSettings

/// The main window, once Vault is unlocked: the sidebar, the list of items with their live codes, and the open item's
/// page, as Apple's Passwords app lays out the Mac's (docs/mac-app.md, decision 6).
struct VaultMacMainView: View {
    @State private var isConfirmingChangesToADamagedVault = false
    @State private var feed: VaultMacFeedModel
    var localSettings: LocalSettings
    var authentication: DeviceAuthenticationService
    var keyDeriverFactory: any VaultKeyDeriverFactory
    var externalRequests: ExternalRequestInbox

    /// Goes up each time Find (⌘F) asks for the search field.
    @State private var searchFocusRequest = 0
    /// The Backups page that's open, while Backups is chosen in the sidebar.
    @State private var backupsPage: VaultMacBackupsPage? = Self.initialBackupsPage
    private var backupServices: VaultMacBackupServices {
        .live
    }

    /// The item editor that's open, if one is.
    @State private var editorRequest: VaultMacEditorRequest? = Self.initialEditorRequest
    /// The item that's asking whether to delete it, if one is.
    @State private var pendingDeletion: VaultItem.Metadata?
    @State private var deletionProblem: String?
    @State private var isShowingUnusableLink = false
    /// What was opened in Vault while an item was being edited, to say so over the editor.
    @State private var ignoredRequest: ExternalRequest?
    @Environment(\.vaultMacItemPreviews) private var previews
    @Environment(\.vaultMacCopy) private var copy

    init(
        feed: VaultMacFeedModel,
        localSettings: LocalSettings,
        authentication: DeviceAuthenticationService,
        keyDeriverFactory: any VaultKeyDeriverFactory,
        externalRequests: ExternalRequestInbox,
    ) {
        _feed = State(initialValue: feed)
        self.localSettings = localSettings
        self.authentication = authentication
        self.keyDeriverFactory = keyDeriverFactory
        self.externalRequests = externalRequests
    }

    private var dataModel: VaultDataModel {
        feed.dataModel
    }

    private static var initialBackupsPage: VaultMacBackupsPage? {
        #if DEBUG
        VaultMacScreenshotMode.backupsPage
        #else
        nil
        #endif
    }

    private static var initialEditorRequest: VaultMacEditorRequest? {
        #if DEBUG
        VaultMacScreenshotMode.editorRequest
        #else
        nil
        #endif
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } content: {
            if feed.showsItems {
                list
                    .navigationSplitViewColumnWidth(min: 260, ideal: 320)
            } else {
                VaultMacBackupsList(selection: $backupsPage, services: backupServices)
                    .navigationSplitViewColumnWidth(min: 260, ideal: 320)
            }
        } detail: {
            if !feed.showsItems {
                VaultMacBackupsDetail(page: backupsPage, services: backupServices)
            } else if let item = feed.selectedItem {
                VaultMacItemDetailView(
                    item: item,
                    tags: dataModel.allTags.filter { item.metadata.tags.contains($0.id) },
                    authentication: authentication,
                    keyDeriverFactory: keyDeriverFactory,
                    itemStore: dataModel,
                )
                .id(item.id)
            } else {
                ContentUnavailableView("No Item Selected", systemImage: "key.horizontal")
            }
        }
        .task {
            await feed.load()
        }
        .onChange(of: dataModel.itemsSearchQuery) {
            Task { await feed.reloadItems() }
        }
        .onChange(of: dataModel.itemsFilteringByTags) {
            Task { await feed.reloadItems() }
        }
        .sheet(item: $editorRequest) { request in
            VaultMacEditorSheet(
                request: request,
                dataModel: dataModel,
                keyDeriverFactory: keyDeriverFactory,
                localSettings: localSettings,
                close: { editorRequest = nil },
            )
            .alert(
                ExternalRequest.ignoredTitle,
                isPresented: Binding(get: { ignoredRequest != nil }, set: {
                    if !$0 {
                        ignoredRequest = nil
                    }
                }),
                presenting: ignoredRequest,
            ) { _ in
                Button("OK") {}
            } message: { request in
                Text(request.ignoredMessage)
            }
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: VaultMacScreenshotMode.closeSheets)) { _ in
            editorRequest = nil
        }
        #endif
        .onChange(of: externalRequests.ready, initial: true) { openExternalRequestIfReady() }
        .alert(SetupLink.unusableTitle, isPresented: $isShowingUnusableLink) {
            Button("OK") {}
        } message: {
            Text(SetupLink.unusableMessage)
        }
        .environment(\.vaultMacEdit, openEditor)
        .environment(\.vaultMacDelete, VaultMacDeleteAction { pendingDeletion = $0 })
        // There's no undo and no history: once deleted, an item is gone (C6).
        .confirmationDialog(
            "Delete This Item?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: {
                if !$0 {
                    pendingDeletion = nil
                }
            }),
            presenting: pendingDeletion,
        ) { metadata in
            Button("Delete", role: .destructive) {
                Task { await delete(metadata) }
            }
        } message: { _ in
            Text("It's deleted from Vault at once, and can't be brought back.")
        }
        .alert(
            "Vault Couldn't Delete the Item",
            isPresented: Binding(get: { deletionProblem != nil }, set: {
                if !$0 {
                    deletionProblem = nil
                }
            }),
        ) {
            Button("OK") {}
        } message: {
            Text(deletionProblem ?? "")
        }
        .focusedSceneValue(\.vaultMacFindAction, VaultMacMenuAction { searchFocusRequest += 1 })
        .focusedSceneValue(\.vaultMacCopyCodeAction, copySelectedCode)
        .focusedSceneValue(\.vaultMacNewItemAction, editorRequest == nil ? openEditor : nil)
    }

    private var sidebar: some View {
        List(selection: $feed.sidebarSelection) {
            Section {
                Label("Items", systemImage: "key.horizontal.fill")
                    .tag(VaultMacSidebarItem.items)
                    .accessibilityIdentifier("sidebar.items")
            }
            if dataModel.allTags.isNotEmpty {
                Section("Tags") {
                    ForEach(dataModel.allTags) { tag in
                        Label(tag.name, systemImage: "tag.fill")
                            .tag(VaultMacSidebarItem.tag(tag.id))
                    }
                }
            }
            Section {
                Label("Backups", systemImage: "externaldrive.fill")
                    .tag(VaultMacSidebarItem.backups)
                    .accessibilityIdentifier("sidebar.backups")
            }
        }
        .listStyle(.sidebar)
    }

    private func delete(_ metadata: VaultItem.Metadata) async {
        do {
            try await dataModel.delete(itemID: metadata.id)
        } catch {
            deletionProblem = error.localizedDescription
        }
    }

    /// Shows what another app or a web page opened Vault for: a new code filled in from a site's setup link, or codes
    /// from another app to choose from. Nothing is saved until the user says so, and none of it takes the place of an
    /// item that's being edited or made.
    private func openExternalRequestIfReady() {
        guard let request = externalRequests.take() else { return }
        switch request.outcome(isEditingItem: editorRequest != nil) {
        case let .newCode(code): editorRequest = .newCodeFromLink(code)
        case let .importCodes(token): editorRequest = .importCodes(token: token)
        case .ignored: ignoredRequest = request
        case .unusableLink: isShowingUnusableLink = true
        }
    }

    private var openEditor: VaultMacEditAction {
        VaultMacEditAction { request in
            editorRequest = request
        }
    }

    /// Copies the open item's code: Copy (⌘C) while no text has focus.
    private var copySelectedCode: VaultMacMenuAction? {
        guard feed.showsItems, let item = feed.selectedItem, let code = previews?.code(for: item),
              let action = code.pasteboardCopyText, let copy
        else { return nil }
        return VaultMacMenuAction {
            Task { _ = await copy(action) }
        }
    }

    private var list: some View {
        List(dataModel.items, selection: $feed.selectedItemID) { item in
            VaultMacItemRow(
                item: item,
                showsNextCode: localSettings.state.showsNextCode,
                copiesOnClick: localSettings.state.codeTapAction == .copy,
            )
            .tag(item.id)
        }
        .vaultMacItemRowHeight()
        .safeAreaInset(edge: .top) {
            if let unreadable = dataModel.unreadableRecords {
                VStack(alignment: .leading, spacing: 6) {
                    Label {
                        Text(unreadable.summary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    if !dataModel.allowsRemovingTheCopySetAside {
                        Button("Allow Changes…") {
                            isConfirmingChangesToADamagedVault = true
                        }
                        .accessibilityIdentifier("feed.unreadable-records.allow-changes")
                    }
                }
                .confirmationDialog(
                    "Allow changes to this vault?",
                    isPresented: $isConfirmingChangesToADamagedVault,
                ) {
                    Button("Allow Changes", role: .destructive) {
                        Task { await dataModel.allowRemovingTheCopySetAside() }
                    }
                } message: {
                    Text(
                        "Restoring a backup, or changing or deleting anything in this vault, removes the copy set aside, with what couldn't be read in it.",
                    )
                }
                .font(.callout)
                .padding(10)
                .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))
                .padding(8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("feed.unreadable-records")
            }
        }
        .overlay {
            if dataModel.items.isEmpty {
                VaultMacEmptyItemsView(isSearching: dataModel.isSearching, offersNewItems: dataModel.looksEmpty) {
                    editorRequest = $0
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    VaultMacNewItemButtons { editorRequest = $0 }
                } label: {
                    Label("New Item", systemImage: "plus")
                }
                .help("New Item")
                .accessibilityIdentifier("feed.new-item")
            }
            ToolbarItem(placement: .automatic) {
                // A field of Vault's own rather than `searchable`'s, so it edits as every other field does (G52).
                VaultMacSearchField(
                    text: Bindable(dataModel).itemsSearchQuery,
                    focusRequest: searchFocusRequest,
                    copyText: VaultMacFieldEditor.copyToVaultClipboard,
                )
                .frame(width: 200)
            }
        }
        .accessibilityIdentifier("feed")
    }
}

extension FocusedValues {
    /// Focuses the main window's search field: Find (⌘F).
    @Entry var vaultMacFindAction: VaultMacMenuAction?
    /// Copies the open item's code: Copy (⌘C) while no text has focus.
    @Entry var vaultMacCopyCodeAction: VaultMacMenuAction?
}

/// Something a menu command does in the window that has focus.
@MainActor
struct VaultMacMenuAction {
    var perform: @MainActor () -> Void

    func callAsFunction() {
        perform()
    }
}
