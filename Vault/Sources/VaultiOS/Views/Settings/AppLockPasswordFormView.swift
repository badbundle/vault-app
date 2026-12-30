import Foundation
import SwiftUI
import VaultFeed

/// Sets, changes or turns off the App Lock Password, sets a duress password, or turns erasing after failed passwords
/// on or off.
///
/// Setting it says plainly what forgetting it means, and when the vault was last backed up, and so does turning on
/// erasing. Changing it, turning it off, setting a duress password, and turning erasing on or off ask for the current
/// password, which waits after wrong ones just as the lock screen does, and never says how many attempts are left.
///
/// Setting a duress password shows the same screens every time, in every vault, whether or not one was set before: it
/// never says "create" or "replace", and nothing on it depends on what exists (MANIFESTO.md C2, C9).
struct AppLockPasswordFormView: View {
    @State private var viewModel: AppLockPasswordFormViewModel
    /// For setting it, or turning on erasing: the vault's last backup, the way back if the password is forgotten or the
    /// vault erased.
    private var lastBackup: VaultBackupEvent?
    private let isNewVault: Bool
    /// Closes the whole sheet, including the initial offer for a new vault.
    private var close: () -> Void

    @FocusState private var focusedField: Field?

    private enum Field {
        case current, new, confirmation
    }

    init(
        viewModel: AppLockPasswordFormViewModel,
        lastBackup: VaultBackupEvent? = nil,
        isNewVault: Bool = false,
        close: @escaping () -> Void,
    ) {
        self.isNewVault = isNewVault
        _viewModel = State(wrappedValue: viewModel)
        self.lastBackup = lastBackup
        self.close = close
    }

    var body: some View {
        // Ticks while the current password has to wait, so the wait counts down and ends on time.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            form(passwordWait: AppLockPasswordWait.remaining(until: viewModel.retryAt))
        }
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .interactiveDismissDisabled(viewModel.state == .saving)
        .sensoryFeedback(.success, trigger: viewModel.state) { _, state in
            state == .done
        }
        .navigationBarBackButtonHidden(viewModel.state == .done)
        .task {
            await viewModel.onAppear()
            // Setting a password waits for the user to read what forgetting it means first.
            if viewModel.needsCurrentPassword, viewModel.retryAt == nil {
                focusedField = .current
            }
        }
        .onChange(of: viewModel.wrongPasswordCount) {
            AccessibilityNotification.Announcement("Wrong password.").post()
            if viewModel.retryAt == nil {
                focusedField = .current
            }
        }
        .onChange(of: viewModel.isOnlyAtTheLockScreen) { _, isOnlyAtTheLockScreen in
            if isOnlyAtTheLockScreen {
                AccessibilityNotification.Announcement(
                    "To try the password again, lock Vault and enter it on the lock screen.",
                ).post()
            }
        }
        .onChange(of: viewModel.refusedPasswordCount) {
            AccessibilityNotification.Announcement(Self.refusedPasswordMessage).post()
        }
        .confirmationDialog(
            "Delete the Copies Set Aside?",
            isPresented: $viewModel.isConfirmingSetAsideDeletion,
            titleVisibility: .visible,
        ) {
            Button("Delete and Set Password", role: .destructive) {
                Task { await viewModel.confirmSetAsideDeletion() }
            }
        } message: {
            Text("They aren't encrypted, so they're deleted when the password is set. This can't be undone.")
        }
        .onDisappear {
            viewModel.didDisappear()
        }
    }

    private func form(passwordWait: Duration?) -> some View {
        Form {
            if viewModel.state == .done {
                doneSections
            } else {
                headerSection
                if viewModel.state == .failed, viewModel.setFailure != nil {
                    setFailureSection
                }
                switch viewModel.purpose {
                case .set:
                    forgettingSection
                    systemSurfacesSection
                    if viewModel.setAsideVaultCount > 0 {
                        setAsideSection
                    }
                case .setDuress:
                    duressSection
                case .turnOff:
                    restoringSection
                case .turnOnErasing:
                    Section {
                        lastBackupNote
                    }
                case .change:
                    changingSection
                case .turnOffErasing:
                    EmptyView()
                }
                if viewModel.needsCurrentPassword {
                    currentPasswordSection(passwordWait: passwordWait)
                }
                if viewModel.needsNewPassword {
                    newPasswordSection
                }
                actionSection(passwordWait: passwordWait)
            }
        }
        .animation(.snappy, value: viewModel.state == .done)
        .animation(.snappy, value: viewModel.isCurrentPasswordWrong)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if viewModel.state == .done {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: close)
                    .accessibilityIdentifier("app-lock.password.done")
            }
        } else if viewModel.purpose == .set {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: close)
                    .accessibilityIdentifier("app-lock.password.cancel")
                    .tint(.red)
                    .disabled(viewModel.state == .saving)
            }
        }
    }

    private var navigationTitle: String {
        switch viewModel.purpose {
        case .set: "App Lock Password"
        case .change: "Change Password"
        case .turnOff: "Turn Off Password"
        case .setDuress: "Duress Password"
        case .turnOnErasing: "Turn On Erasing"
        case .turnOffErasing: "Turn Off Erasing"
        }
    }

    /// How many wrong passwords in a row erase every vault.
    private var eraseThreshold: Int {
        AppLockPasswordAttemptCounter.eraseThreshold
    }

    // MARK: - Header

    private var headerSection: some View {
        Section {
            switch viewModel.purpose {
            case .set:
                BackupHeroHeader(
                    title: "Set an App Lock Password",
                    subtitle: "Vault will ask for it every time it unlocks, after Face ID, Touch ID or your passcode. It's separate from your backup password, so use a different one.",
                    icon: .appLockPassword,
                    iconSize: 56,
                )
            case .change:
                BackupHeroHeader(
                    title: "Change App Lock Password",
                    subtitle: "Enter the current password, then choose a new one.",
                    icon: .appLockPassword,
                    iconSize: 56,
                )
            case .turnOff:
                BackupHeroHeader(
                    title: "Turn Off App Lock Password",
                    subtitle: "Vault will ask only for Face ID, Touch ID or your passcode to unlock.",
                    systemImage: "lock.open.fill",
                    color: .red,
                    iconSize: 56,
                )
            case .setDuress:
                BackupHeroHeader(
                    title: "Set a Duress Password",
                    subtitle: "Enter it instead of your App Lock Password when Vault unlocks, and a separate, empty vault opens.",
                    systemImage: Self.duressSystemImage,
                    color: .accentColor,
                    iconSize: 56,
                )
            case .turnOnErasing:
                BackupHeroHeader(
                    title: "Erase After \(eraseThreshold) Failed Passwords",
                    subtitle: "If \(eraseThreshold) App Lock Passwords in a row are wrong, Vault erases every vault on this iPhone. The right password starts the count again. Only a backup can bring them back.",
                    systemImage: "trash.fill",
                    color: .red,
                    iconSize: 56,
                )
            case .turnOffErasing:
                BackupHeroHeader(
                    title: "Turn Off Erasing",
                    subtitle: "Wrong passwords will only make you wait longer between tries.",
                    systemImage: "trash.slash.fill",
                    color: .accentColor,
                    iconSize: 56,
                )
            }
        }
    }

    /// The symbol for the duress password, here and on the row that opens it.
    static let duressSystemImage = "lock.rectangle.stack.fill"

    /// There's no way to reset a forgotten password, so this says so before it's set, with the way back.
    private var forgettingSection: some View {
        Section {
            note(
                title: "If you forget it",
                detail: "It can't be reset, not even with Face ID, Touch ID or your passcode. The only way back in is to erase the vault and restore a backup.",
                systemImage: "exclamationmark.triangle.fill",
                color: .orange,
            )
            if !isNewVault {
                lastBackupNote
            }
        }
    }

    /// When the vault was last backed up: the way back after a forgotten password, or an erase.
    @ViewBuilder
    private var lastBackupNote: some View {
        if let lastBackup {
            note(
                title: "Last backup \(lastBackup.backupDate.formatted(date: .abbreviated, time: .shortened))",
                detail: "If you've changed anything since, make a new backup first.",
                systemImage: "externaldrive.fill.badge.timemachine",
                color: .secondary,
            )
        } else {
            note(
                title: "No backup on this device",
                detail: viewModel.purpose == .set
                    ? "Make a backup first, so you can get your vault back if you forget the password."
                    : "Make a backup first, so you can get your vault back if it's erased.",
                systemImage: "externaldrive.fill.badge.exclamationmark",
                color: .red,
            )
        }
    }

    /// How the duress vault is filled and replaced. The same words every time, whatever exists already.
    private var duressSection: some View {
        Section {
            note(
                title: "Adding items to it",
                detail: "Unlock with the duress password, then add them there.",
                systemImage: "tray.and.arrow.down.fill",
                color: .secondary,
            )
            note(
                title: "Setting it again",
                detail: "Replaces the last duress vault with a new, empty one.",
                systemImage: "arrow.triangle.2.circlepath",
                color: .secondary,
            )
        }
    }

    /// With the password off, a key in this device's keychain opens the vault, and a backup restored onto another
    /// iPhone only brings it if the backup is encrypted, so this says so before it's turned off.
    private var restoringSection: some View {
        Section {
            note(
                title: "Restoring onto another iPhone",
                detail: "With the password off, a key on this device opens the vault. A backup restored onto another iPhone only brings that key if the backup is encrypted, or from iCloud, so keep a backup PDF too.",
                systemImage: "exclamationmark.triangle.fill",
                color: .orange,
            )
            if viewModel.turnsOffErasing {
                note(
                    title: "Erasing turns off too",
                    detail: "Vault stops erasing after \(eraseThreshold) failed passwords, as there's no password to get wrong. Turning the password back on leaves it off.",
                    systemImage: "trash.slash.fill",
                    color: .secondary,
                )
            }
        }
    }

    /// While the password is on, the widgets, QuickType and AutoFill show nothing of the vault without it. A widget
    /// that's already been added keeps what it was set up with in the system's widget settings, which Vault can't
    /// clear, so this asks the user to remove it.
    private var systemSurfacesSection: some View {
        Section {
            note(
                title: "Remove your Vault widgets",
                detail: "While the password is on, widgets show Vault as locked. Any you've added still keep their code's name and account in this iPhone's widget settings.",
                systemImage: "square.grid.2x2.fill",
                color: .secondary,
            )
            note(
                title: "AutoFill asks for it too",
                detail: "QuickType stops suggesting codes, and AutoFill asks for the password before it shows any.",
                systemImage: "keyboard.fill",
                color: .secondary,
            )
        }
    }

    /// Changing the password to a duress password is accepted without a word, as refusing it would say the duress
    /// vault is there, but the duress vault can't be opened any more. This says so to everyone, the same in every
    /// vault, so it gives nothing away.
    private var changingSection: some View {
        Section {
            note(
                title: "Don't reuse a duress password",
                detail: "Choose a new password you haven't used for a duress vault. Otherwise that vault can't be opened.",
                systemImage: "exclamationmark.triangle.fill",
                color: .orange,
            )
        }
    }

    /// Copies of the vault set aside because they couldn't be opened aren't encrypted, so setting the password
    /// deletes them. This says so before the user sets it, and it asks again when they do.
    private var setAsideSection: some View {
        Section {
            let count = viewModel.setAsideVaultCount
            note(
                title: count == 1 ? "A copy of your vault was set aside" :
                    "\(count) copies of your vault were set aside",
                detail: count == 1
                    ? "Vault set it aside when it couldn't open it. It isn't encrypted, so setting the password deletes it. Restore a backup first if you need anything from it."
                    :
                    "Vault set them aside when it couldn't open them. They aren't encrypted, so setting the password deletes them. Restore a backup first if you need anything from them.",
                systemImage: "archivebox.fill",
                color: .orange,
            )
        }
    }

    private func note(title: String, detail: String, systemImage: String, color: Color) -> some View {
        FormRow(
            image: Image(systemName: systemImage),
            color: color,
            style: .standard,
            alignment: .firstTextBaseline,
        ) {
            TextAndSubtitle(title: title, subtitle: detail)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Passwords

    private func currentPasswordSection(passwordWait: Duration?) -> some View {
        Section {
            LabeledTextField(
                "Current Password",
                text: $viewModel.currentPassword,
                kind: .secure(),
                status: viewModel.isCurrentPasswordWrong ? .error(message: "Wrong password.") : .none,
            )
            .secretTextInput(.verbatim)
            .focused($focusedField, equals: .current)
            .submitLabel(viewModel.needsNewPassword ? .next : .done)
            .onSubmit {
                if viewModel.needsNewPassword {
                    focusedField = .new
                } else {
                    submit()
                }
            }
            .disabled(passwordWait != nil || viewModel.state == .saving || viewModel.isOnlyAtTheLockScreen)
            .wrongPasswordFeedback(trigger: viewModel.wrongPasswordCount)
        } footer: {
            if viewModel.isOnlyAtTheLockScreen {
                // Never why: that would say how many attempts are left.
                Text("To try the password again, lock Vault and enter it on the lock screen.")
            } else if let passwordWait {
                Text(AppLockPasswordWait.tryAgainMessage(after: passwordWait))
                    .foregroundStyle(.red)
            }
        }
    }

    private var newPasswordSection: some View {
        Section {
            LabeledTextField(
                viewModel.purpose == .setDuress ? "Duress Password" : "New Password",
                text: $viewModel.newPassword,
                kind: .secure(),
                status: newPasswordStatus,
            )
            .secretTextInput(.verbatim)
            .accessibilityIdentifier("app-lock.password.new")
            .focused($focusedField, equals: .new)
            .submitLabel(.next)
            .onSubmit {
                focusedField = .confirmation
            }
            .disabled(viewModel.state == .saving)
            .wrongPasswordFeedback(trigger: viewModel.refusedPasswordCount)

            LabeledTextField(
                viewModel.purpose == .setDuress ? "Confirm Duress Password" : "Confirm New Password",
                text: $viewModel.confirmation,
                kind: .secure(),
                status: viewModel.confirmation.isEmpty
                    ? .none
                    : .passwordConfirmation(matches: viewModel.confirmationMatches),
            )
            .secretTextInput(.verbatim)
            .accessibilityIdentifier("app-lock.password.confirmation")
            .focused($focusedField, equals: .confirmation)
            .submitLabel(.done)
            .onSubmit(submit)
            .disabled(viewModel.state == .saving)

            SuggestPasswordRow { password in
                viewModel.useSuggestedPassword(password)
                focusedField = .confirmation
            }
            .disabled(viewModel.state == .saving)
        } footer: {
            Text(
                "Use at least \(AppLockPasswordRules.minimumLength) characters, and not only numbers. Anyone with a copy of your vault could try passwords on a computer, without this iPhone, so a PIN isn't enough.",
            )
        }
    }

    /// Says what's wrong with the new password once the user has moved on from it, not while they're typing it.
    private var newPasswordStatus: LabeledTextField.Status {
        // Until something else is typed: the field is empty, and may be focused again, once it's refused.
        if viewModel.isNewPasswordRefused {
            return .error(message: Self.refusedPasswordMessage)
        }
        guard focusedField != .new else { return .none }
        if viewModel.isNewPasswordSameAsCurrent {
            return .error(message: "Choose a password that's different from the current one.")
        }
        switch viewModel.newPasswordProblem {
        case .tooShort:
            return .error(message: "Use at least \(AppLockPasswordRules.minimumLength) characters.")
        case .onlyNumbers:
            return .error(message: "Use some letters or symbols, not only numbers.")
        case nil:
            return .none
        }
    }

    /// Why the password service refused a duress password. Only the current password, once it's shown to be the open
    /// vault's own App Lock Password, is refused.
    private static let refusedPasswordMessage = "Must be different from your App Lock Password."

    // MARK: - Action

    private func actionSection(passwordWait: Duration?) -> some View {
        Section {
            // The footer says it's saving, so the row only stops a second tap.
            FormActionRow(
                actionTitle,
                systemImage: actionSystemImage,
                role: actionRole,
                actionOptions: [.disableButton],
            ) {
                focusedField = nil
                await viewModel.submit()
            }
            .disabled(!viewModel.canSubmit || passwordWait != nil)
        } footer: {
            switch viewModel.state {
            case .saving:
                HStack(spacing: 6) {
                    ProgressView()
                    Text(savingMessage)
                }
            case .failed:
                Label(failureMessage, systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red)
            case .editing, .done:
                EmptyView()
            }
        }
    }

    private var savingMessage: String {
        switch viewModel.purpose {
        case .set: "Encrypting your vault with the password."
        case .change, .turnOff, .turnOnErasing, .turnOffErasing: "Checking the password."
        case .setDuress: "Setting the duress password."
        }
    }

    private func submit() {
        guard viewModel.canSubmit, AppLockPasswordWait.remaining(until: viewModel.retryAt) == nil else { return }
        focusedField = nil
        Task { await viewModel.submit() }
    }

    private var actionTitle: String {
        switch viewModel.purpose {
        case .set: "Set App Lock Password"
        case .change: "Change Password"
        case .turnOff: "Turn Off Password"
        case .setDuress: "Set Duress Password"
        case .turnOnErasing: "Turn On Erasing"
        case .turnOffErasing: "Turn Off Erasing"
        }
    }

    private var actionSystemImage: String {
        switch viewModel.purpose {
        // Not the backup password's shield: this locks the vault's door.
        case .set, .change: "lock.fill"
        case .setDuress: Self.duressSystemImage
        case .turnOff: "lock.open.fill"
        case .turnOnErasing: "trash.fill"
        case .turnOffErasing: "trash.slash.fill"
        }
    }

    private var actionRole: ButtonRole? {
        switch viewModel.purpose {
        case .turnOff, .turnOnErasing: .destructive
        case .set, .change, .setDuress, .turnOffErasing: nil
        }
    }

    private var failureMessage: String {
        switch viewModel.purpose {
        case .set: setFailureMessage
        case .change: "Something went wrong. The App Lock Password wasn't changed."
        case .turnOff: "Something went wrong. The App Lock Password is still on."
        case .setDuress where viewModel.isWaitingForChangesToBeAllowed:
            "Some of this vault couldn't be read. Choose Allow Changes at the top of your vault first. The duress password wasn't set."
        case .setDuress: "Something went wrong. The duress password wasn't set."
        case .turnOnErasing: "Something went wrong. Erasing is still off."
        case .turnOffErasing: "Something went wrong. Erasing is still on."
        }
    }

    /// Why the password wasn't set, where the user can do something about it: at the top, where they'll see it.
    private var setFailureSection: some View {
        Section {
            note(
                title: "The App Lock Password wasn't set",
                detail: setFailureMessage,
                systemImage: "xmark.octagon.fill",
                color: .red,
            )
        }
    }

    /// Why the password wasn't set, and what to do about it where there's something to do.
    private var setFailureMessage: String {
        switch viewModel.setFailure {
        case .updatingPhrases:
            "Vault is still updating phrases from an earlier version. Leave it open for a minute, then try again."
        case .setAsideVaults:
            "The copies of your vault set aside have to be deleted first. The App Lock Password wasn't set."
        case .vaultTooLarge:
            "Your vault is too large to encrypt. Delete some items, then try again."
        case .vaultDidNotOpen:
            "Vault couldn't open your vault when it started, and set it aside. Open Vault again, or restore a backup, before setting a password."
        case nil:
            "Something went wrong. The App Lock Password wasn't set."
        }
    }

    // MARK: - Done

    @ViewBuilder
    private var doneSections: some View {
        Section {
            switch viewModel.purpose {
            case .set:
                BackupHeroHeader(
                    title: "App Lock Password Set",
                    subtitle: "Vault will ask for it every time it unlocks.",
                    icon: .appLockPassword,
                )
            case .change:
                BackupHeroHeader(
                    title: "App Lock Password Changed",
                    subtitle: "Use the new password from now on.",
                    icon: .appLockPassword,
                )
            case .turnOff:
                BackupHeroHeader(
                    title: "App Lock Password Turned Off",
                    subtitle: "Vault will ask only for Face ID, Touch ID or your passcode to unlock.",
                    systemImage: "lock.open.fill",
                    color: .green,
                    bouncesOnAppear: true,
                )
            case .setDuress:
                // The same every time: it never says whether it replaced anything.
                BackupHeroHeader(
                    title: "Duress Password Set",
                    subtitle: "To open its vault, enter it instead of your App Lock Password when Vault unlocks.",
                    systemImage: Self.duressSystemImage,
                    color: .green,
                    bouncesOnAppear: true,
                )
            case .turnOnErasing:
                BackupHeroHeader(
                    title: "Erasing Turned On",
                    subtitle: "\(eraseThreshold) wrong App Lock Passwords in a row will erase every vault on this iPhone.",
                    systemImage: "trash.fill",
                    color: .green,
                    bouncesOnAppear: true,
                )
            case .turnOffErasing:
                BackupHeroHeader(
                    title: "Erasing Turned Off",
                    subtitle: "Wrong passwords will only make you wait longer between tries.",
                    systemImage: "trash.slash.fill",
                    color: .green,
                    bouncesOnAppear: true,
                )
            }
        }

        if viewModel.purpose == .set || viewModel.purpose == .change {
            Section {
                note(
                    title: "Keep it somewhere safe",
                    detail: "If you forget it, the only way back in is to erase the vault and restore a backup.",
                    systemImage: "rectangle.and.pencil.and.ellipsis",
                    color: .secondary,
                )
            }
        }
    }
}

#Preview("Set") {
    NavigationStack {
        AppLockPasswordFormView(
            viewModel: .init(purpose: .set, appLock: .preview(password: nil)),
            close: {},
        )
    }
}

#Preview("Change") {
    NavigationStack {
        AppLockPasswordFormView(
            viewModel: .init(purpose: .change, appLock: .preview(password: "correct horse")),
            close: {},
        )
    }
}

#Preview("Duress password") {
    NavigationStack {
        AppLockPasswordFormView(
            viewModel: .init(purpose: .setDuress, appLock: .preview(password: "correct horse")),
            close: {},
        )
    }
}

#Preview("Turn off, waiting") {
    NavigationStack {
        AppLockPasswordFormView(
            viewModel: .init(purpose: .turnOff, appLock: .preview(password: "correct horse", wrongAttempts: 6)),
            close: {},
        )
    }
}

extension AppLockService {
    /// An app lock with the App Lock Password on offer, kept in memory, for previews. It unlocks itself.
    static func preview(password: String?, wrongAttempts: Int = 0) -> AppLockService {
        let settings = AppLockSettingsStore(userDefaults: UserDefaults(suiteName: UUID().uuidString) ?? .standard)
        let service = AppLockService(
            settings: settings,
            authenticationService: DeviceAuthenticationService(policy: .alwaysAllow),
            passwordService: FakeAppLockPasswordService(
                password: password,
                wrongAttempts: wrongAttempts,
                deadline: .milliseconds(750),
            ),
            purgeSensitiveData: {},
        )
        if let password {
            // A password always starts the lock locked. Settings are only shown unlocked.
            Task {
                await service.unlock()
                await service.unlock(password: password)
            }
        }
        return service
    }
}
