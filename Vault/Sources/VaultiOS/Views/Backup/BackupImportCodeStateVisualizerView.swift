import Foundation
import SwiftUI

/// A tile for each of a backup's QR codes, with the number printed around the code on a PDF backup, ticked off as it's
/// scanned. The numbers left are the codes still to find.
struct BackupImportCodeStateVisualizerView: View {
    var totalCount: Int
    var selectedIndexes: Set<Int>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LazyVGrid(columns: [.init(.adaptive(minimum: 30, maximum: 40))], spacing: 8) {
            ForEach(0 ..< totalCount, id: \.self) { index in
                tile(number: index + 1, isScanned: selectedIndexes.contains(index))
            }
        }
    }

    /// The code's number, until it's scanned and a green tick replaces it with a bounce. With Reduce Motion, the tick
    /// fades in instead.
    private func tile(number: Int, isScanned: Bool) -> some View {
        ZStack {
            Text(number, format: .number.grouping(.never))
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.fill.secondary, in: .rect(cornerRadius: 8))
                .opacity(isScanned ? 0 : 1)
            Image(systemName: "checkmark.circle.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.green)
                .scaleEffect(isScanned || reduceMotion ? 1 : 0.5)
                .symbolEffect(.bounce, value: isScanned && !reduceMotion)
                .opacity(isScanned ? 1 : 0)
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .snappy, value: isScanned)
    }
}

#Preview {
    BackupImportCodeStateVisualizerView(totalCount: 20, selectedIndexes: [0, 5, 19])
}
