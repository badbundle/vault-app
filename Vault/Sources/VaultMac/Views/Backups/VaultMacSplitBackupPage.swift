import AppKit
import ImageTools
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import VaultBackup
import VaultFeed
import VaultMacShared

/// Makes a Split Backup: three printed sheets, any two of which open a backup in place of typing its password. The
/// backup password has to be typed here, as on iOS: Touch ID is never enough to print it.
struct VaultMacSplitBackupPage: View {
    @State var viewModel: SplitBackupCreateViewModel
    /// Whether a backup password is set, as there's nothing to split without one.
    var hasBackupPassword: Bool
    var setUpPassword: () -> Void
    var saver = VaultMacSplitBackupSaver()

    @State private var making: Task<Void, Never>?

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: hasBackupPassword) {
                if hasBackupPassword {
                    await viewModel.onAppear()
                }
            }
            // Only kept while the page is open.
            .onDisappear {
                making?.cancel()
                viewModel.didDisappear()
            }
    }

    @ViewBuilder
    private var content: some View {
        if !hasBackupPassword {
            VaultMacBackupNotice(
                systemImage: "lock.shield",
                title: "Set Up a Backup Password",
                message: "A Split Backup opens your backups in place of your backup password, so you'll need to set one up first.",
                action: ("Set Up Backup Password…", setUpPassword),
            )
        } else {
            switch viewModel.permissionState {
            case .allowed:
                if case let .made(sheets) = viewModel.state {
                    VaultMacSplitBackupSheets(viewModel: sheets, saver: saver)
                } else {
                    form
                }
            case .undetermined:
                ProgressView()
            case .denied:
                VaultMacBackupNotice(
                    systemImage: "key.horizontal",
                    title: "Authenticate",
                    message: "Use Touch ID or your Mac's password to make a Split Backup.",
                    action: ("Authenticate", { Task { await viewModel.onAppear() } }),
                )
            case .unavailable:
                VaultMacBackupNotice(
                    systemImage: "lock.slash",
                    title: "Set Up a Mac Password",
                    message: "Making a Split Backup needs Touch ID or your Mac's login password.",
                )
            }
        }
    }

    private var isChecking: Bool {
        viewModel.state == .checking
    }

    private var form: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Three sheets, any two open it")
                        .font(.headline)
                    Text(
                        "Print your backup password split over three sheets. Any two open your backups. One on its own opens nothing. The sheets aren't a backup, so keep those too.",
                    )
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            Section {
                VaultMacSecureField(
                    "Backup Password",
                    text: $viewModel.enteredPassword,
                    identifier: "backups.split.password",
                )
                .disabled(isChecking)
            } footer: {
                Text(viewModel.passwordProblem ?? viewModel.error?.userTitle
                    ?? "Type the backup password that's set now. Vault doesn't keep it, so it can't fill it in.")
                    .font(.footnote)
                    .foregroundStyle(viewModel.error == nil && viewModel.passwordProblem == nil
                        ? AnyShapeStyle(.secondary)
                        : AnyShapeStyle(.red))
                    .accessibilityIdentifier("backups.split.hint")
            }
            Section {
                LabeledContent("Private Note") {
                    VaultMacTextEditor(
                        text: $viewModel.note,
                        accessibilityLabel: "Private Note",
                        identifier: "backups.split.note",
                    )
                    .frame(height: 80)
                }
                .disabled(isChecking)
            } footer: {
                Text(viewModel.noteProblem
                    ??
                    "Optional. Anyone with two sheets can read it. Items with a password of their own stay locked, so you could say here where to find those passwords.")
                    .font(.footnote)
                    .foregroundStyle(viewModel.noteProblem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            }
            Section {
                Picker("Paper Size", selection: $viewModel.paperSize) {
                    ForEach(BackupCreatePDFViewModel.Size.splitBackupSizes) { size in
                        Text(size.localizedTitle).tag(size)
                    }
                }
                .disabled(isChecking)
                HStack {
                    if isChecking {
                        ProgressView()
                            .controlSize(.small)
                        Text("Checking your password. This can take up to a minute.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Make Sheets") {
                        making?.cancel()
                        making = Task { await viewModel.makeSheets() }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!viewModel.canMakeSheets)
                    .accessibilityIdentifier("backups.split.make")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The sheets that were made, to print or save one at a time.
struct VaultMacSplitBackupSheets: View {
    var viewModel: SplitBackupSheetsViewModel
    var saver: VaultMacSplitBackupSaver

    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(viewModel.areAllSaved ? "All three saved" : "Print each sheet")
                        .font(.headline)
                    Text(viewModel.areAllSaved
                        ? "Keep each in a different place, or with a different person."
                        : "Printing keeps them off your devices. If you save them, don't keep two in the same place.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Set \(viewModel.setCode)")
                        .font(.body.monospaced().weight(.semibold))
                }
                .accessibilityElement(children: .combine)
            }
            Section {
                ForEach(viewModel.sheets) { sheet in
                    HStack {
                        Label("Sheet \(sheet.id)", systemImage: sheet.isSaved ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(sheet.isSaved ? AnyShapeStyle(.green) : AnyShapeStyle(.primary))
                            .accessibilityValue(sheet.isSaved ? Text("Done") : Text(verbatim: ""))
                        Spacer()
                        Button("Print…") { keep(sheet, with: saver.printOnPaper) }
                            .accessibilityIdentifier("backups.split.print-\(sheet.id)")
                        Button("Save…") {
                            keep(sheet) { try saver.save($0, named: viewModel.fileName(sheetID: sheet.id)) }
                        }
                        .accessibilityIdentifier("backups.split.save-\(sheet.id)")
                    }
                }
            } footer: {
                Text(problem
                    ??
                    "Each is printed or saved on its own, so no file ever has two. Vault keeps none of them, and they're gone when you leave this page. To test them, use Check a Backup.")
                    .font(.footnote)
                    .foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            }
        }
        .formStyle(.grouped)
    }

    private func keep(_ sheet: SplitBackupSheetsViewModel.Sheet, with keep: (PDFDocument) throws -> Bool) {
        do {
            if try keep(viewModel.makePDF(sheetID: sheet.id)) {
                viewModel.didSave(sheetID: sheet.id)
            }
            problem = nil
        } catch {
            problem = "Vault couldn't save the sheet there. Choose another place and try again."
        }
    }
}

/// Prints or saves one sheet, and says whether it was.
@MainActor
struct VaultMacSplitBackupSaver {
    /// Runs the print panel, and says whether it printed. The system's, unless a test's.
    var runPrint: @MainActor (PDFDocument) -> Bool = VaultMacBackupPDFSaver.runPrintPanel
    /// Asks where to save a file with this name. The save panel, unless a test's.
    var chooseDestination: @MainActor (String) -> URL? = Self.runSavePanel

    func printOnPaper(_ document: PDFDocument) -> Bool {
        runPrint(document)
    }

    func save(_ document: PDFDocument, named name: String) throws -> Bool {
        guard let url = chooseDestination(name) else { return false }
        guard let data = document.dataRepresentation() else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
        return true
    }

    static func runSavePanel(name: String) -> URL? {
        let panel = NSSavePanel()
        VaultMacPanels.prepare(panel)
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// Reads two sheets of a Split Backup from the pictures or PDFs of them the user chooses, as the Mac app doesn't use
/// the
/// camera (G90).
struct VaultMacSplitBackupReader: View {
    var handler: SplitBackupScanningHandler
    var didRead: (SplitBackupContents) -> Void
    var cancel: () -> Void
    /// The text of the QR codes in the files the user chose, or `nil` if they chose none.
    var chooseFiles: @MainActor () async -> [String]? = Self.runOpenPanel

    @State private var foundNothing = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    if let number = handler.scannedSheetNumber {
                        HStack {
                            Label("Sheet \(number), set \(handler.setCode ?? "")", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Spacer()
                            Button("Start Again") {
                                foundNothing = false
                                handler.startAgain()
                            }
                        }
                    }
                    Button(handler.hasPartialState ? "Choose One More…" : "Choose Sheets…") {
                        Task { await choose() }
                    }
                    .accessibilityIdentifier("backups.split.choose")
                    if let problem {
                        Text(problem)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("backups.split.problem")
                    }
                } header: {
                    Text("Use Split Backup")
                } footer: {
                    Text(
                        "Choose pictures or PDFs of any two of the three sheets. If you take pictures of them, delete the pictures afterwards.",
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 440, height: 300)
    }

    private var problem: String? {
        foundNothing ? "There's no QR code in that." : handler.problem?.explanation
    }

    private func choose() async {
        guard let codes = await chooseFiles() else { return }
        foundNothing = codes.isEmpty
        for code in codes {
            if case let .endScanning(.dataRetrieved(contents)) = handler.decode(data: code) {
                didRead(contents)
                return
            }
        }
    }

    static func runOpenPanel() async -> [String]? {
        let panel = NSOpenPanel()
        VaultMacPanels.prepare(panel)
        panel.allowedContentTypes = [.pdf, .image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose two sheets of a Split Backup."
        guard await panel.begin() == .OK else { return nil }
        let urls = panel.urls
        // Off the main actor, as finding the codes in a large picture takes a while.
        return await Task.detached(priority: .userInitiated) {
            urls.flatMap { url in (try? Data(contentsOf: url)).map(QRCodeReader.codes) ?? [] }
        }.value
    }
}
