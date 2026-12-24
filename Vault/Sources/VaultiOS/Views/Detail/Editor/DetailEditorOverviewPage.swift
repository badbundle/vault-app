import Foundation
import SwiftUI
import VaultFeed

/// The root of an existing item's editor: an overview of what can be changed, which pushes the step for each part of
/// the item onto the navigation stack it's in.
///
/// Cancel and Save are on the overview, and a step has Save too once something has changed, so one change doesn't need
/// a trip back.
struct DetailEditorOverviewPage<ViewModel: DetailViewModel, StepContent: View>: View {
    @Bindable var viewModel: ViewModel
    var kind: DetailEditorItemKind
    var identity: DetailEditorItemIdentity
    var hiddenNotice: VaultItemHiddenNotice?
    @Binding var isShowingDeleteConfirmation: Bool
    @ViewBuilder var stepContent: (DetailEditorStep) -> StepContent

    var body: some View {
        VaultItemCover(viewModel: viewModel, hiddenNotice: hiddenNotice) {
            Form {
                DetailEditorOverview(
                    kind: kind,
                    identity: identity,
                    steps: viewModel.editorFlow.steps,
                    summary: viewModel.editorSummary(for:),
                    open: viewModel.showEditorStep,
                    strings: viewModel.strings,
                    isShowingDeleteConfirmation: $isShowingDeleteConfirmation,
                    delete: viewModel.shouldShowDeleteButton ? { await viewModel.delete() } : nil,
                )
            }
        }
        .navigationTitle(viewModel.strings.title)
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(viewModel.editingModel.isDirty)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    viewModel.done()
                } label: {
                    Text(viewModel.strings.cancelEditsTitle)
                        .tint(.red)
                }
                .accessibilityIdentifier("detail.editor.cancel")
            }
            if !viewModel.isLocked {
                DetailEditorSaveItem(viewModel: viewModel)
            }
        }
        // Outside the cover, so a step stays open, covered by its own, while the item is locked or hidden.
        .navigationDestination(item: openStep) { step in
            DetailEditorStepPage(
                viewModel: viewModel,
                step: step,
                kind: kind,
                hiddenNotice: hiddenNotice,
                stepContent: stepContent,
            )
        }
    }

    private var openStep: Binding<DetailEditorStep?> {
        Binding {
            viewModel.editorFlow.currentStep
        } set: { step in
            if let step {
                viewModel.showEditorStep(step)
            } else {
                viewModel.goBackInEditor()
            }
        }
    }
}

/// A step of an existing item's editor, pushed from the overview.
struct DetailEditorStepPage<ViewModel: DetailViewModel, StepContent: View>: View {
    @Bindable var viewModel: ViewModel
    var step: DetailEditorStep
    var kind: DetailEditorItemKind
    var hiddenNotice: VaultItemHiddenNotice?
    @ViewBuilder var stepContent: (DetailEditorStep) -> StepContent

    var body: some View {
        VaultItemCover(viewModel: viewModel, hiddenNotice: hiddenNotice) {
            DetailEditorStepForm(step: step, kind: kind) {
                stepContent(step)
            }
        }
        .navigationTitle(viewModel.strings.title)
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(viewModel.editingModel.isDirty)
        .toolbar {
            if viewModel.editingModel.isDirty, !viewModel.isLocked {
                DetailEditorSaveItem(viewModel: viewModel)
            }
        }
    }
}

/// Saves the item, once something has changed and everything is valid.
struct DetailEditorSaveItem<ViewModel: DetailViewModel>: ToolbarContent {
    var viewModel: ViewModel

    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            AsyncButton {
                await viewModel.saveChanges()
            } label: {
                Text(viewModel.strings.saveEditsTitle)
                    .tint(.accentColor)
            } loading: {
                ProgressView()
            }
            .disabled(!viewModel.editingModel.isDirty || !viewModel.editingModel.isValid)
            .accessibilityIdentifier("detail.editor.save")
        }
    }
}
