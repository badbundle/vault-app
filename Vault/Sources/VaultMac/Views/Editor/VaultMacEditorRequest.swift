import SwiftUI
import VaultCore
import VaultFeed
import VaultSettings

/// What an editor sheet is open for: a new item of a kind, codes from another app, an existing item, decrypted if it's
/// encrypted, or checking a written copy of one.
enum VaultMacEditorRequest: Identifiable {
    case newCode
    /// A new code, filled in from a site's setup link.
    case newCodeFromLink(OTPAuthCode)
    /// Codes that another app sent, to choose from.
    case importCodes(token: UUID)
    case newNote
    case newRecoveryPhrase
    case newPrivateKey
    case editCode(OTPAuthCode, VaultItem.Metadata)
    case editNote(SecureNote, VaultItem.Metadata, DerivedEncryptionKey?)
    case editRecoveryPhrase(RecoveryPhrase, VaultItem.Metadata, DerivedEncryptionKey)
    case editPrivateKey(PrivateKey, VaultItem.Metadata, DerivedEncryptionKey)
    case checkWrittenCopy(WrittenCopyCheckViewModel.Original)

    var id: String {
        switch self {
        case .newCode: "new-code"
        case .newCodeFromLink: "new-code-from-link"
        case let .importCodes(token): "import-codes-\(token)"
        case .newNote: "new-note"
        case .newRecoveryPhrase: "new-recovery-phrase"
        case .newPrivateKey: "new-private-key"
        case let .editCode(_, metadata),
             let .editNote(_, metadata, _),
             let .editRecoveryPhrase(_, metadata, _),
             let .editPrivateKey(_, metadata, _):
            metadata.id.id.uuidString
        case .checkWrittenCopy: "check-written-copy"
        }
    }
}

/// Opens an editor sheet: the main window's, for an item's page or the New Item menu.
@MainActor
struct VaultMacEditAction {
    var perform: @MainActor (VaultMacEditorRequest) -> Void

    func callAsFunction(_ request: VaultMacEditorRequest) {
        perform(request)
    }
}

extension EnvironmentValues {
    @Entry var vaultMacEdit: VaultMacEditAction?
}

extension FocusedValues {
    /// Opens a new item's editor: New Recovery Phrase (⌘N), New Private Key, New Note (⇧⌘N) and New Code.
    @Entry var vaultMacNewItemAction: VaultMacEditAction?
}

/// The editor sheet for a request, on the shared editors' view models.
struct VaultMacEditorSheet: View {
    var request: VaultMacEditorRequest
    var dataModel: VaultDataModel
    var keyDeriverFactory: any VaultKeyDeriverFactory
    var localSettings: LocalSettings
    var close: () -> Void

    var body: some View {
        let adapter = VaultDataModelEditorAdapter(dataModel: dataModel, keyDeriverFactory: keyDeriverFactory)
        let defaults = NewItemDefaults(
            lockNewItems: localSettings.state.lockNewItems,
            showNewCodesInQuickType: localSettings.state.showNewCodesInQuickType,
        )
        switch request {
        case .newCode:
            VaultMacCodeEditor(
                viewModel: .init(mode: .creating(defaults: defaults), dataModel: dataModel, editor: adapter),
                close: close,
            )
        case let .newCodeFromLink(code):
            VaultMacCodeEditor(
                viewModel: .init(
                    mode: .creating(initialCode: code, defaults: defaults),
                    dataModel: dataModel,
                    editor: adapter,
                ),
                close: close,
            )
        case let .importCodes(token):
            VaultMacCredentialExchangeImportView(
                viewModel: .init(token: token, dataModel: dataModel, editor: adapter, defaults: defaults),
                close: close,
            )
        case let .editCode(code, metadata):
            VaultMacCodeEditor(
                viewModel: .init(mode: .editing(code: code, metadata: metadata), dataModel: dataModel, editor: adapter),
                close: close,
            )
        case .newNote:
            VaultMacNoteEditor(
                viewModel: .init(mode: .creating(defaults: defaults), dataModel: dataModel, editor: adapter),
                close: close,
            )
        case let .editNote(note, metadata, key):
            VaultMacNoteEditor(
                viewModel: .init(
                    mode: .editing(note: note, metadata: metadata, existingKey: key),
                    dataModel: dataModel,
                    editor: adapter,
                ),
                close: close,
            )
        case .newRecoveryPhrase:
            VaultMacRecoveryPhraseEditor(
                viewModel: .init(mode: .creating, dataModel: dataModel, editor: adapter),
                close: close,
            )
        case let .editRecoveryPhrase(phrase, metadata, key):
            VaultMacRecoveryPhraseEditor(
                viewModel: .init(
                    mode: .editing(phrase: phrase, metadata: metadata, existingKey: key),
                    dataModel: dataModel,
                    editor: adapter,
                ),
                close: close,
            )
        case .newPrivateKey:
            VaultMacPrivateKeyEditor(
                viewModel: .init(mode: .creating, dataModel: dataModel, editor: adapter),
                close: close,
            )
        case let .editPrivateKey(privateKey, metadata, key):
            VaultMacPrivateKeyEditor(
                viewModel: .init(
                    mode: .editing(key: privateKey, metadata: metadata, existingKey: key),
                    dataModel: dataModel,
                    editor: adapter,
                ),
                close: close,
            )
        case let .checkWrittenCopy(original):
            VaultMacWrittenCopyCheckView(viewModel: .init(original: original), close: close)
        }
    }
}

/// The open item's Edit and Delete buttons, on its page. While its page shows it, they're the Item menu's Edit Item
/// (⌘E) and Delete Item (⌘⌫) too, so neither works on an item whose page is locked.
struct VaultMacItemPageButtons: View {
    var request: VaultMacEditorRequest
    var metadata: VaultItem.Metadata
    @Environment(\.vaultMacEdit) private var edit
    @Environment(\.vaultMacDelete) private var delete

    var body: some View {
        HStack {
            Button("Edit") {
                edit?(request)
            }
            .disabled(edit == nil)
            .accessibilityIdentifier("detail.edit")
        }
        .focusedSceneValue(\.vaultMacItemActions, actions)
    }

    private var actions: VaultMacItemMenuActions? {
        guard let edit, let delete else { return nil }
        return VaultMacItemMenuActions(
            edit: VaultMacMenuAction { edit(request) },
            delete: VaultMacMenuAction { delete(metadata) },
        )
    }
}

/// What the Item menu does to the open item.
@MainActor
struct VaultMacItemMenuActions {
    var edit: VaultMacMenuAction
    var delete: VaultMacMenuAction
}

/// Asks whether to delete an item, then deletes it: the main window's, for the Item menu.
@MainActor
struct VaultMacDeleteAction {
    var perform: @MainActor (VaultItem.Metadata) -> Void

    func callAsFunction(_ metadata: VaultItem.Metadata) {
        perform(metadata)
    }
}

extension EnvironmentValues {
    @Entry var vaultMacDelete: VaultMacDeleteAction?
}

extension FocusedValues {
    /// Edit Item and Delete Item, for the item whose page shows it.
    @Entry var vaultMacItemActions: VaultMacItemMenuActions?
}
