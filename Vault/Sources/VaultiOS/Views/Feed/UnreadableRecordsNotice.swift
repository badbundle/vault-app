import SwiftUI
import VaultFeed

/// Says, at the top of the feed, that some of the vault's items or tags couldn't be read, so it opened without them,
/// and that the vault as it was is set aside, still encrypted.
struct UnreadableRecordsNotice: View {
    var records: VaultUnreadableRecords

    var body: some View {
        Label {
            Text(records.summary)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .padding()
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("feed.unreadable-records")
    }
}
