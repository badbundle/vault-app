import BadBundleApps
import SwiftUI
import VaultAppIcon
import VaultSettings

/// The About window: the app's icon, name and version, its policies and libraries, where its source is, the other Bad
/// Bundle apps, and the memory protections that are on.
struct VaultMacAboutView: View {
    /// "Version 2.0 (100016)": the app's, though snapshot tests give a fixed one.
    var version = Self.version
    /// The ones that are on, though snapshot tests give a fixed list.
    var memoryProtections = MemoryProtection.active
    /// Closed until they're wanted, though a snapshot test opens them.
    @State var isShowingMemoryProtections = false
    var openHelp: (VaultMacHelpPage) -> Void

    var body: some View {
        VStack(spacing: 16) {
            VaultAppIconView()
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text("Vault")
                    .font(.system(.title, design: .rounded, weight: .bold))
                Text(version)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("about.version")
            }
            Text(
                "Vault keeps the data you can't afford to lose or leak: recovery phrases, private keys, notes and two-factor codes, encrypted on this Mac and never online.",
            )
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 320)
            links
            Link("Rate Vault on the App Store", destination: VaultAppStore.writeReviewURL)
                .font(.callout)
                .accessibilityIdentifier("about.rate")
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("More Apps")
                    .font(.headline)
                ForEach(BadBundleApp.all(except: .vault)) { app in
                    BadBundleAppLink(app)
                }
            }
            // Without this, a stack this tall cuts the longer taglines to one line.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 2) {
                Text("Copyright 2026 Bad Bundle Limited")
                Text("Made in the UK")
                Text("Open source")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if !memoryProtections.isEmpty {
                memoryProtectionList
            }
        }
        .padding(28)
        .frame(width: 400)
    }

    /// Behind a chevron, and on as few lines as they fit, rather than one to a line, so the window still fits a small
    /// screen when they're showing.
    private var memoryProtectionList: some View {
        VStack(spacing: 4) {
            Button {
                isShowingMemoryProtections.toggle()
            } label: {
                HStack(spacing: 4) {
                    Text("Memory Protections")
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                        .rotationEffect(.degrees(isShowingMemoryProtections ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .fontWeight(.semibold)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isShowingMemoryProtections ? Text("Expanded") : Text("Collapsed"))

            if isShowingMemoryProtections {
                // With no-break spaces, a line only ends between two names.
                Text(
                    memoryProtections
                        .map { $0.name.replacingOccurrences(of: " ", with: "\u{A0}") }
                        .joined(separator: " · "),
                )
                .accessibilityLabel(memoryProtections.map(\.name).joined(separator: ", "))
                .accessibilityIdentifier("about.memory-protections")
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
    }

    /// The policies, libraries and open source, each opening its Help page: on one line if they all fit, otherwise two
    /// to a line, otherwise one to a line, so no title is ever cut off.
    private var links: some View {
        ViewThatFits(in: .horizontal) {
            linkLines(perLine: VaultMacHelpPage.about.count)
            linkLines(perLine: 2)
            linkLines(perLine: 1)
        }
        .font(.callout)
    }

    private func linkLines(perLine: Int) -> some View {
        let pages = VaultMacHelpPage.about
        let lines = stride(from: 0, to: pages.count, by: perLine).map {
            Array(pages[$0 ..< min($0 + perLine, pages.count)])
        }
        return VStack(spacing: 6) {
            ForEach(lines, id: \.self) { line in
                HStack(spacing: 8) {
                    ForEach(line) { page in
                        if page != line.first {
                            Text("·")
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        Button(page.title) { openHelp(page) }
                            .buttonStyle(.link)
                            .fixedSize()
                            .accessibilityIdentifier("about.link.\(page.rawValue)")
                    }
                }
            }
        }
    }

    /// "Version 2.0 (100016)", from the app's Info.plist.
    static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }
}
