import Foundation
import SwiftUI
import VaultAppIcon
import VaultFeed

/// Why an item's contents are hidden right now.
struct VaultItemHiddenNotice {
    var title: String
    var subtitle: String
}

/// Shows an item's contents, or its editor, unless the item is locked or has to be hidden.
///
/// An item can be on more than one screen at once: its page, the editor's sheet over it, and a step pushed in that
/// sheet. Each of them is covered by one of these of its own, which takes the contents out of the screen as soon as the
/// item locks, so none depends on another being updated, or waits for a sheet to close.
struct VaultItemCover<ViewModel: DetailViewModel, Content: View>: View {
    @Bindable var viewModel: ViewModel
    /// Shown in place of the contents while Vault isn't in the foreground, or the screen is being recorded or shared.
    /// `nil` if the item stays visible then.
    var hiddenNotice: VaultItemHiddenNotice?
    /// Whether the door is seen to shut when a save locks the item.
    var showsLocking = false
    @ViewBuilder var content: () -> Content

    @Environment(DeviceAuthenticationService.self) private var authenticationService: DeviceAuthenticationService
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isSceneCaptured) private var isSceneCaptured
    /// What the vault door in the locked section is doing. `.lock` plays when a
    /// save has just locked the item; `.unlock` once the user has authenticated,
    /// with the contents taking over as the bolts release.
    @State private var lockTransition: VaultLockTransition?
    @State private var lockClickCount = 0

    var body: some View {
        Group {
            if viewModel.isLocked {
                Form {
                    lockedSection
                }
            } else if let hiddenNotice, isContentHidden {
                Form {
                    hiddenSection(hiddenNotice)
                }
            } else {
                content()
            }
        }
        .animation(.snappy, value: hiddenNotice != nil && isContentHidden)
        .sensoryFeedback(.impact(weight: .heavy), trigger: lockClickCount)
        .onChange(of: viewModel.isLocked) { wasLocked, isLocked in
            // Locked by a save: show the door being shut, so the lock is seen to
            // work. Also clears any unlock that played before this re-lock.
            if isLocked, !wasLocked {
                lockTransition = showsLocking && !reduceMotion ? .lock : nil
            }
        }
    }

    private var isContentHidden: Bool {
        scenePhase != .active || isSceneCaptured
    }

    private func hiddenSection(_ notice: VaultItemHiddenNotice) -> some View {
        Section {
            PlaceholderView(systemIcon: "eye.slash", title: notice.title, subtitle: notice.subtitle)
                .padding()
                .containerRelativeFrame(.horizontal)
        }
    }

    @ViewBuilder
    private var lockedSection: some View {
        if authenticationService.canAuthenticate {
            Section {
                PlaceholderView(title: "Item Locked", subtitle: "Unlock this item to view its contents.") {
                    lockGlyph
                }
                .padding()
                .containerRelativeFrame(.horizontal)
            }

            Section {
                FormActionRow("Unlock", systemImage: "lock.open.fill") {
                    try await authenticationService.validateAuthentication(reason: "Unlock item")
                    if reduceMotion {
                        viewModel.isLocked = false
                    } else {
                        lockTransition = .unlock
                    }
                }
                .disabled(lockTransition != nil)
                .accessibilityIdentifier("detail.unlock")
            }
        } else if !viewModel.allowsUnlockWithoutDeviceAuthentication {
            // Without device authentication there's no way to unlock this item. It's still there, and can be
            // viewed again once a passcode is set up.
            Section {
                DetailPageCardLabel(
                    title: "Passcode Required",
                    subtitle: "Set up a passcode on this device to view this item.",
                    systemImage: "lock.trianglebadge.exclamationmark.fill",
                    tint: .red,
                )
            }
        } else {
            Section {
                DetailPageCardLabel(
                    title: "No Authentication",
                    subtitle: "This item is not protected due to no authentication being available. Add a passcode to your device to protect this item.",
                    systemImage: "lock.trianglebadge.exclamationmark.fill",
                    tint: .red,
                )
            }

            Section {
                FormActionRow("Dismiss", systemImage: "xmark", actionOptions: []) {
                    viewModel.isLocked = false
                }
            }
        }
    }

    /// The padlock of the locked section is the vault door from the app icon. At
    /// rest it sits shut. When a save has just locked the item the door swings
    /// shut and the wheel spins to seat; when the user authenticates the wheel
    /// spins the other way and the contents come in on the click (at this size
    /// the door swinging open afterwards would only be a wait).
    @ViewBuilder
    private var lockGlyph: some View {
        let appearance: VaultAppIconAppearance = colorScheme == .dark ? .dark : .light
        Group {
            switch lockTransition {
            case .lock:
                VaultLockAnimationView(
                    transition: .lock,
                    appearance: appearance,
                    metrics: .compact,
                    onClick: { lockClickCount += 1 },
                    onFinished: { lockTransition = nil },
                )
            case .unlock:
                VaultLockAnimationView(
                    transition: .unlock,
                    appearance: appearance,
                    metrics: .compact,
                    onClick: {
                        lockClickCount += 1
                        withAnimation(.snappy) {
                            viewModel.isLocked = false
                        }
                    },
                )
            case .decrypt, .decryptionFailed, nil:
                // Decrypting belongs to `EncryptedItemDetailView`: here the door only locks and unlocks.
                VaultLockGlyphView(appearance: appearance, metrics: .compact)
            }
        }
        .accessibilityHidden(true)
    }
}
