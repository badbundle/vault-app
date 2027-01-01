import Foundation
import SwiftUI
import VaultFeed
import VaultSettings

/// Makes a Split Backup: three printed sheets, any two of which open a backup in place of typing its password.
///
/// The backup password has to be typed here, as passing Face ID must never be enough to print it
/// (`SplitBackupCreateViewModel`).
@MainActor
struct SplitBackupView: View {
    @State private var viewModel: SplitBackupCreateViewModel
    @State private var makingTask: Task<Void, Never>?
    @State private var isConfirmingLeave = false
    @FocusState private var isPasswordFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(viewModel: SplitBackupCreateViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            Form {
                switch viewModel.permissionState {
                case .undetermined:
                    authenticateSection(isError: false)
                case .denied:
                    authenticateSection(isError: true)
                case .unavailable:
                    PasscodeRequiredSection(message: "Set up a passcode on this device to make a Split Backup.")
                case .allowed:
                    if case let .made(sheets) = viewModel.state {
                        SplitBackupSheetsSections(viewModel: sheets)
                    } else {
                        headerSection
                        passwordSection
                        noteSection
                        makeSection
                        limitsSection
                    }
                }
            }
            .navigationTitle(Text("Split Backup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .interactiveDismissDisabled(viewModel.state != .entering)
        .animation(.snappy, value: viewModel.state)
        .sensoryFeedback(.success, trigger: madeSheets != nil) { _, isMade in isMade }
        .task { await viewModel.onAppear() }
        .onDisappear {
            makingTask?.cancel()
            viewModel.didDisappear()
        }
        .onChange(of: viewModel.permissionState) { _, newValue in
            if newValue == .allowed {
                isPasswordFocused = true
            }
        }
        .onChange(of: viewModel.failedAttemptCount) {
            if let error = viewModel.error {
                AccessibilityNotification.Announcement(error.userTitle).post()
            }
            isPasswordFocused = true
        }
    }

    private var madeSheets: SplitBackupSheetsViewModel? {
        if case let .made(sheets) = viewModel.state {
            sheets
        } else {
            nil
        }
    }

    private var isChecking: Bool {
        viewModel.state == .checking
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let madeSheets {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    if madeSheets.areAllSaved {
                        dismiss()
                    } else {
                        isConfirmingLeave = true
                    }
                } label: {
                    Text("Done")
                }
                .confirmationDialog(
                    Text("You Haven't Saved All Three Sheets"),
                    isPresented: $isConfirmingLeave,
                    titleVisibility: .visible,
                ) {
                    Button("Leave Anyway", role: .destructive) { dismiss() }
                } message: {
                    Text("Vault doesn't keep them. You can make a new set, but its sheets won't work with these.")
                }
            }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                // Enabled while the password is checked, as it's the only way out of it.
                Button {
                    makingTask?.cancel()
                    dismiss()
                } label: {
                    Text("Cancel")
                        .tint(.red)
                }
            }
        }
    }

    // MARK: - Sections

    private func authenticateSection(isError: Bool) -> some View {
        Section {
            FormActionRow("Authenticate", systemImage: "key.horizontal.fill") {
                await viewModel.onAppear()
            }
        } header: {
            Text(isError ? "Authentication Failed" : "Locked")
        } footer: {
            Text(
                isError
                    ? "Unable to verify your identity. Please try again."
                    : "Authenticate to make a Split Backup.",
            )
            .foregroundStyle(isError ? Color.red : Color.secondary)
        }
    }

    private var headerSection: some View {
        Section {
            BackupHeroHeader(
                title: "Three Sheets, Any Two Open It",
                subtitle: "Print your backup password split over three sheets. Any two open your backups. One on its own opens nothing. The sheets aren't a backup, so keep those too.",
                systemImage: "square.split.1x2.fill",
                color: .accentColor,
                iconSize: 56,
            )
        }
    }

    private var passwordSection: some View {
        Section {
            LabeledTextField(
                "Backup Password",
                text: $viewModel.enteredPassword,
                kind: .secure(),
                status: viewModel.error == nil ? .none : .error(),
            )
            .secretTextInput(.verbatim)
            .focused($isPasswordFocused)
            .submitLabel(.done)
            .onSubmit { isPasswordFocused = false }
            .disabled(isChecking)
            .wrongPasswordFeedback(trigger: viewModel.failedAttemptCount)
        } footer: {
            if let problem = viewModel.passwordProblem ?? viewModel.error?.userTitle {
                Label(problem, systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red)
            } else {
                Text("Type the backup password that's set now. Vault doesn't keep it, so it can't fill it in.")
            }
        }
    }

    private var noteSection: some View {
        Section {
            TextField("Private Note", text: $viewModel.note, axis: .vertical)
                .lineLimit(3 ... 8)
                .secretTextInput(.prose)
                .disabled(isChecking)
        } header: {
            Text("Private Note")
        } footer: {
            if let problem = viewModel.noteProblem {
                Text(problem)
                    .foregroundStyle(.red)
            } else {
                Text(
                    "Optional. Anyone with two sheets can read it. Items with a password of their own stay locked, so you could say here where to find those passwords.",
                )
            }
        }
    }

    private var makeSection: some View {
        Section {
            Picker("Paper Size", selection: $viewModel.paperSize) {
                ForEach(BackupCreatePDFViewModel.Size.splitBackupSizes) { size in
                    Text(size.localizedTitle).tag(size)
                }
            }
            .disabled(isChecking)
            FormActionRow("Make Sheets", systemImage: "doc.on.doc.fill") {
                make()
            }
            .disabled(!viewModel.canMakeSheets)
        } footer: {
            if isChecking {
                HStack(alignment: .center, spacing: 4) {
                    ProgressView()
                    Text("Checking your password. This can take up to a minute.")
                }
            }
        }
    }

    private var limitsSection: some View {
        Section {
            HelpQuestionLink(question: "What should I know about a Split Backup?") {
                SettingsDocumentView(title: "Split Backup", content: FAQSplitBackupFileContent())
            }
        }
    }

    private func make() {
        guard viewModel.canMakeSheets else { return }
        isPasswordFocused = false
        makingTask?.cancel()
        makingTask = Task { await viewModel.makeSheets() }
    }
}

/// The sheets that were made, to print or save one at a time.
@MainActor
struct SplitBackupSheetsSections: View {
    @State var viewModel: SplitBackupSheetsViewModel

    var body: some View {
        Section {
            BackupHeroHeader(
                title: viewModel.areAllSaved ? "All Three Saved" : "Print Each Sheet",
                subtitle: viewModel.areAllSaved
                    ? "Keep each in a different place, or with a different person."
                    : "Printing keeps them off your devices. If you save them, don't keep two in the same place.",
                systemImage: viewModel.areAllSaved ? "checkmark.circle.fill" : "printer.fill",
                color: viewModel.areAllSaved ? .green : .accentColor,
                iconSize: 56,
            ) {
                Text("Set \(viewModel.setCode)")
                    .font(.body.monospaced().weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }

        Section {
            ForEach(viewModel.sheets) { sheet in
                FormActionRow(
                    "Print or Save Sheet \(sheet.id)",
                    subtitle: sheet.isSaved ? "Done" : nil,
                    systemImage: sheet.isSaved ? "checkmark.circle.fill" : "\(sheet.id).circle",
                    color: sheet.isSaved ? .green : .accentColor,
                    kind: .disclosure,
                    actionOptions: [],
                ) {
                    viewModel.share(sheetID: sheet.id)
                }
                .accessibilityIdentifier("split-backup.sheet-\(sheet.id)")
            }
        } footer: {
            if let error = viewModel.shareError {
                Text(error.userDescription ?? error.userTitle)
                    .foregroundStyle(.red)
            } else {
                Text("Each is shared on its own, so no file ever has two. Vault keeps none of them.")
            }
        }
        .animation(.default, value: viewModel.sheets)
        // On a row and not the section: a section repeats what's chained on it for each of its rows.
        Section {
            FormRow(image: Image(systemName: "doc.text.magnifyingglass"), color: .secondary, style: .standard) {
                TextAndSubtitle(
                    title: "Test them",
                    subtitle: "In Check a Backup, choose a backup, then Use Split Backup, and scan two sheets.",
                )
            }
            .accessibilityElement(children: .combine)
            .shareSheet(
                item: viewModel.fileBeingShared?.url,
                excludedActivityTypes: BackupSavePDFView.excludedShareActivities,
            ) { completed in
                viewModel.shareSheetFinished(completed: completed)
            }
        }
    }
}
