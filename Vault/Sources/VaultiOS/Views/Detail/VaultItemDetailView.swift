import Foundation
import SwiftUI
import VaultFeed

/// The basis of a detail view with some of the editing state already bound to buttons etc.
///
/// Shows the item's badge with `contents` beneath it as cards. Edit opens the item's editor in a sheet over the page,
/// with an overview of what can be changed, which pushes a step from `editorStep` at a time. Cancel or Save closes the
/// sheet, back to the page.
///
/// If the item is already being edited when this is made, there's no page to go back to, so the editor is shown in the
/// page's place: a new item walks through the editor's steps, and an item opened from the feed to be edited gets the
/// overview, and closes once it's saved or cancelled.
///
/// A locked item shows no badge until it's unlocked: the lock stands in for the item, and says no more about it than
/// its tile in the feed does (a note's tile can hide its title).
@MainActor
struct VaultItemDetailView<ChildViewModel: DetailViewModel, ContentsView: View, EditorStepView: View>: View {
    @Bindable var viewModel: ChildViewModel
    @Binding var currentError: (any Error)?
    @Binding var isShowingDeleteConfirmation: Bool
    @Binding var navigationPath: NavigationPath
    var presentationMode: Binding<PresentationMode>?
    var editorKind: DetailEditorItemKind
    var editorIdentity: DetailEditorItemIdentity
    /// Covers the page and the editor with a notice that the item is hidden, while Vault isn't in the foreground or the
    /// screen is being recorded or shared.
    var hiddenNotice: VaultItemHiddenNotice?
    var contents: () -> ContentsView
    var editorStep: (DetailEditorStep) -> EditorStepView

    /// Whether the editor is shown in place of the page, as the item was being edited from the start.
    @State private var isEditorOnly: Bool
    @State private var isError = false
    @Environment(\.itemShown) private var itemShown
    @Environment(\.itemEditing) private var itemEditing

    init(
        viewModel: ChildViewModel,
        currentError: Binding<(any Error)?>,
        isShowingDeleteConfirmation: Binding<Bool>,
        navigationPath: Binding<NavigationPath>,
        presentationMode: Binding<PresentationMode>?,
        editorKind: DetailEditorItemKind,
        editorIdentity: DetailEditorItemIdentity,
        hiddenNotice: VaultItemHiddenNotice? = nil,
        @ViewBuilder contents: @escaping () -> ContentsView,
        @ViewBuilder editorStep: @escaping (DetailEditorStep) -> EditorStepView,
    ) {
        self.viewModel = viewModel
        _currentError = currentError
        _isShowingDeleteConfirmation = isShowingDeleteConfirmation
        _navigationPath = navigationPath
        self.presentationMode = presentationMode
        self.editorKind = editorKind
        self.editorIdentity = editorIdentity
        self.hiddenNotice = hiddenNotice
        self.contents = contents
        self.editorStep = editorStep
        _isEditorOnly = State(initialValue: viewModel.isInEditMode)
    }

    private func dismiss() {
        presentationMode?.wrappedValue.dismiss()
    }

    var body: some View {
        Group {
            if isEditorOnly {
                if viewModel.isInitialCreation {
                    newItemEditor
                } else {
                    existingItemEditor
                }
            } else {
                page
            }
        }
        .modifier(ErrorAlert(error: currentError, isPresented: $isError, isEnabled: !isEditorSheetPresented))
        .onReceive(viewModel.isFinishedPublisher()) {
            dismiss()
        }
        .onReceive(viewModel.didEncounterErrorPublisher()) { error in
            currentError = error
            isError = true
        }
        .onChange(of: viewModel.isInEditMode, initial: true) { _, isInEditMode in
            itemEditing?.isEditing = isInEditMode
        }
        .onChange(of: viewModel.isInEditMode) { _, isInEditMode in
            // Saved or cancelled, with no page to go back to. A new item says it's finished itself.
            if isEditorOnly, !isInEditMode, !viewModel.isInitialCreation {
                dismiss()
            }
        }
        .onChange(of: viewModel.isLocked, initial: true) { _, isLocked in
            if !isLocked, !viewModel.isInitialCreation {
                itemShown?()
            }
        }
    }

    // MARK: - Page

    private var page: some View {
        VaultItemCover(viewModel: viewModel, hiddenNotice: hiddenNotice, showsLocking: true) {
            Form {
                DetailItemBadgeSection(identity: editorIdentity)
                contents()
            }
        }
        .navigationTitle(viewModel.strings.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if viewModel.isLocked {
                cancelImmediatelyItem
            } else {
                // Only if this view is the root of the navigation stack should we show this action.
                // If it isn't, it implies going back to the original context is more likely the correct
                // action to take.
                if navigationPath.isEmpty {
                    startEditingItem
                }
                doneItem
            }
        }
        .sheet(isPresented: editorSheetBinding) {
            NavigationStack {
                existingItemEditor
            }
            .modifier(ErrorAlert(error: currentError, isPresented: $isError, isEnabled: isEditorSheetPresented))
            .keepsToOnePageOfTheCrease()
        }
    }

    private var isEditorSheetPresented: Bool {
        !isEditorOnly && viewModel.isInEditMode
    }

    /// Swiping the sheet away, which is only possible with nothing changed, stops editing as Cancel does.
    private var editorSheetBinding: Binding<Bool> {
        Binding {
            isEditorSheetPresented
        } set: { isPresented in
            // Once editing has stopped, `done` would close the page too.
            if !isPresented, viewModel.isInEditMode {
                viewModel.done()
            }
        }
    }

    // MARK: - Editor

    private var existingItemEditor: some View {
        DetailEditorOverviewPage(
            viewModel: viewModel,
            kind: editorKind,
            identity: editorIdentity,
            hiddenNotice: hiddenNotice,
            isShowingDeleteConfirmation: $isShowingDeleteConfirmation,
            stepContent: editorStep,
        )
    }

    private var newItemEditor: some View {
        VaultItemCover(viewModel: viewModel, hiddenNotice: hiddenNotice) {
            DetailEditorView(viewModel: viewModel, kind: editorKind, stepContent: editorStep)
        }
        .navigationTitle(viewModel.strings.title)
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(viewModel.editingModel.isDirty)
        .toolbar {
            if viewModel.isLocked {
                cancelImmediatelyItem
            } else {
                if navigationPath.isEmpty {
                    cancelImmediatelyItem
                }
                if viewModel.editingModel.isDirty {
                    DetailEditorSaveItem(viewModel: viewModel)
                }
            }
        }
    }

    // MARK: - Toolbar

    private var startEditingItem: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                viewModel.startEditing()
            } label: {
                Text(viewModel.strings.startEditingTitle)
                    .tint(.accentColor)
            }
            .accessibilityIdentifier("detail.edit")
        }
    }

    private var doneItem: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button {
                viewModel.done()
            } label: {
                Text(viewModel.strings.doneEditingTitle)
                    .tint(.accentColor)
            }
            .accessibilityIdentifier("detail.done")
        }
    }

    /// Closes the item without saving, whatever the view model's state.
    private var cancelImmediatelyItem: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                dismiss()
            } label: {
                Text(viewModel.strings.cancelEditsTitle)
                    .tint(.red)
            }
        }
    }
}

/// Says that saving or deleting the item failed.
///
/// The page and the editor's sheet each have one, and only the one on top is enabled: the page can't show an alert
/// while the sheet covers it.
private struct ErrorAlert: ViewModifier {
    var error: (any Error)?
    @Binding var isPresented: Bool
    var isEnabled: Bool

    func body(content: Content) -> some View {
        content
            .alert(
                localized(key: "action.error.title"),
                isPresented: Binding { isPresented && isEnabled } set: { isPresented = $0 },
                presenting: error,
            ) { _ in
                Button(localized(key: "action.error.confirm.title"), role: .cancel) {}
            } message: { error in
                Text(error.localizedDescription)
            }
    }
}
