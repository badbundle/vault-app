import AppKit
import Carbon.HIToolbox
import SwiftUI
import Testing
@testable import VaultMac
@testable import VaultMacShared

@MainActor
struct VaultMacFieldEditorTests {
    @Test
    func init_turnsOffEverythingThatLearnsFromWhatsTyped() {
        let sut = VaultMacFieldEditor(frame: .zero)

        #expect(!sut.isContinuousSpellCheckingEnabled)
        #expect(!sut.isGrammarCheckingEnabled)
        #expect(!sut.isAutomaticSpellingCorrectionEnabled)
        #expect(!sut.isAutomaticTextCompletionEnabled)
        #expect(!sut.isAutomaticTextReplacementEnabled)
        #expect(!sut.isAutomaticQuoteSubstitutionEnabled)
        #expect(!sut.isAutomaticDashSubstitutionEnabled)
        #expect(!sut.isAutomaticDataDetectionEnabled)
        #expect(!sut.isAutomaticLinkDetectionEnabled)
        #expect(sut.inlinePredictionType == .no)
        #expect(sut.writingToolsBehavior == .none)
    }

    @Test
    func copy_copiesTheSelectionThroughVaultsClipboardOnly() {
        let sut = VaultMacFieldEditor(frame: .zero)
        var copied: [String] = []
        sut.copyText = { copied.append($0) }
        sut.string = "not this, secret"
        sut.setSelectedRange(NSRange(location: 10, length: 6))
        let changeCount = NSPasteboard.general.changeCount

        sut.copy(nil)

        #expect(copied == ["secret"])
        #expect(NSPasteboard.general.changeCount == changeCount)
    }

    /// A private key is never copied, even while it's typed: Copy copies nothing, and Cut neither copies nor deletes
    /// (G105).
    @Test
    func copiesNothing_copyAndCutDoNothing() {
        let sut = VaultMacFieldEditor(frame: .zero)
        var copied: [String] = []
        sut.copyText = { copied.append($0) }
        sut.copiesNothing = true
        sut.string = "the private key"
        sut.setSelectedRange(NSRange(location: 4, length: 7))
        let changeCount = NSPasteboard.general.changeCount

        sut.copy(nil)
        sut.cut(nil)

        #expect(copied.isEmpty)
        #expect(sut.string == "the private key")
        #expect(NSPasteboard.general.changeCount == changeCount)
    }

    @Test
    func copy_nothingSelected_copiesNothing() {
        let sut = VaultMacFieldEditor(frame: .zero)
        var copied: [String] = []
        sut.copyText = { copied.append($0) }
        sut.string = "secret"
        sut.setSelectedRange(NSRange(location: 0, length: 0))

        sut.copy(nil)

        #expect(copied.isEmpty)
    }

    @Test
    func cut_copiesThroughVaultsClipboardThenRemovesTheSelection() {
        let sut = VaultMacFieldEditor(frame: .zero)
        var copied: [String] = []
        sut.copyText = { copied.append($0) }
        sut.string = "keep secret"
        sut.setSelectedRange(NSRange(location: 4, length: 7))

        sut.cut(nil)

        #expect(copied == [" secret"])
        #expect(sut.string == "keep")
    }

    @Test
    func services_getNothing() {
        let sut = VaultMacFieldEditor(frame: .zero)
        sut.string = "secret"
        sut.selectAll(nil)

        #expect(sut.validRequestor(forSendType: .string, returnType: nil) == nil)
        #expect(sut.validRequestor(forSendType: nil, returnType: .string) == nil)
    }

    @Test
    func menu_offersOnlyThePlainTextActions() {
        let menu = VaultMacFieldEditor.editingMenu()

        #expect(menu.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Cut", "Copy", "Paste", "Select All"])
    }

    @Test
    func fields_editWithTheVaultFieldEditor() {
        let textField = VaultMacTextFieldCell().fieldEditor(for: NSView())
        let searchField = VaultMacSearchFieldCell().fieldEditor(for: NSView())

        #expect(textField is VaultMacFieldEditor)
        #expect(textField?.isFieldEditor == true)
        #expect(searchField is VaultMacFieldEditor)
        #expect(searchField?.isFieldEditor == true)
        #expect((VaultMacNSTextField().cell as? VaultMacTextFieldCell) != nil)
        #expect((VaultMacNSSearchField().cell as? VaultMacSearchFieldCell) != nil)
    }

    /// AppKit sets the field editor up again from the field as editing starts: it stays as Vault set it.
    @Test(arguments: [true, false])
    func field_whileEditing_learnsNothingAndKeepsNoUndoHistory(isSearchField: Bool) throws {
        let window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 200, height: 100),
            styleMask: [],
            backing: .buffered,
            defer: true,
        )
        let field: NSTextField = isSearchField ? VaultMacNSSearchField() : VaultMacNSTextField()
        VaultMacFieldEditor.turnOffLearning(in: field)
        field.frame = .init(x: 0, y: 0, width: 200, height: 22)
        window.contentView?.addSubview(field)

        window.makeFirstResponder(field)
        let editor = try #require(field.currentEditor() as? NSTextView)

        #expect(editor is VaultMacFieldEditor)
        #expect(!editor.allowsUndo)
        #expect(!editor.isContinuousSpellCheckingEnabled)
        #expect(!editor.isAutomaticTextCompletionEnabled)
        #expect(!editor.isAutomaticSpellingCorrectionEnabled)
        #expect(editor.inlinePredictionType == .no)
        #expect(editor.writingToolsBehavior == .none)
    }

    /// Look Up has nothing to show, and so sends nothing to Apple's Look Up services.
    @Test
    func lookUp_offersNothing() {
        let sut = VaultMacFieldEditor(frame: .zero)
        sut.string = "secret"

        #expect(sut.quickLookPreviewableItems(inRanges: [NSValue(range: NSRange(location: 0, length: 6))]).isEmpty)
    }

    /// A note's editor has an undo history of its own, which it forgets as it goes, rather than the window's, which
    /// would keep what was typed after the sheet closes.
    @Test
    func noteEditor_undoHistory_isItsOwnAndForgottenAsItGoes() {
        let coordinator = VaultMacTextEditor.Coordinator(
            parent: VaultMacTextEditor(text: .constant(""), accessibilityLabel: "Note"),
        )
        let textView = VaultMacFieldEditor(frame: .zero)
        #expect(coordinator.undoManager(for: textView) === coordinator.undoManager)
        coordinator.undoManager.registerUndo(withTarget: textView) { _ in }
        #expect(coordinator.undoManager.canUndo)

        VaultMacTextEditor.dismantleNSView(NSScrollView(), coordinator: coordinator)

        #expect(!coordinator.undoManager.canUndo)
    }

    /// AppKit's text view doesn't follow SwiftUI's `disabled(_:)` by itself, and what was typed meanwhile would be
    /// lost.
    @Test(arguments: [true, false])
    func noteEditor_disabled_cannotBeEdited(isDisabled: Bool) throws {
        let host = NSHostingView(
            rootView: VaultMacTextEditor(text: .constant("Note"), accessibilityLabel: "Note").disabled(isDisabled),
        )
        host.frame = .init(x: 0, y: 0, width: 200, height: 100)
        host.layoutSubtreeIfNeeded()

        let textView = try #require(Self.descendants(of: host).compactMap { $0 as? VaultMacFieldEditor }.first)
        #expect(textView.isEditable == !isDisabled)
        #expect(textView.string == "Note")
    }

    /// Secure Keyboard Entry is system-wide, and already on while anything else has it, such as a locked screen's
    /// password field, so this only runs while nothing does.
    @Test(.enabled(if: !IsSecureEventInputEnabled(), "Something else has Secure Keyboard Entry on"))
    func focus_turnsOnSecureKeyboardEntryUntilItsLost() {
        let window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 200, height: 100),
            styleMask: [],
            backing: .buffered,
            defer: true,
        )
        let sut = VaultMacFieldEditor(frame: .init(x: 0, y: 0, width: 200, height: 20))
        sut.secureInput = VaultMacSecureInput(isAppActive: { true })
        let other = NSView(frame: .init(x: 0, y: 40, width: 200, height: 20))
        window.contentView?.addSubview(sut)
        window.contentView?.addSubview(other)

        window.makeFirstResponder(sut)
        #expect(IsSecureEventInputEnabled())

        window.makeFirstResponder(nil)
        #expect(!IsSecureEventInputEnabled())
    }

    @Test(.enabled(if: !IsSecureEventInputEnabled(), "Something else has Secure Keyboard Entry on"))
    func removedFromItsWindow_turnsOffSecureKeyboardEntry() {
        let window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 200, height: 100),
            styleMask: [],
            backing: .buffered,
            defer: true,
        )
        let sut = VaultMacFieldEditor(frame: .init(x: 0, y: 0, width: 200, height: 20))
        sut.secureInput = VaultMacSecureInput(isAppActive: { true })
        window.contentView?.addSubview(sut)
        window.makeFirstResponder(sut)
        #expect(IsSecureEventInputEnabled())

        sut.removeFromSuperview()

        #expect(!IsSecureEventInputEnabled())
    }

    /// Another app coming to the front turns it off, though the field keeps its focus behind it, and Vault coming
    /// back turns it on again, as AppKit's secure fields do.
    @Test
    func anotherAppInFront_turnsOffSecureKeyboardEntryUntilVaultIsBack() {
        let window = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 200, height: 100),
            styleMask: [],
            backing: .buffered,
            defer: true,
        )
        let app = VaultMacSecureInputTests.AppActivity(isActive: true)
        let switches = VaultMacSecureInputTests.Switches()
        let sut = VaultMacFieldEditor(frame: .init(x: 0, y: 0, width: 200, height: 20))
        sut.secureInput = VaultMacSecureInput(
            isAppActive: { app.isActive },
            turnOn: { switches.log.append("on") },
            turnOff: { switches.log.append("off") },
        )
        window.contentView?.addSubview(sut)
        window.makeFirstResponder(sut)
        #expect(sut.secureInput.isOn)

        app.isActive = false
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)

        #expect(window.firstResponder === sut)
        #expect(!sut.secureInput.isOn)

        app.isActive = true
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)

        #expect(sut.secureInput.isOn)
        #expect(switches.log == ["on", "off", "on"])

        window.makeFirstResponder(nil)
        #expect(switches.log == ["on", "off", "on", "off"])
    }

    // MARK: - Helpers

    private static func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
