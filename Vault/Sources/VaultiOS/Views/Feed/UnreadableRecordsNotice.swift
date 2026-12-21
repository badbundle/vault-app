import SwiftUI
import VaultFeed

/// Says, at the top of the feed, that some of the vault's items or tags couldn't be read, so it opened without them,
/// and that a copy of the vault as it was is kept, still encrypted. Nothing in it can be changed or deleted, which
/// would remove the copy, until the user allows it here.
struct UnreadableRecordsNotice: View {
    var records: VaultUnreadableRecords

    @Environment(VaultDataModel.self) private var dataModel
    @State private var isConfirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(records.summary)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            .accessibilityElement(children: .combine)
            if !dataModel.allowsRemovingTheCopySetAside {
                Button("Allow Changes…") {
                    isConfirming = true
                }
                .font(.callout.weight(.medium))
                .accessibilityIdentifier("feed.unreadable-records.allow-changes")
            }
        }
        .padding()
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 16))
        .accessibilityIdentifier("feed.unreadable-records")
        .confirmationDialog("Allow changes to this vault?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Allow Changes", role: .destructive) {
                Task { await dataModel.allowRemovingTheCopySetAside() }
            }
        } message: {
            Text(UnreadableRecordsNotice.confirmation)
        }
    }

    static let confirmation =
        "Restoring a backup, or changing or deleting anything in this vault, removes the copy set aside, with what couldn't be read in it."
}
