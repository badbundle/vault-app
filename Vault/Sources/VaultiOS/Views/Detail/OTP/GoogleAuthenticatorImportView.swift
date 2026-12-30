import Foundation
import SwiftUI
import VaultCore
import VaultFeed

/// Imports codes from Google Authenticator, as a sheet over a new code's first step: scan the QR codes of its export,
/// in any order, then choose which accounts to add.
///
/// The keys are never shown. Each new QR code has a light tap, and the last one the success haptic.
struct GoogleAuthenticatorImportView: View {
    @State private var viewModel: GoogleAuthenticatorImportViewModel
    @State private var scanner: CodeScanningManager<GoogleAuthenticatorExportScanningHandler>
    @State private var isImagePickerVisible = false
    /// The codes have been added, and the sheet is about to close.
    private var didImport: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        viewModel: GoogleAuthenticatorImportViewModel,
        intervalTimer: any IntervalTimer,
        didImport: @escaping () -> Void,
    ) {
        _viewModel = State(initialValue: viewModel)
        _scanner = State(initialValue: CodeScanningManager(
            intervalTimer: intervalTimer,
            handler: viewModel.scanningHandler,
        ))
        self.didImport = didImport
    }

    var body: some View {
        Form {
            switch viewModel.state {
            case .scanning:
                scanSection
                if let progress = viewModel.scanningHandler.progress {
                    progressSection(progress)
                }
                imageSection
            case .reviewing, .saving, .done:
                if viewModel.didFailToSave {
                    failureSection
                }
                if viewModel.accounts.isNotEmpty {
                    accountsSection
                }
                if viewModel.unsupportedAccounts.isNotEmpty {
                    unsupportedSection
                }
                if viewModel.accounts.isEmpty, viewModel.unsupportedAccounts.isEmpty {
                    emptySection
                }
            }
        }
        .navigationTitle(viewModel.state == .scanning ? "Google Authenticator" : "Choose Codes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .interactiveDismissDisabled(viewModel.scanningHandler.hasPartialState)
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .snappy, value: scannedCount)
        .sensoryFeedback(.impact(weight: .light), trigger: scannedCount) { oldValue, newValue in
            newValue > oldValue && newValue < (viewModel.scanningHandler.progress?.total ?? 0)
        }
        .sensoryFeedback(.success, trigger: viewModel.state) { _, newValue in
            newValue == .reviewing || newValue == .done
        }
        .task {
            await viewModel.onAppear()
            if viewModel.state == .scanning {
                scanner.startScanning()
            }
        }
        .onDisappear {
            scanner.disable()
        }
        .onReceive(scanner.itemScannedPublisher()) { export in
            Task { await viewModel.review(export) }
        }
        .onChange(of: viewModel.state) { _, state in
            if state == .done {
                didImport()
                dismiss()
            }
        }
    }

    private var scannedCount: Int {
        viewModel.scanningHandler.progress?.scannedIndexes.count ?? 0
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                dismiss()
            } label: {
                Text("Cancel")
                    .tint(.red)
            }
            .disabled(viewModel.state == .saving)
        }
        if viewModel.state != .scanning {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await viewModel.addSelectedAccounts() }
                } label: {
                    if viewModel.state == .saving {
                        ProgressView()
                    } else {
                        Text(viewModel.selectedCount == 0 ? "Add" : "Add \(viewModel.selectedCount)")
                    }
                }
                .disabled(!viewModel.canAdd)
                .accessibilityIdentifier("google-authenticator-import.add")
            }
        }
    }

    // MARK: - Scanning

    private var scanSection: some View {
        Section {
            VStack(spacing: 6) {
                Text("Scan the QR Codes")
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                Text(
                    "In Google Authenticator, open the menu, then choose Transfer accounts and Export accounts. Scan every code it shows, in any order.",
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .noListBackground()
        } header: {
            CodeScanningView(scanner: scanner, isImagePickerVisible: $isImagePickerVisible)
                .padding()
                .frame(maxWidth: .infinity)
        }
    }

    private func progressSection(_ progress: GoogleAuthenticatorExportScanningHandler.Progress) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(progress.scannedIndexes.count) of \(progress.total) scanned")
                    .font(.headline)
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                ProgressView(value: Double(progress.scannedIndexes.count), total: Double(progress.total))
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        } footer: {
            if viewModel.scanningHandler.isFromAnotherExport {
                Text(GoogleAuthenticatorImportViewModel.ReadProblem.anotherExport.explanation)
                    .foregroundStyle(.red)
            } else {
                Text("Left to scan: \(progress.remainingDescription).")
            }
        }
    }

    /// For an export on this same device, whose camera can't see its own screen.
    private var imageSection: some View {
        Section {
            FormActionRow("Choose a QR Code Image", systemImage: "photo.on.rectangle", kind: .disclosure) {
                isImagePickerVisible = true
            }
        } footer: {
            Text(
                "If Google Authenticator is on this device, take a screenshot of each code and choose it here. Delete the screenshots afterwards, and from Recently Deleted: anyone who has one can make your codes.",
            )
        }
    }

    // MARK: - Reviewing

    private var accountsSection: some View {
        Section {
            ForEach($viewModel.accounts) { $account in
                Toggle(isOn: $account.isSelected) {
                    TextAndSubtitle(title: account.title, subtitle: account.subtitle)
                }
                .disabled(viewModel.state != .reviewing)
            }
        } header: {
            Text(viewModel.accounts.count == 1 ? "1 Code" : "\(viewModel.accounts.count) Codes")
        } footer: {
            Text(
                "Check that Vault's codes work before you delete anything from Google Authenticator.",
            )
        }
    }

    private var unsupportedSection: some View {
        Section {
            ForEach(Array(viewModel.unsupportedAccounts.enumerated()), id: \.offset) { _, account in
                TextAndSubtitle(title: account.title, subtitle: account.subtitle)
                    .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Can't Be Added")
        } footer: {
            Text("Keep using these in Google Authenticator.")
        }
    }

    private var emptySection: some View {
        Section {
            PlaceholderView(
                systemIcon: "qrcode",
                title: "No Codes",
                subtitle: "This export has no accounts in it.",
            )
            .padding()
            .containerRelativeFrame(.horizontal)
        }
    }

    private var failureSection: some View {
        Section {
            Label("Something went wrong. None of the codes were added.", systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red)
        }
    }
}
