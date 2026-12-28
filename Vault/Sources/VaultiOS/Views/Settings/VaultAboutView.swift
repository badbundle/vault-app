import BadBundleApps
import Foundation
import SwiftUI
import VaultFeed
import VaultSettings

struct VaultAboutView: View {
    @State private var viewModel: SettingsViewModel
    @State private var isShowingMemoryProtections: Bool
    private let appVersionText: String
    private let memoryProtections: [MemoryProtection]

    init(
        viewModel: SettingsViewModel,
        appVersionText: String = Bundle.main.vaultAboutVersionText,
        memoryProtections: [MemoryProtection] = MemoryProtection.active,
        isShowingMemoryProtections: Bool = false,
    ) {
        self.viewModel = viewModel
        self.isShowingMemoryProtections = isShowingMemoryProtections
        self.appVersionText = appVersionText
        self.memoryProtections = memoryProtections
    }

    var body: some View {
        Form {
            headerSection
            generalSection
            policySection
            moreAppsSection
            mastheadSection
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var headerSection: some View {
        PlaceholderView(
            systemIcon: "info.bubble.fill",
            title: "About Vault",
            subtitle: "Vault has been designed from scratch to store your highly sensitive data that you cannot afford to either lose or leak. It's developed in the open and is completely free to use.",
        )
        .padding()
        .containerRelativeFrame(.horizontal)
    }

    private var generalSection: some View {
        Section {
            NavigationLink {
                HelpView(viewModel: viewModel)
            } label: {
                FormRow(
                    image: Image(systemName: "questionmark"),
                    color: .blue,
                ) {
                    Text(viewModel.helpTitle)
                }
            }

            NavigationLink {
                OpenSourceView()
            } label: {
                FormRow(
                    image: Image(systemName: "figure.2.arms.open"),
                    color: .purple,
                ) {
                    Text(viewModel.openSourceTitle)
                }
            }

            Link(destination: VaultAppStore.writeReviewURL) {
                // As the More Apps rows have: it leaves Vault for the App Store.
                FormActionRowLabel("Rate Vault", systemImage: "star.fill", color: .orange, kind: .external)
            }
            .accessibilityIdentifier("about.rate")
        }
    }

    private var policySection: some View {
        Section {
            NavigationLink {
                SettingsDocumentView(title: viewModel.termsOfUseTitle, content: TermsOfServiceContent())
            } label: {
                FormRow(
                    image: Image(systemName: "person.fill.checkmark"),
                    color: .green,
                ) {
                    Text(viewModel.termsOfUseTitle)
                }
            }

            NavigationLink {
                SettingsDocumentView(title: viewModel.privacyPolicyTitle, content: PrivacyPolicyContent())
            } label: {
                FormRow(
                    image: Image(systemName: "hand.raised.fill"),
                    color: .red,
                ) {
                    Text(viewModel.privacyPolicyTitle)
                }
            }

            NavigationLink {
                ThirdPartyView()
            } label: {
                FormRow(
                    image: Image(systemName: "text.book.closed.fill"),
                    color: .blue,
                ) {
                    Text(viewModel.thirdPartyTitle)
                }
            }
        }
    }

    private var moreAppsSection: some View {
        Section {
            ForEach(BadBundleApp.all(except: .vault)) { app in
                BadBundleAppLink(app)
            }
        } header: {
            Text("More Apps")
        }
    }

    /// A plain footnote, worded and styled like the one at the end of GPS's settings, plus its "Open source" line:
    /// Vault is open source, and GPS isn't. The version sits below it, then the memory protections that are on, which
    /// open when they're wanted.
    private var mastheadSection: some View {
        Section {
            VStack(alignment: .center, spacing: 4) {
                Text("Copyright 2026 Bad Bundle Limited")
                Text("Made in the UK")
                Text("Open source")
                Text(appVersionText)
                    .padding(.top, 12)
                if !memoryProtections.isEmpty {
                    memoryProtectionList
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.top, 24)
            .containerRelativeFrame(.horizontal)
            .noListBackground()
        }
    }

    private var memoryProtectionList: some View {
        DisclosureGroup("Memory Protections", isExpanded: $isShowingMemoryProtections) {
            VStack(alignment: .center, spacing: 4) {
                ForEach(memoryProtections, id: \.self) { protection in
                    Text(protection.name)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("about.memory-protections")
        }
        .disclosureGroupStyle(FootnoteDisclosureStyle())
    }
}

/// Opens and closes part of a centered footnote, with a chevron beside its title that turns down when it's open.
private struct FootnoteDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .center, spacing: 0) {
            Button {
                withAnimation(.snappy) {
                    configuration.isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    configuration.label
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .fontWeight(.semibold)
                // The text is small, so the space around it can be tapped too.
                .padding(.vertical, 16)
                .padding(.horizontal, 12)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? Text("Expanded") : Text("Collapsed"))

            if configuration.isExpanded {
                configuration.content
            }
        }
    }
}

extension Bundle {
    fileprivate var vaultAboutVersionText: String {
        let marketingVersion = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let buildNumber = object(forInfoDictionaryKey: "CFBundleVersion") as? String

        switch (marketingVersion, buildNumber) {
        case let (.some(marketingVersion), .some(buildNumber)):
            return "Version \(marketingVersion) (Build \(buildNumber))"
        case let (.some(marketingVersion), .none):
            return "Version \(marketingVersion)"
        case let (.none, .some(buildNumber)):
            return "Build \(buildNumber)"
        case (.none, .none):
            return "Version unavailable"
        }
    }
}
