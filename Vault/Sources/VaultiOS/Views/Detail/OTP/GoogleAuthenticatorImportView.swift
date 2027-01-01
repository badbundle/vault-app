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
        form
            .sensoryFeedback(.impact(weight: .light), trigger: scannedCount) { oldValue, newValue in
                newValue > oldValue && newValue < (viewModel.scanningHandler.progress?.total ?? 0)
            }
            .sensoryFeedback(.success, trigger: viewModel.review?.state) { oldValue, newValue in
                isSuccess(from: oldValue, to: newValue)
            }
            .task { await start() }
            .onDisappear {
                scanner.disable()
            }
            .onReceive(scanner.itemScannedPublisher()) { export in
                Task { await viewModel.showReview(of: export) }
            }
            .onChange(of: viewModel.review?.state) { _, state in
                if state == .done {
                    didImport()
                    dismiss()
                }
            }
    }

    /// Scans until there's an export to choose from, which there already is if the first code was all of it.
    private func start() async {
        await viewModel.onAppear()
        if viewModel.review == nil {
            scanner.startScanning()
        }
    }

    /// Whether the last code has just been scanned, or the accounts added. Not after a save that failed.
    private func isSuccess(
        from oldState: CodeImportReviewViewModel.State?,
        to newState: CodeImportReviewViewModel.State?,
    ) -> Bool {
        switch newState {
        case .done: true
        case .reviewing: oldState == nil
        case .saving, nil: false
        }
    }

    private var form: some View {
        Form {
            if let review = viewModel.review {
                CodeImportReviewSections(viewModel: review)
            } else {
                scanSection
                if let progress = viewModel.scanningHandler.progress {
                    progressSection(progress)
                }
                imageSection
            }
        }
        .navigationTitle(viewModel.review == nil ? "Google Authenticator" : "Choose Codes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { CodeImportToolbar(review: viewModel.review, cancel: { dismiss() }) }
        .interactiveDismissDisabled(viewModel.scanningHandler.hasPartialState)
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .snappy, value: scannedCount)
    }

    private var scannedCount: Int {
        viewModel.scanningHandler.progress?.scannedIndexes.count ?? 0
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
}
