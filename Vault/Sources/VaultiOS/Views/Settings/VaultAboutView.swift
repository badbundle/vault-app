import BadBundleApps
import Foundation
import SwiftUI
import VaultAppIcon
import VaultFeed
import VaultSettings

struct VaultAboutView: View {
    @State private var viewModel: SettingsViewModel
    @State private var isShowingMemoryProtections: Bool
    private let appVersionText: String
    private let memoryProtections: [MemoryProtection]

    init(
        viewModel: SettingsViewModel,
        appVersionText: String = Bundle.main.badBundleVersion,
        memoryProtections: [MemoryProtection] = MemoryProtection.active,
        isShowingMemoryProtections: Bool = false,
    ) {
        self.viewModel = viewModel
        self.isShowingMemoryProtections = isShowingMemoryProtections
        self.appVersionText = appVersionText
        self.memoryProtections = memoryProtections
    }

    var body: some View {
        BadBundleAboutPage("Vault", app: .vault, version: appVersionText, notes: ["Open source"]) {
            VaultAppIconView()
        } content: {
            generalSection
            policySection
        } footnote: {
            // They open when they're wanted.
            if !memoryProtections.isEmpty {
                memoryProtectionList
            }
        }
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
