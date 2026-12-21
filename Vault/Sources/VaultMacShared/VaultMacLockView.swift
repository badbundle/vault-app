import SwiftUI
import VaultAppIcon
import VaultFeed

/// The Mac's lock screen: the vault door, and a way to unlock Vault.
///
/// Vault asks for Touch ID or the Mac's password by itself as it comes to the front locked; Unlock is for trying again
/// after a cancelled or failed attempt. The App Lock Password comes next. A real password and a duress one open Vault
/// exactly alike: the lock screen only ever learns that the password was accepted, at the same deadline as a wrong one
/// would be refused (MANIFESTO.md C2).
public struct VaultMacLockView: View {
    var state: AppLockedState
    var unlock: () async -> Void
    var unlockWithPassword: (String) async -> Void
    /// Starts again with a fresh vault, keeping the one that didn't open set aside, still encrypted. Offered only once
    /// a password has opened a vault that couldn't be read, and only after the user confirms. `nil` where it can't be
    /// done, such as in AutoFill.
    var startAgain: (() async throws -> Void)?
    /// What the wait after wrong passwords counts down with: the app lock's clock.
    var clock: any AppLockClock

    public init(
        state: AppLockedState,
        unlock: @escaping () async -> Void,
        unlockWithPassword: @escaping (String) async -> Void,
        startAgain: (() async throws -> Void)? = nil,
        clock: any AppLockClock = ContinuousClock(),
    ) {
        self.state = state
        self.unlock = unlock
        self.unlockWithPassword = unlockWithPassword
        self.startAgain = startAgain
        self.clock = clock
    }

    @State private var password = ""
    @State private var isConfirmingStartAgain = false
    @State private var isStartingAgain = false
    @State private var startAgainFailed = false
    @FocusState private var isPasswordFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    public var body: some View {
        VStack(spacing: 20) {
            VaultLockGlyphView(appearance: colorScheme == .dark ? .dark : .light)
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Vault Locked")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(message(passwordWait: passwordWait))
                        .foregroundStyle(isShowingProblem ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                        .accessibilityIdentifier(messageIdentifier)
                }
            }
            .multilineTextAlignment(.center)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                actions(isWaiting: passwordWait != nil)
            }
            .frame(width: 280)
            if startAgain != nil, state.failure == .vaultUnreadable {
                startAgainButton
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: state, initial: true) {
            // A password typed before Vault locked again is forgotten, so it isn't waiting in the field, ready to be
            // sent, once Touch ID or the Mac's password next passes.
            if state.step != .password {
                password = ""
            }
            if state.step == .password, !state.isInProgress {
                isPasswordFocused = true
            }
        }
    }

    private func actions(isWaiting: Bool) -> some View {
        VStack(spacing: 12) {
            if state.step == .password {
                SecureField("App Lock Password", text: $password)
                    .secretTextInput()
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .focused($isPasswordFocused)
                    .onSubmit(submitPassword)
                    .disabled(isWaiting || state.isInProgress)
                    .accessibilityIdentifier("app-lock.password")
            }
            Button {
                if state.step == .password {
                    submitPassword()
                } else {
                    Task { await unlock() }
                }
            } label: {
                if state.isInProgress {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Unlock")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(state.isInProgress || (state.step == .password && (password.isEmpty || isWaiting)))
            .accessibilityIdentifier("app-lock.unlock")
        }
    }

    private var startAgainButton: some View {
        Button("Start Again, Keeping This Vault Aside…", role: .destructive) {
            isConfirmingStartAgain = true
        }
        .disabled(state.isInProgress || isStartingAgain)
        .accessibilityIdentifier("app-lock.start-again")
        .confirmationDialog("Start again with a new vault?", isPresented: $isConfirmingStartAgain) {
            Button("Start Again", role: .destructive) {
                Task { await startAgainKeepingTheVaultAside() }
            }
        } message: {
            // The password step is where a password vault opens; with the password off, the device key opens it.
            Text(state.step == .password
                ? "This vault is set aside on this Mac, still encrypted with your App Lock Password. Everything else is erased, the password too, and Vault starts again with a new, empty vault. Restore your latest backup into it first: the first change that edits or deletes anything removes the copy set aside."
                :
                "This vault is set aside on this Mac, still encrypted, and so is the key it's encrypted with. Everything else is erased, and Vault starts again with a new, empty vault. Restore your latest backup into it first: the first change that edits or deletes anything removes the copy set aside.")
        }
        .alert("Vault couldn't start again", isPresented: $startAgainFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("This vault is still kept, set aside or as it was. Try again, or open Vault again later to finish.")
        }
    }

    private func startAgainKeepingTheVaultAside() async {
        guard let startAgain, !isStartingAgain else { return }
        isStartingAgain = true
        defer { isStartingAgain = false }
        do {
            try await startAgain()
        } catch {
            startAgainFailed = true
        }
    }

    private func submitPassword() {
        guard state.step == .password, password.isNotEmpty, !state.isInProgress, passwordWait == nil else { return }
        let entered = password
        Task {
            await unlockWithPassword(entered)
            password = ""
        }
    }

    /// How long the password has to wait, if it does.
    private var passwordWait: Duration? {
        state.step == .password
            ? VaultMacPasswordWait.remaining(until: state.passwordRetryAt, now: clock.now)
            : nil
    }

    private func message(passwordWait: Duration?) -> String {
        let tryAgainLater = passwordWait.map(VaultMacPasswordWait.tryAgainMessage(after:))
        switch state.failure {
        case .none, .cancelled:
            return switch state.step {
            case .deviceAuthentication: "Unlock to open your vault."
            case .password: tryAgainLater ?? "Enter your App Lock Password."
            }
        case .failed:
            return switch state.step {
            case .deviceAuthentication: "Vault couldn't confirm it's you. Try again."
            case .password: "Vault couldn't check the password. Try again."
            }
        case .unavailable:
            return "Set a login password for this Mac to unlock Vault."
        case .wrongPassword:
            return "Wrong password. " + (tryAgainLater ?? "Try again.")
        case .needsTheApp:
            // Only AutoFill says this.
            return "Open Vault to enter your App Lock Password."
        case .vaultUnreadable:
            // Only a password that opened a vault gets here, so it says nothing a wrong one wouldn't have shown.
            return startAgain == nil
                ? "This vault is damaged and couldn't be opened. Nothing was deleted. Open Vault to see what to do."
                : "This vault is damaged and couldn't be opened. Nothing was deleted. Start again with it set aside, then restore a backup."
        case .vaultFromANewerVersion:
            return "This vault was saved by a newer version of Vault. Update Vault to open it. Nothing was changed."
        case .vaultCouldntKeepACopy:
            return "Vault couldn't make room to keep a copy of this vault before opening it. Nothing was changed. Free up some space, then try again."
        }
    }

    /// Names the message by the problem it shows, if any, for the UI tests.
    private var messageIdentifier: String {
        switch state.failure {
        case .none, .cancelled: "app-lock.message"
        case .failed: "app-lock.message.failed"
        case .unavailable: "app-lock.message.unavailable"
        case .wrongPassword: "app-lock.message.wrong-password"
        case .needsTheApp: "app-lock.message.needs-the-app"
        case .vaultUnreadable: "app-lock.message.vault-unreadable"
        case .vaultFromANewerVersion: "app-lock.message.vault-from-a-newer-version"
        case .vaultCouldntKeepACopy: "app-lock.message.vault-couldnt-keep-a-copy"
        }
    }

    private var isShowingProblem: Bool {
        switch state.failure {
        case .failed, .unavailable, .wrongPassword, .vaultUnreadable, .vaultFromANewerVersion,
             .vaultCouldntKeepACopy: true
        case .none, .cancelled, .needsTheApp: false
        }
    }
}

/// How the Mac's password screens talk about the wait after wrong passwords: only ever how long, never how many
/// attempts have been made or are left. The same as the iOS app's.
public enum VaultMacPasswordWait {
    /// How long is left to wait at `now`, or `nil` if the password can be tried.
    public static func remaining(until retryAt: ContinuousClock.Instant?, now: ContinuousClock.Instant) -> Duration? {
        guard let retryAt, now < retryAt else { return nil }
        return now.duration(to: retryAt)
    }

    /// "Try again in 5 minutes": in whole minutes rounded up, or hours from an hour.
    public static func tryAgainMessage(after remaining: Duration) -> String {
        let minutes = (Double(remaining.components.seconds) / 60).rounded(.up)
        let wait: String = if minutes >= 60 {
            Duration.seconds((minutes / 60).rounded(.up) * 3600).formatted(.units(allowed: [.hours], width: .wide))
        } else {
            Duration.seconds(max(minutes, 1) * 60).formatted(.units(allowed: [.minutes], width: .wide))
        }
        return "Try again in \(wait)."
    }
}
