/// The accessibility identifiers of the elements these tests use, as the views in `Vault/Sources/VaultiOS` set them.
///
/// Elements are found by these rather than by their text, which changes with the language.
enum AccessibilityIdentifier {
    enum Sidebar {
        static let items = "sidebar.items"
        static let settings = "sidebar.settings"
    }

    /// The cards in the feed, named by the kind of item.
    enum Feed {
        static let otpCode = "feed.item.otp-code"
        static let secureNote = "feed.item.secure-note"
        static let encryptedItem = "feed.item.encrypted-item"
    }

    enum Detail {
        static let done = "detail.done"
        static let edit = "detail.edit"
        static let unlock = "detail.unlock"
    }

    /// The editor of an existing item.
    enum DetailEditor {
        static let cancel = "detail.editor.cancel"
        static let save = "detail.editor.save"
        static let delete = "detail.editor.delete"
        static let confirmDelete = "detail.editor.delete.confirm"
        static let detailsStep = "detail.editor.step.details"
        static let contentStep = "detail.editor.step.content"
        static let securityStep = "detail.editor.step.security"
    }

    /// Checking a copy the user wrote down, from an item's page.
    enum WrittenCopy {
        static let open = "detail.check-written-copy"
        static let words = "written-copy.words"
        static let check = "written-copy.check"
        static let result = "written-copy.result"
    }

    enum EncryptedItem {
        static let password = "encrypted-item.password"
        static let decrypt = "encrypted-item.decrypt"
        /// Shown in place of the prompt for the password when the password is wrong.
        static let error = "encrypted-item.error"
    }

    enum SecureNote {
        static let contents = "secure-note.contents"
    }

    enum AppLock {
        static let offerPassword = "app-lock.recommendation.set"
        static let skipPassword = "app-lock.recommendation.skip"
        static let newPassword = "app-lock.password.new"
        static let confirmPassword = "app-lock.password.confirmation"
        static let passwordDone = "app-lock.password.done"
        static let cancelPassword = "app-lock.password.cancel"
        static let unlock = "app-lock.unlock"
        static let password = "app-lock.password"
        static let privacyCover = "app-lock.privacy-cover"
        /// The lock screen's message, named by the problem it shows.
        static let failedMessage = "app-lock.message.failed"
        static let unavailableMessage = "app-lock.message.unavailable"
        static let wrongPasswordMessage = "app-lock.message.wrong-password"
    }

    enum SuggestedPassword {
        /// The row that offers one, on every form that sets a password.
        static let suggest = "suggest-password"
        static let words = "suggested-password.words"
        static let another = "suggested-password.another"
        static let use = "suggested-password.use"
    }

    /// What the app shows once it's prepared a `TestVault`.
    static let testVaultPrepared = "ui-test-vault.prepared"

    enum Settings {
        static let list = "settings"
        /// The "Tap a Code To" picker, and its option to show a code's details.
        static let codeTapAction = "settings.code-tap-action"
        static let codeTapActionShowDetails = "settings.code-tap-action.showDetails"
    }
}
