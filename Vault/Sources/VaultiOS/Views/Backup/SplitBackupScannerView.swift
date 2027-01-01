import Foundation
import ImageTools
import SwiftUI
import UniformTypeIdentifiers
import VaultBackup
import VaultFeed

/// Scans any two sheets of a Split Backup, for the password of the backup being opened.
@MainActor
struct SplitBackupScannerView: View {
    @State private var handler: SplitBackupScanningHandler
    @State private var scanner: CodeScanningManager<SplitBackupScanningHandler>
    @State private var isImagePickerVisible = false
    @State private var isChoosingPDF = false
    @State private var hasPDFProblem = false
    private var scanned: (SplitBackupContents) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        intervalTimer: any IntervalTimer,
        handler: SplitBackupScanningHandler = SplitBackupScanningHandler(),
        scanned: @escaping (SplitBackupContents) -> Void,
    ) {
        _handler = State(initialValue: handler)
        _scanner = State(initialValue: CodeScanningManager(intervalTimer: intervalTimer, handler: handler))
        self.scanned = scanned
    }

    var body: some View {
        Form {
            headlineSection
            if let number = handler.scannedSheetNumber {
                progressSection(scannedNumber: number)
            }
            imageSection
        }
        .navigationTitle(Text("Use Split Backup"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(handler.hasPartialState)
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .snappy, value: handler.scannedSheetNumber)
        .sensoryFeedback(.impact(weight: .light), trigger: handler.scannedSheetNumber) { _, newValue in
            newValue != nil
        }
        .sensoryFeedback(.success, trigger: scanner.scanningState) { _, newValue in
            newValue == .success(.complete)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Text("Cancel")
                        .tint(.red)
                }
            }
        }
        .onAppear { scanner.startScanning() }
        .onDisappear { scanner.disable() }
        .onReceive(scanner.itemScannedPublisher()) { contents in
            scanned(contents)
            dismiss()
        }
    }

    /// Reads the sheet's QR code from its PDF, as if it had been scanned.
    private func read(_ result: Result<URL, any Error>) async {
        guard let url = try? result.get() else { return }
        let codes = await Task.detached(priority: .userInitiated) { () -> [String] in
            let isAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if isAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            return (try? Data(contentsOf: url)).map(QRCodeReader.codes) ?? []
        }.value
        hasPDFProblem = codes.isEmpty
        // Both codes on a sheet are the same, so one is enough. A file with more sheets than one has more to read.
        for code in Set(codes) where scanner.scanningState != .success(.complete) {
            scanner.scan(text: code)
        }
    }

    private var headlineSection: some View {
        Section {
            VStack(spacing: 6) {
                Text(handler.hasPartialState ? "Scan One More" : "Scan Two Sheets")
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                Text("Any two of the three. Both QR codes on a sheet are the same, so scan either one.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if hasPDFProblem {
                    Text("There's no QR code in that PDF.")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                } else if let problem = handler.problem {
                    Text(problem.explanation)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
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

    private func progressSection(scannedNumber: Int) -> some View {
        Section {
            FormRow(image: Image(systemName: "checkmark.circle.fill"), color: .green, style: .standard) {
                TextAndSubtitle(title: "Sheet \(scannedNumber)", subtitle: handler.setCode.map { "Set \($0)" })
            }
            .accessibilityElement(children: .combine)
            FormActionRow("Start Again", systemImage: "arrow.counterclockwise") {
                handler.startAgain()
            }
        }
    }

    private var imageSection: some View {
        Section {
            FormActionRow("Choose a QR Code Image", systemImage: "photo.on.rectangle", kind: .disclosure) {
                isImagePickerVisible = true
            }
            FormActionRow("Choose a Sheet's PDF", systemImage: "doc.text", kind: .disclosure) {
                hasPDFProblem = false
                isChoosingPDF = true
            }
            .fileImporter(isPresented: $isChoosingPDF, allowedContentTypes: [.pdf]) { result in
                Task { await read(result) }
            }
        }
    }
}
