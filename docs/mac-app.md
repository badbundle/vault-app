# The Mac app

The design of record for Vault on the Mac (VAULT-101), written for VAULT-102 before any code. Each sub-issue builds
part of it, and updates this file if what it finds changes the design. It was researched in October 2026, against
Xcode 27 and the macOS 27 SDK, for an app that runs on macOS 26 and later, as the Swift package already declares.

[`MANIFESTO.md`](../MANIFESTO.md) binds the Mac app exactly as it binds the iOS one, and
[`docs/security-model.md`](./security-model.md) gains the Mac's promises as they're built (see
[The security model](#the-security-model)).

## Contents

1. [Decisions](#decisions)
2. [What the Mac app is](#what-the-mac-app-is)
3. [Each iOS protection on the Mac](#each-ios-protection-on-the-mac)
4. [Packaging](#packaging)
5. [Modules](#modules)
6. [Validation](#validation)
7. [App Store screenshots](#app-store-screenshots)
8. [The security model](#the-security-model)
9. [Sub-issues](#sub-issues)

## Decisions

Bradley's, on VAULT-101 (2026-09-29):

1. **The Mac app requires an App Lock Password.** There's no unencrypted vault on the Mac. Setting the password is
   part of the first launch, it can't be skipped, and it can't be turned off. So the vault on the Mac is only ever
   the encrypted vault file (G33), and never depends on FileVault alone.
2. **No CLI, and no other way into the vault from outside the app.** The vault's data stays in the app. Only the app
   and its AutoFill extension can open it. Its widgets only show the codes the unlocked app hands them (decision 9).
   There are no XPC services, no URL schemes or App Intents that read items (the widget's own read only those codes,
   and aren't offered to Shortcuts or Spotlight), no AppleScript, no Services, no Shortcuts actions, no Spotlight or
   Quick Look extensions, and no files outside the App Group's container. The one URL scheme, `otpauth`, only fills in
   a new code from a site's setup link, for the user to save (VAULT-179, G119). The one activity it continues, the
   system's Credential Exchange, only brings codes from another app, for the user to choose from (VAULT-178, G120).

Following from those, and from the manifesto:

3. **Its own vault, with no sync** (G69). Items move between the Mac and other devices only as they do between
   iPhones: a backup restored from its PDF. The Mac shows the QR transfer for an iPhone or iPad to scan, but has no
   camera support, so it doesn't scan one (decision 10).
4. **A native SwiftUI macOS app**, not Mac Catalyst and not the iPad app on Apple silicon. It has its own UI module,
   `VaultMac`, on the same shared modules as the iOS app.
5. **The same App Store record and bundle ID** (`com.badbundle.vault`), with macOS added to it, for Universal
   Purchase. It's free, like the iOS app, with no in-app purchases.

Mine, for Bradley to review:

6. **It looks like Apple's Passwords app on the Mac.** The README's first tenet is that Vault should look like Apple
   made it, and Passwords is Apple's own app for codes and secrets. So the main window has three columns: a sidebar,
   a list of items with their live codes, and the selected item's page. Settings is the standard Settings window
   (⌘,), and About is the standard About window, from the Vault menu. That changes VAULT-105's sidebar, which listed
   Settings and About as sidebar entries.
7. **A team-prefixed App Group, and keychain access groups as on iOS.** The Mac app and its AutoFill extension
   share `442P244AFS.com.badbundle.vault`, rather than the iOS app's `group.com.badbundle.vault-group`: on the Mac, an
   App Group that starts with the team ID needs nothing registered for it, so any app of the team could claim it: no
   other Bad Bundle Mac app may. The keychain is as on iOS: the app's own
   group (`keychain-access-groups`, `…vault.private`), and a group the app shares with the extension only
   (`…vault.shared`) for the few items the extension reads too. See [Keychain](#keychain).

   This was first planned without `keychain-access-groups`, so that development builds needed no provisioning
   profile. VAULT-106 found the Mac refuses the data protection keychain (`errSecMissingEntitlement`) to an app with
   no profile, whatever its App Group. So development builds, and `make validate`, sign with a Mac development profile
   (see [Signing](#signing)).
8. **Secure Keyboard Entry while a Vault field has focus.** On the Mac, other apps can watch the keyboard, if the user
   has allowed them to (Input Monitoring), and that includes the search field, where killphrases and search
   passphrases are typed. So Vault turns on secure event input whenever one of its text fields has focus and Vault is
   the active app, as Terminal's Secure Keyboard Entry does, and not only in password fields.
9. **Widgets, the same as iOS's, that show codes only while Vault is unlocked.** Bradley's, on VAULT-115
   (2026-10-11). With the App Lock Password always on, iOS's rule (G44) would only ever show Vault as locked. So on the
   Mac, while Vault is unlocked, the app hands its widget extension the next few minutes of each code a widget may
   show, never a secret, and any lock takes them back, so the widgets show Vault locked. No secret ever leaves the
   encrypted vault (G33). See [Widgets](#widgets). iOS's widgets don't change.
10. **No camera.** Bradley's, on 2026-10-25, after App Review asked 2.2 to say how the Mac app uses the camera
    entitlement (guideline 2.4.5). Scanning with a Mac's camera is much less useful than with an iPhone's, so the
    Mac app has no camera scanner and no camera entitlement. A code is read from an image of its QR code, or typed in. Another device's
    vault comes to the Mac as a PDF backup, and the Mac can still show the QR transfer for an iPhone or iPad to scan.

## What the Mac app is

### The main window

One main window, as Passwords has. Opening another isn't offered (no ⌘N for windows: ⌘N adds an item).

- **Sidebar:** Items (all of them), then each tag, then Backups. A tag's row filters the list, as the tag filter does
  on iOS.
- **The list:** each item's row shows its name, and for a code, its live code with its timer. Show Next Code works as
  on iOS. Clicking a code copies it, or opens its page, as Tap a Code To says.
- **The item's page:** the selected item, with the same content as on iOS. Edit opens the item's editor in a sheet
  (see [Adding and editing items](#adding-and-editing-items)).
- **The toolbar:** the search field, and + for a new item. Search works exactly as on iOS: hidden items only appear
  while the whole search is their passphrase (G8), and a killphrase deletes its item at once, without saying so (G1,
  G2).
- **Backups:** the same page as on iOS, in the window's content area: the backup password, Keep a Backup, Move to
  Another Device, Auto-Backup, Restore, Check a Backup and Split Backup.

While Vault is locked, every window shows only the lock screen. Sheets are closed, and each of the Settings window's tabs shows
that Vault is locked, with a button that brings the main window forward to unlock it.

### Menus and shortcuts

The standard menus, with Vault's commands in them:

| Command | Shortcut | Menu |
| --- | --- | --- |
| New Recovery Phrase | ⌘N | File |
| New Private Key | | File |
| New Note | ⇧⌘N | File |
| New Code | | File |
| Find | ⌘F | Edit (focuses the search field) |
| Copy Code | ⌘C | Edit (with an item selected and no text selected) |
| Edit Item | ⌘E | Item (while the item's page shows it) |
| Delete Item | ⌘⌫ | Item (asks first; while text has focus, ⌘⌫ deletes text as usual) |
| Lock Vault | ⌃⌘L | Vault |
| Settings… | ⌘, | Vault |
| About Vault | | Vault |
| Vault Help | ⌘? | Help (opens the Help window) |
| Rate Vault on the App Store | | Help (opens Vault's page in the App Store) |

There's no Undo for anything that changes the vault (C6). The Edit menu's Undo and Redo are only for text being typed.

### Settings, Help and About

The Settings window (⌘,) has two tabs, in its toolbar as a Mac settings window's are, with every setting that means
something on the Mac, at iOS's defaults (C7). Its tab view is the window's root, which is what puts the tabs in the
toolbar, so each tab shows that Vault is locked on its own. Each tab is sized for its rows, and scrolls at larger text
sizes:

- **General:** Tap a Code To, Show Next Code, the Clear Clipboard time, Universal Clipboard for codes and for notes
  (both off), and Lock New Items.
- **Security:** Require Unlock, Hide While Recording, the App Lock Password (Change Password, Set Duress Password and
  Erase Vault After 10 Failed Passwords, each with the current password, in a sheet), Keep Out of Time Machine (see
  [Time Machine](#time-machine)), and the Danger Zone's Delete All Data, which asks first and then for Touch ID or the
  Mac's password (G15).

Not on the Mac: Turn Off Password (G85), App Lock itself, which the password keeps on, Show in Spotlight, which is
always off with the password on (G49), and Show New Codes in QuickType, as there's no QuickType to fill (see
[QuickType and AutoFill](#quicktype-and-autofill)).

The Help window (⌘?) has the iOS app's FAQ pages, worded for either device, then the terms of use, the privacy
policy, the libraries Vault uses and where its source is. The About window has the version, links to those pages,
Rate Vault on the App Store, which is in the Help menu too and opens Vault's page in the App Store, the other Bad
Bundle apps (`BadBundleApps`), and at the bottom, closed until you open it, a list of the memory protections that are
on (G101). The Mac app never asks for a rating itself (G107). Neither window shows anything from the vault, so neither
waits for it to be unlocked.

### Adding and editing items

New Recovery Phrase, New Private Key, New Note and New Code, in that order, in the File menu and behind the toolbar's
+, open the editor in a sheet, as Edit does for the open item. The list offers them too, as buttons, while the vault has
no items, so a new person's first view points at recovery phrases and private keys. Each editor is one form, rather
than iOS's steps, with the same fields and checks, on the same shared view models (`OTPCodeDetailViewModel`,
`SecureNoteDetailViewModel`, `RecoveryPhraseDetailViewModel` and `PrivateKeyDetailViewModel`) and
`VaultDataModelEditorAdapter`:

- **A code's key** is typed in, or read from an image of its QR code the user chooses (Vision). Either way, it's
  checked as on iOS before it fills the form (G77). There's no camera scanner (decision 10).
- **Import from Google Authenticator** reads its export's QR codes from one or more images the user chooses, then lists
  the accounts to add, without their keys (G114). An export found by the single-image button opens the import too.
- **A note** can have a password of its own. It counts once it's typed the same twice, and is never stored (G42).
  Once a note or recovery phrase is saved, its page asks for the password again.
- **A recovery phrase** is checked against its standard's word list and checksum as it's typed, each word in a secure
  field, and always has a password of its own (G41).
- **A private key** is recognized and checked as it's typed or pasted, in a field of Vault's own whose Cut and Copy do
  nothing, and always has a password of its own. An existing key is masked until it's clicked, and the key is masked
  whenever Vault isn't the active app (G102, G105).
- **Privacy & Security** is per item only, as on iOS (C1, C8, C9): lock, visibility with a search passphrase, and a
  killphrase.
- **Deleting** asks first, from the editor or Delete Item, and can't be undone (C6).

Locking Vault closes the sheet, and what was typed into it is dropped.

Check a Written Copy, on a recovery phrase's page or a private key's, opens a sheet too, on the shared
`WrittenCopyCheckViewModel`: what the user's copy says is typed into a field whose Cut and Copy do nothing, and the
sheet says where it's different. It closes, and forgets what was typed, once Vault isn't the active app, as the item's
page locks then (G118).

A site's setup link (`otpauth://`) opens the new code's editor, filled in, as reading its QR code would. While Vault is
locked it waits in memory until the user unlocks, and it's dropped if they switch to another app first. While an item is
being edited, the link is ignored and the sheet says so (G119).

Codes that another app sends through the system (Credential Exchange) open a sheet that lists them, to choose which to
add, as an import from Google Authenticator does. They wait for the user to unlock, and are ignored while an item is
being edited, in the same way. Only codes are taken in: anything else is counted, and said to be left out (G120).

## Each iOS protection on the Mac

### App Lock and the App Lock Password

- **The first launch** asks for an App Lock Password before anything else, with the same rules (G27) and the same
  warning that it can't be reset (G30). There's nothing to skip to, and Settings has no Turn Off Password.
- **Unlocking** is LocalAuthentication first, with `deviceOwnerAuthentication`: Touch ID, an Apple Watch, or the
  Mac's login password. Then the App Lock Password, through the shared `AppLockService`, `VaultUnlockService` and
  `AppLockPasswordUnlocker`, with the same deadline (G11), counter and waits (G19, G26). A Mac with no login password
  is like an iPhone with no passcode: Vault says to set one, and never gets as far as the App Lock Password (G25).
- **Duress passwords and erasing after 10** are the shared code, and work exactly as on iOS (G10–G21, G76).
- **There's no plain store on the Mac.** iOS sets the password by converting its SQLite store into the encrypted vault
  (`VaultEncryptionConverter`). The Mac's first launch converts an empty in-memory store the same way, so it reuses the
  converter's verified, crash-safe commit, and no SQLite store is ever written to disk. After an erase, the Mac goes
  back to its first launch, and the fresh store the erase leaves is in memory too.
- **Key derivation** is calibrated on the Mac that sets the password, as on iOS (G64): 64 MiB, and the 1, 2 or 4 lanes
  and 3–128 passes that fit the most work in about a second. On an M5 Max, that's 4 lanes and 128 passes, the
  ceiling, in about 0.85 s. A vault set up before VAULT-128 keeps its half second, one lane and 3–32 passes.

### Locking

The Mac locks the vault, dropping its items, caches, search and keys (G29):

- **at once, whatever the Require Unlock delay,** when the screen locks (`com.apple.screenIsLocked`), the screen saver
  starts, the displays sleep, the Mac sleeps (`NSWorkspace.willSleepNotification`), or the user switches to another
  account (`NSWorkspace.sessionDidResignActiveNotification`). These are the Mac's equivalents of iOS's
  `protectedDataWillBecomeUnavailable`;
- **when another app comes to the front,** straight away or once the Require Unlock delay has passed with Vault still
  behind (G22). The default is Immediately, as on iOS. Hiding Vault (⌘H) counts as leaving it. Coming back to the
  front starts unlocking by itself, as the iOS app does coming back to the foreground. Vault's own Touch ID or password
  prompt isn't another app, though macOS shows it from a process of its own, so Vault stops being the active app while
  it's up: Vault is only inactive then, as the iOS app is under its own Face ID prompt, and an ordinary app coming to
  the front while it's up is still leaving. Taking the prompt for leaving locked Vault again behind it, and asked again,
  forever (VAULT-119);
- **from the Vault menu,** with Lock Vault (⌃⌘L);
- **when the main window closes,** even with Settings, Help or About still open, which keep Vault running;
- **when a window is minimised,** and its contents hide until it's back, so the Dock's image of it shows nothing from
  the vault (`VaultMacWindowPrivacy`);
- **when it quits,** which closing its window does, as for a single-window Mac app. Every launch starts locked, as on
  iOS.

`VaultMacLockTriggers` listens for all of them. Locking also clears what Vault copied, closes any Open, Save or Print
panel, and goes back to Items in the sidebar, so nothing of one vault is left for the next to show (C2). The lock
screen forgets a password typed before Vault locked again.

Before the first launch's password is set, the lock isn't on yet, so nothing locks: there's nothing in the vault. If
another app comes to the front while the password is being set, from its Touch ID prompt on, Vault locks as soon as
it's set, whatever the delay, so coming back asks for it (G85).

iOS shows a privacy cover while the app is inactive, for the app switcher. The Mac has no app switcher snapshot, and a
window left on screen behind another app is what the Require Unlock delay chose to keep. So the Mac has no privacy
cover: with the delay at Immediately, leaving Vault locks it.

Locked items lock as on iOS (G32): a locked item's page shows nothing of it until Touch ID or the Mac's password
passes, and asks again whenever it's opened. A recovery phrase or a private key always asks, whatever its stored lock
state, once its own password has opened it, and again once Vault stops being the active app (G41, G105).

### Hide While Recording

iOS can only notice the screen being captured, and cover the app (G24). On the Mac, a window whose `sharingType` is
`.none` can't be read by other processes, so it's left out of screenshots, screen recordings, screen sharing and
AirPlay. Hide While Recording, on by default (C7), sets it on every Vault window, including the Settings and About
windows, sheets and alerts. That's stronger than iOS: nothing captures Vault's windows at all, rather than a cover
going up once capture is noticed.

It depends on macOS honouring `sharingType`, which `RELEASE.md`'s Mac checks test by hand on each macOS version.
Turning the setting off sets `.readOnly`, the system's default.

`VaultMacWindowPrivacy` sets it on every window of Vault's as it opens, and again each time one updates, so a sheet or
alert has it as soon as it appears, and a change to the setting reaches every window at once. The one exception is a
debug build launched for the App Store screenshots, which shows only the demo vault and captures its own windows (see
[App Store screenshots](#app-store-screenshots)); a release build has no screenshot mode. Panels macOS shows for
Vault, such as the Open panel, are drawn by macOS, not Vault, and show only files.

### Other ways a window's contents could leak

- **Mission Control, App Exposé, Stage Manager and the Dock's previews:** once locked, the main window shows only the
  lock screen and Settings only that Vault is locked; Help and About have nothing from the vault. Within a Require
  Unlock delay, they show a window as it was left. Minimising a window locks Vault first and hides its contents.
- **State restoration:** off for every window (`restorationBehavior(.disabled)`, and `isRestorable = false`), so
  macOS never saves a window's contents to disk. No window can be a tab, either.
- **Window titles** are only ever "Vault", "About Vault", "Vault Help" and the Settings window's tab, never an item's
  name, so the
  Window menu, Mission Control's labels and accessibility tools show nothing else.
- **No Handoff** (`NSUserActivity`), **no Share menu** for items, and **no Quick Look** or other extensions.
- **The Services menu** gets nothing from Vault's fields: they offer no Services.
- **Accessibility:** apps the user has allowed to control the Mac (Privacy & Security → Accessibility) can read the
  text of any window, Vault's included. That's an accepted limit, as a screen reader needs it.
- **Windows macOS draws for Vault** aren't Vault's to hide from capture: the Open panel's preview of an image chosen
  to read a code from, an input method's candidate window, Hover Text and Zoom, and the Touch ID prompt. An
  accepted limit.
- **Look Up** (a force click, or ⌃⌘D) has nothing to show in Vault's fields, so no word goes to Apple's Look Up
  services.

### The clipboard

The same rules as iOS (G50), with AppKit's equivalents:

- Everything Vault copies is marked with `org.nspasteboard.ConcealedType` and `org.nspasteboard.TransientType`, so
  clipboard managers neither show nor keep it.
- It's kept to this Mac with `NSPasteboard.prepareForNewContents(with: .currentHostOnly)`, unless Universal Clipboard
  is allowed for that kind of text, which it isn't by default (C7).
- It's cleared after the Clear Clipboard time, 1 minute by default. AppKit has no expiry date, so Vault clears it
  itself, and only if the pasteboard's `changeCount` shows it still holds what Vault put there. Quitting Vault, which
  ends that timer, clears it at once.
- Every copy goes through `VaultMacPasteboard`: clicking a code in the list (or opening its page, as Tap a Code To
  says), Copy Code on its page, and Copy (⌘C) while no text has focus. The Edit menu's Copy goes to the text that has
  focus otherwise.
- An item's page shows its text without letting it be selected, so nothing on it is copied around Vault's clipboard:
  a note has Copy Note instead.
- A locked code asks for Touch ID or the Mac's password before it's copied (G32). If Vault locks while that prompt is
  up, passing it copies nothing, and nothing is copied while Vault is locked (G86).
- Locking clears it at once, so what was copied from one vault isn't there for the next (C2).
- Recovery phrases and private keys can't be copied (G41, G103, G105), and a drag out of the list gives only the
  item's ID (G51).

Whether macOS 26's own clipboard history, in Spotlight, keeps concealed and transient items is checked by hand
(`RELEASE.md`), and becomes an accepted limit if it does.

### The keyboard and text

Every text field turns off what could learn from it or send it elsewhere (G52, G89):

- autocorrection, spelling and grammar checking, text completion, inline predictions and every substitution;
- Writing Tools;
- the Services menu.

SwiftUI's `TextField`, `TextEditor` and `searchable` edit with AppKit's shared field editor, which turns some of these
on and doesn't let Vault turn them all off. So every field the user types into, other than a secure field, edits with
`VaultMacFieldEditor`, an `NSTextView` with all of them off: `VaultMacTextField` and `VaultMacSearchField` (thin
`NSTextField` and `NSSearchField` wrappers that hand their cells that field editor) and `VaultMacTextEditor`, for a
note. `VaultMacTextInputDeclarationTests` fails for any of SwiftUI's own in the Mac app's sources.

Secure fields, for passwords, passphrases, killphrases and a recovery phrase's words, are SwiftUI's, which AppKit
already keeps from learning or copying. As on iOS, each declares `secretTextInput()`, the Mac's counterpart, and
`SecretTextInputDeclarationTests` fails for any that doesn't.

A single-line field keeps no undo history, as its text can be a killphrase or a search passphrase, and AppKit's
setting up of the field editor as editing starts can't turn any of the above back on: each field's cell sets it up
again (`VaultMacFieldEditor.keepPrivate(_:)`). A note's editor has an undo history of its own, which it forgets as the
sheet closes.

Decision 8: Secure Keyboard Entry (`EnableSecureEventInput`) is on while a `VaultMacFieldEditor` has focus and Vault
is the active app (`VaultMacSecureInput`). It's off again as soon as the field loses focus or leaves its window, or
another app comes to the front, as it's for the whole Mac while it's on, and on again once Vault is back with the field
still focused, as AppKit's secure fields have it. A secure field turns it on itself.

A field's menu offers only Cut, Copy, Paste and Select All, Cut and Copy go through Vault's clipboard as details that
never leave this Mac (G51, G87), and text can't be dragged out of a field.

### Launch arguments

On the Mac, an app's launch arguments go into a defaults domain that every defaults read checks first. Vault's
settings are only ever changed in Settings, so `VaultMacScene` takes every `vault.` key out of that domain before
anything reads a setting (`VaultMacSettingsArguments`).

### Keychain

Vault already uses the data protection keychain (`kSecUseDataProtectionKeychain`) everywhere, which is what macOS
needs for the iOS keychain's behaviour: no prompts, no access lists, and items that never sync
(`kSecAttrSynchronizable` false).

On the Mac, the data protection keychain only answers an app whose provisioning profile grants it a keychain access
group: without one, every call fails with `errSecMissingEntitlement`, App Group or not (found in VAULT-106). So the Mac
app has `keychain-access-groups`, and its App Group is a keychain access group too:

- the killphrase and search passphrase keyrings the keychain still holds are in the app's own group,
  `442P244AFS.com.badbundle.vault.private`, which the AutoFill extension can't read: the empty store's before the
  first password, which setting it moves into the vault, and those vaults made before VAULT-127 used.
  `VaultMacRoot.keychain` names that group, so the app never reads one of its own items from the App Group either.
  The backup password and each vault's own keyrings are inside each encrypted vault, as on iOS with the password on;
- the attempt counter, the wrap stamp and the app lock's device settings are in the group the app shares with the
  AutoFill extension, `442P244AFS.com.badbundle.vault.shared`, as on iOS (VAULT-129). The AutoFill extension's only
  keychain access groups are that one and the App Group's, `442P244AFS.com.badbundle.vault`, which holds the device
  key. The Mac never makes a device key, as its password is always on, but the shared code looks for one there;
- the codes the app hands its widgets, and a widget's note of a code it copied, are in the widgets' own group,
  `442P244AFS.com.badbundle.vault.widgets`, which only the widget extension shares, and which is its only keychain
  access group (see [Widgets](#widgets)).

The app's own group isn't named for the app, as the iOS app's is, because on the Mac that name is the App Group's, and
the extension would read it too (found in VAULT-112).

Before VAULT-129, the attempt counter, the wrap stamp and the device settings were in the App Group's group, which
every member of the App Group has: on iOS, that includes the widget extension, which needs the App Group to read the
vault.
The Mac's widget extension already had no App Group, but the items moved on both platforms, so they're kept the same
way on each (`SharedKeychainItem`). Each launch of the app, and each start of the AutoFill extension, moves what's
still in the App Group's group (`SharedKeychainItems`), the attempt counter holding its lock while it does:

1. it reads the item there, with its accessibility;
2. adds a copy to the shared group, with the same bytes and accessibility, never synced, unless the shared group has
   it already, in which case that's kept, as everything writes there, having read it first;
3. reads the shared group's back, and checks it;
4. and only then deletes the App Group's.

A step that fails leaves the App Group's item where it is, and the next launch tries again. Until then, everything
reads the shared group, then the App Group's, then the shared group again, in case a move finished in between, and
writes only the shared group. Removing an item, as an erase does, deletes it from both, the App Group's first. So the
count of wrong passwords is never lost or lowered, and an erase leaves nothing in either. A development vault moves the
same way, the first time a build with VAULT-129 launches; a build from before it would no longer find them, and read
the device settings from the defaults again.

Erasing after failed passwords and the Require Unlock delay, the settings that protect the vault and only weaken with
the password or Touch ID, are kept in the keychain too, in one item on this Mac only
(`AppLockDeviceSettingsKeychainStorage`), rather than in the App Group's defaults, where iOS keeps them. A process the
user allows into the App Group's container could change its defaults, but not Vault's keychain items (VAULT-118). The
first time they're read, what an earlier version kept in the defaults moves into the keychain, and the defaults are
never read for them again. If the keychain can't be read, each reads as its safer value: the delay as Immediately,
erasing as on in Settings, and an attempt at the password that depends on erasing isn't made
(`AppLockSettingsStore`, `AppLockPasswordUnlocker`). An erase keeps the item, with erasing off, so they're never read
from the defaults again. The item also keeps whether the user has turned Keep Out of Time Machine off (see
[Time Machine](#time-machine)). Vault's other settings, such as Hide While Recording, which anyone at the unlocked Vault can
change, stay in the defaults.

Each vault keeps its killphrase and search passphrase keyrings inside its encryption (VAULT-127), so moving to
another Mac with Migration Assistant or a Time Machine restore brings them with the vault file, and its killphrases
and search passphrases work there. A vault made before that takes its copy of the keychain's the first time it opens:
one that hasn't opened since the update still needs this Mac's keychain, so open each vault once before moving, or
move with a Vault backup, which carries them (G7, G100). See "Each vault's keyrings" in
[`on-device-encryption.md`](./on-device-encryption.md).

### Spotlight

Always off. On iOS, Show in Spotlight only works while App Lock is off (G49), and the Mac's password is always on. The
Mac's Settings don't offer it, and the Mac app never touches Core Spotlight.

### QuickType and AutoFill

- **Suggestions:** macOS's credential identity store is what lists codes in Safari's suggestions, as QuickType does on
  iOS. With the password always on, it's kept empty and never written (G46).
- **AutoFill:** since macOS 15, a credential provider extension can fill one-time codes, with `ProvidesOneTimeCodes`
  in its `ASCredentialProviderExtensionCapabilities` and `prepareOneTimeCodeCredentialList(for:)`. VAULT-112 checked
  the macOS 27 SDK: `ASOneTimeCodeCredential`, `ASOneTimeCodeCredentialRequest`,
  `prepareOneTimeCodeCredentialList(for:)` and `completeOneTimeCodeRequest(using:)` are all there, available from macOS
  15, as on iOS 18. So the Mac has an AutoFill extension, `VaultMacAutofill`, under the iOS AutoFill rules (G95):
  - its sheet asks for Touch ID or the Mac's password, then the App Lock Password, with its own app lock, which starts
    locked (G25, G48);
  - its attempts are counted with the app's (`AutofillVaultService`), and it never makes the last one before the
    vault would be erased: that one is only ever made at the app's lock screen (G20);
  - it locks the vault again when the Mac locks, sleeps or its screen saver starts (`VaultMacLockingEvents`, the
    app's `VaultMacLockTriggers`' lists),
    and at the end of every request (G29);
  - it never offers a locked or hidden code, and its search never checks killphrases: their keys are never loaded in
    the extension (G2, G47);
  - Hide While Recording keeps its sheet out of every capture, as it does the app's windows (G24, G91).

  It also locks when the user goes to another app, as the app does, and asks again when they're back. Its own Touch ID
  or password prompt coming to the front isn't the user going to another app. It offers
  time-based codes only: filling a counter-based one would move its counter on, which only the app does. Its search
  field copies nothing, as the extension ends with the request, before a copy could be cleared.

  With the identity store empty, nothing is filled without the sheet: `provideCredentialWithoutUserInteraction(for:)`
  always asks for it, and each request empties the store again. Until Vault's first launch has set the App Lock Password, the sheet says to open Vault. The
  extension never touches `VaultMacRoot`, which recovers and converts the vault at the app's launch: it only reads
  the vault as the app left it, from the App Group.

  The sheet is shown inside the app it fills, through a view macOS draws there, so whether its window's
  `sharingType` keeps it out of captures is checked by hand (`RELEASE.md`); if macOS doesn't honour it, that's an
  accepted limit. Show New Codes in QuickType isn't offered on the Mac, as there's
  no QuickType for it to fill.

  Whether Safari offers Vault's codes as its headers say is checked by hand (`RELEASE.md`, "Checking a build on a
  Mac").

### Widgets

Decision 9: the Mac has the iOS widget, in the small size (the Lock Screen's sizes aren't on the Mac), set up the
same way, with the same views, built from the same code (`VaultiOSWidgets`). Only where its codes come from differs.
An iOS widget opens the vault itself while the App Lock Password is off, and shows it locked while it's on (G44). The
Mac's password is always on, and its widget extension never opens the vault: it has nothing to open it with. Instead
(G98):

- **While Vault is unlocked, the app hands over codes** (`VaultMacWidgetCodes`). It works out, off the main actor,
  each time-based code a widget may show (`VaultItemWidgetEligibility`: never a locked or hidden one, and a code with a
  killphrase like any other, G5, G45) for the next five minutes (`WidgetCodeHandoff.window`): the code for each period,
  with its site, account and number of digits. Never a secret, so the widget extension can't work out any other code,
  and has nothing once these run out. It does this when Vault unlocks, whenever its items change, and every two and a
  half minutes while it stays unlocked, so the codes never run out while it is. Before the password is first set
  there's no vault, so nothing to hand over.
- **Where it keeps them** (`WidgetCodeHandoffStore`): a keychain item in the widgets' own keychain access group,
  `442P244AFS.com.badbundle.vault.widgets`, which only the app and the widget extension have, readable only while the
  Mac is unlocked, and never synced or restored elsewhere (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`). It's all
  the app shares with the widget extension, which has no App Group (see [Keychain](#keychain)), so it reads nothing
  of the App Group's container, defaults or keychain items.
- **Any lock takes them back at once**, whatever locked Vault (see [Locking](#locking)): it's the first thing the
  lock's purge does. The keychain item is deleted, or if that fails, as it can while the Mac locks, replaced with one
  that has no codes and has already expired. If neither can be done, the app tries again every ten seconds until it
  can, or the codes would have run out anyway, and the extension can't read them while the Mac stays locked; at worst
  they run out by themselves, within five minutes. Quitting does the same, and so does every launch, in case Vault
  last stopped without locking. Codes worked out before a lock are never handed over after it: handing over happens on
  the main actor, as locking does, and only if Vault hasn't locked since. An erase deletes the item too.
- **Each change reloads the widgets** (`WidgetCenter`). A widget's timeline holds one entry for each period's code,
  then Vault locked once the codes run out, so if macOS holds a reload back, a widget goes on showing the codes it had
  for at most five minutes, and never a stale one.
- **Counter-based codes aren't on the Mac's widgets.** A counter-based code stays usable until it's used, so it's
  never worked out ahead, and only the app moves a counter on: the Mac's AutoFill offers time-based codes only too.
- **While Vault is locked, a widget shows it locked, and its settings list no codes.** A widget set up for a code
  that's gone, or that a widget may no longer show, shows it unavailable, as on iOS (C2).
- **Copying a code from a widget** asks for the Mac to be unlocked, as on iOS (G45). The widget extension puts it on
  the clipboard as the app does (G87): concealed, transient and kept to this Mac, whatever Universal Clipboard allows,
  as on iOS. AppKit's clipboard has no expiry, the extension doesn't run long enough to clear it, and it has no App
  Group to read the Clear Clipboard time from. So it leaves the app a note (`WidgetCopiedCodeStore`): the clipboard's
  change count and when it copied, nothing of the code, as a keychain item in the widgets' group, readable once the
  Mac has been unlocked after starting up, so the app can read it as the Mac locks. Then it posts a Darwin
  notification, which a sandboxed extension can post with no App Group. The app takes the note when it hears that,
  and whenever it becomes active, locks, quits or launches, in case it didn't, and clears the code as one of its own
  copies: once the Clear Clipboard time has passed since it was copied, or when Vault locks or quits, unless something
  else was copied since (`VaultMacWidgetCopies`). Any process can post the notification, but that only has the app
  look for a note, which only the app and the widget extension can write.
- **No links.** The Mac app has no URL scheme for its items (decision 2), so clicking a widget anywhere but its code opens Vault, as
  any widget does, and the widget's actions aren't offered to Shortcuts or Spotlight (`isDiscoverable`).

Vault is unlocked only while it's the active app, unless Require Unlock has a delay (see [Locking](#locking)), so a
widget shows codes on the desktop only while Vault's in front, or within that delay.

What this leaves, which `docs/security-model.md` lists under Accepted limits:

- if macOS doesn't reload a widget when Vault locks, or Vault stops without locking, as when it crashes, or the codes
  can't be deleted or replaced as the Mac locks and the Mac is unlocked again before they can, the widget can go on
  showing the codes it was given until they run out, five minutes at most;
- widgets are drawn by macOS, not Vault, so Hide While Recording doesn't keep them out of captures;
- a widget's settings keep the site and account of the code it was set up with until it's removed, as on iOS (G44),
  and with a duress vault open, a widget set up for another vault's code shows it unavailable, as for a code that's
  been deleted.

### Backups, restore and transfer

All of it is the shared code, so every backup and transfer rule holds as it does on iOS (G54–G62, G77–G79, G93). The
sidebar's Backups lists the pages in the window's middle column, with when this Mac last backed up, and the open page
is in the detail column.

- **Backup Password:** whether it's set, and setting or changing it in a sheet, after Touch ID or the Mac's password,
  with the App Lock Password's rules (G27). Each vault has its own (G17).
- **Keep a Backup** saves the encrypted PDF through `NSSavePanel`, straight to where the user chooses, named as on
  iOS, or prints it with `NSPrintOperation`. There's no temporary file of Vault's and no share sheet, so G43 and G53
  don't apply. It's logged as a backup once it's saved, or printed or saved as a PDF from the print panel. The print
  panel's PDF menu can also open it in Preview or send it on, as macOS offers for anything printed: an accepted limit.
- Every Open and Save panel starts in Documents, never the last folder AppKit remembers for the app, which could be
  where another vault's backups are, and an erase forgets those folders.
- **Move to Another Device** shows the transfer's QR codes, for an iPhone or iPad to scan, two seconds each. Closing
  the page, or locking, stops them and forgets the encrypted vault they carried (`DeviceTransferExportViewModel.stop()`).
- **Auto-Backup** writes to a folder the user picks with `NSOpenPanel`, such as one in iCloud Drive, whenever the vault
  changes while the backup password is loaded: after a Backups page has asked for Touch ID or the Mac's password,
  until Vault locks, as on iOS. Otherwise the page and the list say it needs attention, and the next change after it's
  loaded, or Back Up Now, backs everything up. Vault keeps access to it across launches with a security-scoped bookmark (`.withSecurityScope`, made and
  read so on macOS by `iCloudDriveProvider`), as iOS keeps its folder. If the folder moves and the bookmark goes
  stale, the user chooses it again.
- **Restore** reads a PDF the user picks. It always asks for the backup's own password (G59),
  after Touch ID or the Mac's password (G31), and asks again once the page closes, or Vault stops being the active
  app with no import open. An empty vault imports; otherwise Merge or Replace, as on iOS.
- **Check a Backup** reads a PDF the user picks and asks for its password, as Restore does, then says only that it
  opens (G106). It changes nothing, so it doesn't ask for Touch ID or the Mac's password first.
- **Split Backup** makes the three sheets as on iOS, and needs the backup password typed after Touch ID or the Mac's
  password (G116). Each sheet is printed, or saved through `NSSavePanel`, on its own, with no temporary file of
  Vault's. To open a backup with two, Use Split Backup reads pictures or PDFs of them the user picks, as the Mac app
  doesn't use the camera (G90).
- **Adding a code** can also read a QR code from an image file the user picks, with Vision's barcode detection.

## Packaging

### Targets

In `VaultApp/VaultApp.xcodeproj`, beside the iOS targets, which don't change:

| Target | Kind | Bundle ID |
| --- | --- | --- |
| `VaultMacApp` | macOS app, SwiftUI `App` lifecycle, built as `Vault.app` | `com.badbundle.vault` |
| `VaultMacAutofill` | credential provider extension (VAULT-112) | `com.badbundle.vault.VaultAutofill` |
| `VaultMacWidgets` | widget extension (VAULT-115) | `com.badbundle.vault.Widgets` |
| `VaultMacAppTests` | tests that run inside the launched app | `com.badbundle.vault.MacAppTests` |
| `VaultMacAppUITests` | macOS UI tests | `com.badbundle.vault.MacUITests` |

The Mac app's `@main` is as thin as the iOS app's: one scene from `VaultMac`, `VaultMacScene`, which has the main
window, the About window and Settings. Its icon is an Icon Composer document, `VaultMacApp/AppIcon.icon`, which
`make app-icon` renders from the iOS icon's artwork: the door and wheel full bleed on a white fill, or silver on near
black in the dark appearance, flat as on iOS. macOS 26 masks it to its own rounded square, and Xcode compiles it into
every size the app and the App Store take. An image with its own corners and shadow, as Mac icons were drawn before
macOS 26, is shrunk onto a grey tile (VAULT-125). It's built for Apple silicon and Intel,
with a deployment target of macOS 26. It ships with the iOS app, always with the same version and build number
(VAULT-136): every target's version is in `VaultApp/Version.xcconfig`, and the release lane builds both platforms with
one build number, by `RELEASE.md`'s global rule.

### App Sandbox

The App Store needs the sandbox, and it's what keeps other apps out of Vault's container. The Mac app has only these
entitlements:

| Entitlement | Why |
| --- | --- |
| `com.apple.security.app-sandbox` | Required. |
| `com.apple.developer.authentication-services.autofill-credential-provider` | Required by the App Store for an app that contains an AutoFill extension: an upload without it is rejected (error 90729). The app never writes the credential identity store, which stays empty on the Mac. |
| `com.apple.security.application-groups`: `442P244AFS.com.badbundle.vault` | The vault file and the settings the AutoFill extension shares, and a keychain access group. |
| `com.apple.security.files.user-selected.read-write` | Saving a backup, choosing the auto-backup folder, and restoring or reading an image. |
| `com.apple.security.files.bookmarks.app-scope` | Keeping the auto-backup folder across launches. VAULT-110 checks whether macOS 26 still needs it. |
| `com.apple.security.print` | Printing a backup. |
| `com.apple.security.hardened-process`, with `…hardened-heap`, `…checked-allocations`, `…checked-allocations.enforce-checked-pointer-arithmetic-overflow` and `…dyld-ro` on, and `…enhanced-security-version-string` and `…platform-restrictions-string` at `2` | Apple's Enhanced Security (G101). The app and both extensions include the `arm64e.x1` slice required for checked pointer arithmetic on supported Macs. Only iOS adds `…checked-allocations.enable-pure-data` and `…checked-allocations.no-tagged-receive`. |
| `keychain-access-groups`: `442P244AFS.com.badbundle.vault.private`, then `442P244AFS.com.badbundle.vault`, then `442P244AFS.com.badbundle.vault.shared`, then `442P244AFS.com.badbundle.vault.widgets` | The app's own keychain items, which neither extension can read, then the App Group's, then those it shares with the AutoFill extension only, then the codes it hands its widgets. |

The provisioning profile adds two more, which name the app and its team: `com.apple.application-identifier` and
`com.apple.developer.team-identifier`.

It never has:

- **network entitlements** (`network.client`, `network.server`): Vault makes no network requests (G70), and without
  them, the sandbox makes sure it can't;
- a keychain access group but its own, the App Group's, the one it shares with AutoFill and its widgets', or iCloud
  entitlements (G69);
- temporary exceptions, file access beyond user-selected files (downloads, pictures and so on), Apple Events or
  scripting targets, or Mach lookup exceptions;
- the camera (`com.apple.security.device.camera`), nor camera code in any of its bundles: App Review asked 2.2 to
  justify it, and Bradley chose to remove camera support from the Mac (decision 10). `make validate` and the release
  lane fail for any Mac bundle whose code uses `AVCapture`, now that none has the entitlement;
- the hardened runtime's exceptions: no JIT, unsigned memory, DYLD environment variables, or disabled library
  validation;
- `com.apple.security.get-task-allow` in release builds, so no other process can attach to Vault.

The hardened runtime is on, so other code can't be injected into Vault's process, and so is Enhanced Security (see
the table). Its pointer authentication builds Vault for `arm64e`, so every target in the project, and every Swift
package (through `macOSPackagesShouldBuildARM64e` and `iOSPackagesShouldBuildARM64e` in
`Vault.xcworkspace/xcshareddata/WorkspaceSettings.xcsettings`), is built with pointer authentication too: a
Debug build has only the `arm64e` slice, which the extensions couldn't link against otherwise. Both extensions have
the rest of Enhanced Security too, with the app's entitlements and values (VAULT-152): the AutoFill extension opens
the vault with the App Lock Password, so it handles the same keys as the app.

The Mac release lane sets `ARCHS` on the command line for the app, extensions and packages so they all build for
`arm64`, `arm64e`, `arm64e.x1` and `x86_64`. The lane checks all four slices in every exported bundle, including
their signed Enhanced Security entitlements. The Intel slice keeps support for older Macs. A Debug build for the
current Mac can't check the other architectures.

Both release lanes and local validation pass `VaultApp/Hardening.xcconfig` to Xcode. This applies the apps'
deployment targets to package dependencies too, keeping Objective-C class pointer signing consistent, and enables
stack zero initialization, typed allocation and security warnings for C code in packages.

The AutoFill extension gets the sandbox, the hardened runtime, Enhanced Security, the App Group, the App Group's and
the shared group (`…vault.shared`) as its only keychain access groups, and the AutoFill entitlement
(`com.apple.developer.authentication-services.autofill-credential-provider`), and nothing else. The app has the AutoFill
entitlement too, only because the App Store requires it of the app that contains the extension (see the table).

The widget extension gets the sandbox, the hardened runtime, Enhanced Security, and the widgets' keychain access group
as its only one, and nothing else. It has no App Group, which would also be a keychain access group (see [Keychain](#keychain)), nor
the shared group: it can't read the attempt counter or the device key, nor the App Group's container or defaults,
and the AutoFill extension can't read the widgets' items.

`make validate`'s "Mac app entitlements" check builds the app as it runs (a build for testing has entitlements of
Xcode's own), and fails unless the app and its two extensions are each signed with the hardened runtime and
sandboxed, the app and the AutoFill extension in the App Group and the widget extension in none, with only their own
keychain access groups, the shared group only the app's and the AutoFill extension's, and with no entitlement outside
their lists and the profile's two, apart from a development build's `get-task-allow`. Its "iOS app entitlements"
check builds the iOS app for the simulator, reads each target's entitlements from its executable, and fails unless
each has only the iOS App Group, only its own keychain access groups, and nothing outside its list: the shared group
is only the app's and the AutoFill extension's, and the widget extension has no keychain access group of its own.

### Info.plist

No `NSServices`, `NSAppleScriptEnabled` or document types. `CFBundleURLTypes` has only `otpauth`, for a site's setup
links (G119). `NSUserActivityTypes` has only the type the system opens Vault with when another app sends it codes
(G120): `ASCredentialExchangeActivity`, which is the type's value in the SDK, and `ASCredentialExchangeActivityType`, the
name Apple's documentation gives. The AutoFill extension's `SupportsCredentialExchange` makes the system list Vault
there. Vault makes no activities of its own, so nothing is offered to Handoff.
`ITSAppUsesNonExemptEncryption` is `NO`, as on iOS: all encryption is CryptoKit, on the Mac too
([`docs/export-compliance.md`](./export-compliance.md)). `LSApplicationCategoryType` is Utilities.

### Where the vault lives

In the App Group's container, `~/Library/Group Containers/442P244AFS.com.badbundle.vault/`, through
`VaultSharedStorage`, as on iOS. That holds the vault file, its storage state and the defaults the AutoFill extension
shares. Settings only the app reads stay in its own container, under `~/Library/Containers/com.badbundle.vault/`.

On a Mac with Apple silicon, file protection works as it does on iOS (found in VAULT-103): the vault file is written
with complete protection, as on iOS, so it can't be read or written while the screen is locked. The Mac app locks at
once when the screen locks anyway (see [Locking](#locking)). It also means the Mac's tests can't write such files while
`make validate` runs with the screen locked, so the macOS test plan has debug builds write their files with
`completeUntilFirstUserAuthentication` instead (`VAULT_TEST_FILE_PROTECTION`).

The sandbox keeps other sandboxed apps out of both. Since macOS 14, other apps reading another app's container ask the
user first, and since macOS 15 that covers Group Containers too. A process running as the user with Full Disk Access
can still copy the vault file. It's encrypted, so, as with a copy of an iPhone's files, they can only guess at the
password offline (G33, G64).

### Time Machine

Time Machine backs up the App Group's container as it does other apps' data, so its backups, and the local snapshots
it keeps on the Mac's own disk, would hold the vault file as it was then: an item a killphrase deleted, or a vault an
erase removed, could come back from one with the App Lock Password it had then (C6). So Vault keeps the container out
of Time Machine's backups: Keep Out of Time Machine, in Settings, is on by default (C7), for vaults made before it as
well. Every launch sets `isExcludedFromBackup` on the container itself (`VaultStorageBackupExclusion.apply()`, G97),
unless the user has turned it off, so every file in it, the vault file included however often a save replaces it, is
left out. Turning it off is kept with erasing and the delay, in the keychain item only Vault can change (see
[Keychain](#keychain)), and if that can't be read, the vault is kept out.

A lost Mac's vault comes back from a backup made in Vault, which the FAQ's About Backups page says. Local snapshots are
of the whole disk, so the vault can't be kept out of them, nor out of Time Machine backups made before, or while the
setting was off: an accepted limit.

### Signing

- **Development and `make validate`:** manual style, with the Apple Development certificate of team `442P244AFS` and
  the "Vault Mac Development" profile, made in the developer account for `com.badbundle.vault` on 5 October 2026, with
  the Mac Studio that validates registered on it. It lasts a year (until 5 October 2027). Another Mac that builds Vault
  has to be added to it, and the profile downloaded again. The tests that run inside the app and the UI test runner
  are signed with the certificate alone.
- **The AutoFill extension:** the same, with the "Vault Mac AutoFill Development" profile, made for
  `com.badbundle.vault.VaultAutofill` on 5 October 2026 (until 5 October 2027), with the same Mac registered.
- **The widget extension:** signed automatically, with the "Mac Team Provisioning Profile:
  com.badbundle.vault.Widgets" Xcode made on 11 October 2026 (until 11 October 2027), for the App ID the iOS widgets
  already have. Another Mac that builds Vault gets one by building once with `-allowProvisioningUpdates`.
- **The App Store:** the release lanes sign the app and both extensions with the team's Apple Distribution certificate,
  as on iOS, and the `.pkg` with its Mac Installer Distribution certificate, made on 12 October 2026. Each target has
  a Mac App Store profile, made for that Apple Distribution certificate the same day: "Vault Mac App Store", "Vault Mac
  AutoFill App Store" and "Vault Mac Widgets App Store". Like the development profiles, each grants the team's App
  Groups and keychain access groups (`442P244AFS.*`), which cover the App Group, the app's private group, the shared
  group (VAULT-129) and the widgets' group, and the widget extension, `com.badbundle.vault.Widgets`, uses the App ID
  the iOS widgets have. Before uploading, the release lane checks each exported bundle's signature and entitlements:
  no `get-task-allow`, no temporary exceptions, the sandbox and the hardened runtime, and exactly its App Groups and
  keychain access groups. See Signing in [`RELEASE.md`](../RELEASE.md#signing).

## Modules

| Module | iOS | macOS | Notes |
| --- | --- | --- | --- |
| CryptoEngine, CArgon2, FoundationExtensions, VaultCore, VaultKeygen, VaultSettings | yes | yes | Already build for macOS. |
| ImageTools, VaultExport | yes | yes | Their rendering moves off UIKit (VAULT-104). |
| VaultBackup, VaultFeed | yes | yes | Build for macOS once ImageTools and VaultExport do (VAULT-103). |
| VaultRatings | yes | yes | When iOS asks for a rating. Builds for macOS, where nothing uses it (G107). |
| VaultAppIcon | yes | yes | SwiftUI only. The Mac's app icon is rendered from it, like iOS's, as an Icon Composer document. |
| VaultiOS, VaultiOSAutofill | yes | no | Unchanged. |
| VaultiOSShared, VaultiOSWidgets | yes | yes | The widgets, shared with the Mac's (VAULT-115): only where their codes come from differs (`OTPWidgetSource`). They keep their names, which the widgets' App Intents carry. |
| `VaultMac` | no | yes | The Mac app's views, its composition root and the AppKit pieces, and handing the widgets their codes (in `Widgets/`). |
| `VaultMacShared` | no | yes | What the app and its AutoFill extension share: the lock screen, a code's digits, the search field and the field editor it edits with, an item's live code, and what means the Mac is locking. |
| `VaultMacAutofill` | no | yes | The AutoFill extension's, with a root of its own, which its target subclasses, as the iOS extension's does. It never links `VaultMac`, so the extension has only what it needs. Its target's own module is `VaultMacAutofillExtension`, as the target has the same name. |

`VaultMac` doesn't reuse VaultiOS's views: they're iOS views, full of UIKit and iOS-only modifiers, and making them
build for both would change the iOS app. It reuses everything beneath them. The shared view models, the App Lock, the
stores, backups and import, the OTP timers and copy actions are all in VaultFeed already.

What changes in the shared modules:

- **`VaultSharedStorage.appGroupID`** is the Mac's App Group on macOS (decision 7), which the device key names as its
  keychain access group. The attempt counter, the device wrap stamp and the device settings name
  `VaultSharedStorage.keychainGroupID`, the same on both platforms (VAULT-129).
- **`VaultStorageRecovery`** knows the Mac's plain store is only in memory: a first launch stopped mid-conversion
  leaves only the encrypted files it began, which the journal shows can go.
- **`VaultEraser`** leaves the Mac a fresh store in memory, and `AppLockService.lockNow()` locks at once, for Lock
  Vault and the end of the Require Unlock delay.
- **`VaultBackgroundTime`** has a Mac version: Mac apps aren't suspended, so it only stops macOS ending Vault abruptly
  (`ProcessInfo.disableSuddenTermination()`) until an unlock, a conversion or a rekey has finished.
- **`DeviceTransferExportViewModel`**, VaultFeed's one UIKit file, keeps its QR codes as images both platforms can
  draw.
- **`WidgetCodeHandoff`** and **`WidgetCodeHandoffStore`**, in VaultFeed, are the codes the Mac app hands its widgets
  and where they're kept (VAULT-115). The iOS app never stores any.

`VaultMac` has its own composition root, `VaultMacRoot`, which wires the shared services as `VaultRoot` does on iOS,
without what the Mac doesn't have: the plain SQLite store, QuickType and Spotlight. Its widgets never read the vault
(see [Widgets](#widgets)). Its tests are `VaultMacTests`.

### PDF backups and images

ImageTools draws QR codes with Core Image, and VaultExport lays out and draws the PDF backup. On iOS they use UIKit:
`UIImage`, `UIGraphicsPDFRenderer`, `UIFont` and `UIColor`. What VAULT-103 and VAULT-104 did:

- **The types are platform aliases**, `PlatformImage`, `PlatformFont`, `PlatformColor`, `PlatformEdgeInsets`,
  `PlatformPDFRenderer` and `PlatformPDFRendererContext`, which are the UIKit types on iOS. So iOS draws exactly as it
  did, and its tests pass unchanged.
- **The Mac draws with `CoreGraphicsPDFRenderer`**, which does what `UIGraphicsPDFRenderer` does with a Core Graphics
  PDF context: each page in UIKit's coordinates, origin at the top left, with AppKit's text and image drawing going
  into it. The same layout code draws both platforms' pages.
- **QR codes are the same images on both:** Core Image draws them, and the Mac resizes them with Core Graphics at three
  times their size in points, as the iPhone does, with no smoothing. In a backup, each is a 214-pixel square image on
  either platform.
- **The PDF is the same format:** the same QR payloads, page layout, plain-text header and hint (G58). The Mac's text
  has slightly taller lines, so its QR codes start a few points lower down the page, and nothing a restore reads
  differs. The backup corpus has a Mac-made PDF that every iOS test run restores, and every PDF in it restores from
  its QR codes alone, read one by one, as scanning the paper does.

## Validation

`make validate` keeps every iOS check, and adds, in order:

1. **Build (macOS):** `CI_macOS` with its `macOS_SupportedTests` plan, for `platform=macOS`. The plan grows from
   today's five test targets to every shared module's tests, and then `VaultMacTests`.
2. **Tests (macOS).**
3. **Build Mac app tests**, **Mac app tests** and **Mac app entitlements**: the app, launched with `VaultMacAppTests`
   inside it, then the entitlements check above.
4. **Build Mac UI tests**, then **Mac UI tests**: `VaultMacAppUITests`. From VAULT-106 they launch the app on a test
   vault, as the iOS UI tests do (`UITestVault`), so they never touch the Mac's own vault. They run unattended, and
   with the screen locked: `xcodebuild` sets up their automation session itself.

Tests that can only run on iOS, such as those of iOS's own APIs, are marked as such with a trait, not deleted. Tests
that need the data protection keychain only run where the test process has a keychain access group.

**Mac snapshot tests** are pinned to a configuration, as iOS's are to the iPhone 18 Pro Max: a fixed window size, an
explicit light or dark appearance, en_US in UTC, and macOS 27, which `assertSnapshot` checks before it compares
anything. `.macWindow(width:height:appearance:)` draws a SwiftUI view in a window whose backing scale is always 2:
with the screen locked, as it often is while `make validate` runs, a window would otherwise draw text at 1x. The
Mac's text antialiasing still varies a little from run to run, so views are compared perceptually (98%), not pixel for
pixel. The Mac's images are kept in a `macOS` folder beside each test file's iOS ones.

They draw the same whether the screen is locked or not, as validation often runs on a locked Mac: a locked screen
leaves the screen's scale at 1 and changes its colours. So a window is drawn in a window of its own whose scale is
always 2, a PDF at a scale of 3 into sRGB and written out as exactly those pixels, and the coloured test images in a
PDF are sRGB bitmaps rather than drawn as the screen draws them. Each pixel's colours only have to be close, so the
small shifts in colour that are left don't fail them, but every pixel of a PDF has to match, and all but 1% of a
window's. (SnapshotTesting's perceptual precision would do the same, but it throws inside Core Image on macOS 27 as
soon as two images differ.)

A run takes several minutes longer. As now, never run two vault-app validations at once.

## App Store screenshots

The Mac App Store screenshots are made as the iOS ones are (VAULT-135): `make screenshots` in `Vault/` captures the
app in a fixed demo state, then frames each capture with a title. [`Vault/Screenshots/README.md`](../Vault/Screenshots/README.md)
has the details.

- **Screenshot mode.** A debug build launched with `-screenshot-scene <scene>` (`VaultMacScreenshotMode`) runs on the
  demo vault the iOS screenshots show (`DemoVault`), in memory, with defaults, keychain items, widget codes and a
  storage directory of its own, so the Mac's own vault, keychain and widgets are never read or written. Touch ID
  passes, the App Lock Password is a stand-in that's set, and the lock triggers are off. A scene that shows an
  encrypted demo item enters its password, and a page that locks while Vault isn't the active app, as a recovery
  phrase's does (G88), unlocks itself again once Vault is in front for the capture.
- **Capture.** Every window is kept out of screen captures, and capturing the screen would need the screen recording
  permission. So the app captures its own window, through ScreenCaptureKit's content for the current process, which
  needs no permission, and writes it to a file descriptor `capture.sh` opens for it. To be offered, the window's
  `sharingType` is `.readOnly` in screenshot mode only. Drawing the window in the app instead leaves out everything on
  Liquid Glass or drawn with vibrancy, such as the sidebar. macOS draws a window at its display's scale, so it needs
  a Retina display, and the Mac unlocked, and it takes the front from whatever app is in use while it captures.
- **Upload.** deliver sends every screenshot in a folder to one platform's version, telling devices apart by size,
  so the Mac's go in `fastlane/screenshots-mac/en-US/` and `fastlane mac upload_screenshots` uploads them to the Mac
  app's version.

## The security model

Each sub-issue adds the rows for what it builds to [`docs/security-model.md`](./security-model.md), taking the next
free G numbers, so that the file always matches what's built. It gains:

- **"Who it protects against"** covers the Mac: someone who picks up your unlocked Mac, and someone with a copy of
  Vault's files from a Mac.
- **A new "The Mac app" section**, with the Mac's own promises:
  - the password is always on: set at first launch, can't be skipped or turned off, and the vault is only ever the
    encrypted file (VAULT-106);
  - the lock triggers in [Locking](#locking) (VAULT-106);
  - `sharingType` on every window, titles that are only "Vault", no state restoration, and nothing shown while locked
    (VAULT-109);
  - the Mac's clipboard (VAULT-107);
  - the Mac's text fields, and Secure Keyboard Entry (VAULT-108);
  - the sandbox and the entitlements, and no way in from outside the app (VAULT-105, VAULT-113);
  - Spotlight and the identity store always empty (VAULT-106, VAULT-112);
  - AutoFill (VAULT-112);
  - the widgets, and the codes the app hands them (VAULT-115).
- **Rows that hold unchanged on the Mac** because they're kept by shared code (duress, the vault file, cryptography,
  backups) say nothing new, and the section says so.
- **Rows that don't apply on the Mac**, listed in the section with the reason:
  - G23: there's no app switcher cover (see [Locking](#locking)).
  - G28 and G16: turning the password off, which the Mac doesn't offer.
  - G38 and G39: the plain SQLite store.
  - G43 and G53: the PDF's temporary file and share sheet.
  - G44 and G45 as iOS has them: the Mac's widgets have their own rule, G98 (VAULT-115).
  - G49: Spotlight, which is always off.
- **Rows with a Mac version:** G22 (leaving the app, rather than the background), G24 (`sharingType`, rather than a
  cover), G25 and G31 (Touch ID, an Apple Watch or the Mac's password; a Mac with no login password), G29 (the
  Mac's lock triggers), G41 (masking while Vault isn't active), G50 (the Mac's clipboard), G51 and G52 (the Mac's
  text fields).
- **New accepted limits:**
  - Something running as you with Full Disk Access can copy the vault file, and guess at the password offline.
  - Apps you've allowed to control the Mac (Accessibility) can read what Vault's windows show, and what's typed into
    its fields, while they show it. Secure Keyboard Entry only keeps keystrokes from apps watching the keyboard.
  - Hiding windows from capture depends on macOS honouring `sharingType`.
  - A Mac that's compromised, or someone with an administrator's access to it, is out of scope, as a jailbroken iPhone
    is.

## Sub-issues

The sub-issues on VAULT-101 stand, in the same order, with these changes:

- **VAULT-103** also makes ImageTools and VaultExport build for macOS, since VaultBackup and VaultFeed depend on them.
  Until VAULT-104, their UIKit drawing stays iOS-only, behind `canImport(UIKit)`, and so do the tests that draw.
- **VAULT-105:** the sidebar is Items, tags and Backups, with Settings and About as windows (decision 6). The App
  Group is team-prefixed (decision 7). The hardened runtime is on, and a test checks the entitlements.
- **VAULT-106:** the first launch converts an in-memory store (see
  [App Lock and the App Lock Password](#app-lock-and-the-app-lock-password)). Lock Vault is in the Vault menu.
- **VAULT-107:** the three-column window (decision 6).
- **VAULT-108:** Secure Keyboard Entry (decision 8), the Mac's field editor and `secretTextInput()`, and an Item menu
  for Edit Item and Delete Item.
- **VAULT-109:** minimising a window locks Vault, and no window can be a tab.
- **VAULT-110:** the Backups pages are in the middle and detail columns, and transfers can be stopped.
- **VAULT-111:** Settings has General and Security tabs, and Help is a window of its own.
- **VAULT-112:** the AutoFill extension, and the app's own keychain group renamed so the extension can't read it.
- **VAULT-113:** the review's fixes are recorded in each section, and its findings in its PR and ticket.

### The review (VAULT-113)

Seven read-only reviews checked the Mac app against the manifesto, the security model and this document: locking and
the password, the vault file and keychain, the clipboard and text, windows and capture, backups and transfer, AutoFill,
and the sandbox. What they found was fixed, or is under Accepted limits in `docs/security-model.md` with its reason.
They found no way in from outside the app and its extension: no XPC services, URL schemes, App Intents, AppleScript,
Services, Handoff, Spotlight, network or files outside the App Group. VAULT-179 has since added the `otpauth` scheme,
which only fills in a new code (G119), and VAULT-178 codes sent from another app through the system (G120).

Hands on, on the Mac Studio: Terminal can't list Vault's App Group container ("Operation not permitted"), as macOS
keeps other apps out of a group container unless the user allows them, and the data protection keychain's items
aren't listed by the `security` tool or Keychain Access.
- **VAULT-114** (Bradley's) runs `RELEASE.md`'s Mac checks, which VAULT-113 wrote: capture, locking, the clipboard
  history and AutoFill. Its release lane also checks a Release build's entitlements, which `make validate` can't.
- **VAULT-115** (Bradley's) decided the Mac has widgets (decision 9), and built them.
