# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The app binary version was set to 1.0 throughout initial development and is considered unstable and not resilient.
Only app binary versions >2.0 should be used in production for this reason.

## [Unreleased]

### Added

- Import from Google Authenticator, on iOS and the Mac. In Google Authenticator, choose Transfer accounts and then Export accounts. In Vault, add a code and choose Import from Google Authenticator, then scan the QR codes in any order, or choose images of them. Vault lists the accounts, without their keys, and you choose which to add. A code your feed already shows is pointed out and left out unless you add it, and any account Vault can't make codes for is listed with the reason. They're all added in one go, or none are. Scanning one of these QR codes where you'd scan a single code opens the import too
- Import codes from other apps, on iOS and the Mac. Apple's Passwords app, and other apps that support Apple's Credential Exchange, can send what they hold straight to another app, with no file in between. Vault now shows up there. It lists the codes that were sent, without their keys, and you choose which to add, as when importing from Google Authenticator. Vault only takes in codes: passwords, passkeys and anything else are left out, and Vault says how many there were. Vault never sends your items to another app
- On the iPhone and iPad, Vault may also ask for a rating with Apple's own prompt a moment after you close an item. As with the prompt after a backup, that's at most once each time the app is opened, and Apple decides whether it shows
- Vault recommends an optional App Lock Password when you create a vault on iPhone or iPad. You can skip it and set one later in Settings
- Every QR code on a PDF backup now has its number printed around it, such as #3, and a thin outline that sets it apart from the others. When you scan a backup, Vault shows the numbers still to scan, so a code you missed is easy to find. The numbers are outside the codes, which are no smaller and no harder to scan
- Backup Seal, on iOS and the Mac. Every backup now has a seal: a badge in one of eleven colors with a dial on it, and a code such as SMHX-9FFR, both worked out from the backup's encrypted bytes, so every copy of a backup has the same seal and two backups almost never do. It's printed on the PDF beside its title, now Sealed Vault Export, with its code under the title and at the top of every page, shown once a PDF backup is saved, and shown on the password screen when restoring or checking a backup, so you can see it's the one you meant. Check a Backup stamps the seal in once the backup opens, then says how Vault checked it: the password-derived key and its settings (such as Argon2id, 512 MiB, 32 passes, 4 lanes), that the backup is unmodified, that it's fully readable, and whether it uses Vault's latest encryption for backups. A backup made with an older version still restores, and is marked with a warning that a new backup is better protected. The seal says nothing about what's in the backup, and Vault keeps no record of it
- A way back from a damaged vault, on iOS and the Mac. If some items or tags in a vault can't be read, Vault now opens the rest and says how many it couldn't read. It first keeps a copy of the vault's file as it was, still encrypted, and changes or deletes nothing in the vault until you allow it. If the vault can't be read at all, the lock screen says that it's damaged and that nothing was deleted, and offers to start again with the damaged vault kept aside. A vault saved by a newer version of Vault says to update. Damage to the parts of the file's header that can only have one right value is put right as the vault opens
- Check a Written Copy, on iOS and the Mac. A recovery phrase or a private key you wrote down is only any good if it's right, and a mistake usually shows on the day you need it. Open the item, choose Check a Written Copy and type what your paper or metal copy says: Vault says whether it matches, or which words are different, by number, without showing what they should be. A copy with only the first four letters of each word matches too, and a passphrase can be checked as well. Vault doesn't keep what you type, or any record that you checked
- Setup links, on iOS and the Mac. Many sites show a link beside the QR code for two-factor codes, for people setting it up on the device they're holding. Opening one in Vault now fills in a new code for you to check and save, once Vault is unlocked. Nothing is saved until you do, and a link never takes the place of an item you're editing. If you leave Vault without unlocking it, the link is forgotten. To have these links open in Vault rather than Apple's Passwords app, choose Vault under Set Up Codes In, in Settings, General, AutoFill & Passwords
- Split Backup, on iOS and the Mac: three printed sheets, any two of which open your backups in place of typing the backup password, for if you forget it, or for someone you trust. One sheet on its own says nothing about the password: working it out from one would mean breaking AES-256, the encryption that protects the backup itself. You can add a private note, such as where to find the passwords of items that have their own, as those stay locked. Making the sheets needs your backup password typed, so an unlocked iPhone isn't enough. Each sheet is printed or saved on its own, and Vault keeps none of them. To use them, choose Use Split Backup when Vault asks for a backup's password, in Restore or Check a Backup. How the sheets work is published in full, so the password can be read from two of them without Vault
- About lists the memory protections Vault is running with, on iOS and the Mac. Open Memory Protections, at the bottom, to see them: Memory Integrity Enforcement on an A19 or M5 chip or later, pointer authentication, checked pointer arithmetic, the hardened heap, guard objects, read-only platform memory, typed allocation and stack zero initialization. Vault asks the system or tests for each one as it runs, so the list has only what's really on in this build, on this device
- Suggest a Password, on iOS and the Mac, wherever you set a password: the App Lock Password, a duress password, a backup password and an item's own. Vault picks six words at random from the Electronic Frontier Foundation's list of 7,776, about 77 bits, which is far more than anyone could guess, and shows them for you to write down. You type them in again to confirm. They're shown once, can't be copied, and Vault keeps no record that it suggested a password

### Changed

- On the iPhone and iPad, About opens with Vault's icon and name, as the About page of every Bad Bundle app now does, in place of the description of Vault
- Vault never asks for a rating until it has been installed for two weeks, including after a backup. It doesn't count or record your use of it: it goes by the date iOS made its folder
- On iPhone and iPad, Vault uses the system keyboard throughout the app and covers the app switcher preview even with App Lock off
- Stronger memory protections in Vault, AutoFill and widgets on supported iPhones, iPads and Macs
- On the iPhone and iPad, editing an item now opens in a sheet over its page, and each part of it, such as Appearance or Privacy & Security, is a screen of its own that slides in and has the usual back button and swipe back. Before, the page changed into the editor without an animation, and its parts could be laid out oddly as they swapped. Cancel and Save are always there, and close the sheet. An item opened from the feed while it's being edited goes straight to its editor, and back to the feed once it's saved or cancelled. A locked item, a recovery phrase or a private key is covered on every one of these screens, as before
- When an older auto-backup setup is updated, Vault no longer adopts the backups already in its folder to clean up later. Two devices can back up to one iCloud Drive folder, so a file there that this device didn't write could be the other device's, and cleaning up only deletes files it wrote itself. Backups made before the update are never cleaned up automatically, so only you can remove them. Backups made after it are cleaned up as before
- About the Duress Password in Help says that a widget's settings keep the site and account of the code it was set up with, which Vault can't clear: after a killphrase deletes the code, and while a duress vault is open. Don't put a code with a killphrase on a widget, and remove any widget set up with a code from your real vault. The widget's edit sheet now says its settings keep the code's site and account
- On the iPhone and iPad, every action in a form is now a row with an icon, like the rows around it, in place of the filled capsule buttons and the plain text buttons: Authenticate, Back Up Now, Choose Folder, Create PDF, Save or Print Backup, the Import rows, Decrypt, Unlock, Delete, Set Backup Password and the rest. A row that opens another screen has a chevron. A row that acts where it is has a tinted title, and a spinner while it works. A row that deletes or replaces is red. Backups is where it shows most: its pages had four kinds of button between them. The lock screen's Unlock button, and the bars along the bottom of the item editor and the Danger Zone, are as they were
- About lists Nearly with the other Bad Bundle apps, on iOS and the Mac

### Fixed

- If Vault was stopped while the App Lock Password was being turned off or on, and the vault's file was then damaged in one part of its header, the next launch deleted the key that opens the vault, so even putting the file right couldn't bring it back. Vault now sees that the file is damaged, keeps the key, and finishes the change once the file is good again
- On the Mac, copying a locked code could still put it on the clipboard after Vault had locked. Vault locks when another app comes to the front, even while its Touch ID or password prompt is up, and the prompt stayed up, so passing it then copied the code once the lock had cleared the clipboard. The code is now copied only if Vault hasn't locked since the prompt came up. Any code clicked just before Vault locked could also be copied once it had locked, as the copy runs a moment after the click; nothing is now copied while Vault is locked
- An auto-backup that finished writing its file, or was recording it, just as another vault opened, Vault locked or the vault was erased, left the file in the folder for good. Neither vault recorded it, so cleaning up never deleted it, and it kept the items as they were, even ones a killphrase deleted later. Auto-backup now deletes such a file straight away, and backs up again with the next change
- When a damaged vault opened without some of its items or tags, auto-backup went on deleting older backups after the time you keep them for. The new ones don't have what couldn't be read, so the last backup that did could go. Vault now deletes no auto-backup of that vault until you've allowed changes to it and made one
- On the iPhone and iPad, with Require Unlock set to a delay, or App Lock off, locking the iPhone or leaving Vault while an App Lock Password was being set could leave Vault unlocked. Nothing locked the vault, as it wasn't encrypted yet, so coming back within the delay showed the newly encrypted vault without asking for Face ID or the password. Vault now locks as soon as the password is set if the iPhone locked or Vault went to the background meanwhile, from the password's Face ID prompt on. On the Mac, switching to another app while the first launch sets the password now locks Vault once it's set too, so coming back asks for the password
- In a vault without an App Lock Password, merging a backup left what it replaced in the store's files until Vault next opened: an item's old killphrase or search passphrase, or the text of a note the backup has encrypted. Merging now cleans the files straight away, as deleting an item, changing a killphrase and Import & Override already did
- After a widget had used a counter-based code, the next tap on it in the app could show a code already used, as the app counted on from the counter it last saw rather than the one the vault holds. Each tap now shows the code for the counter the vault holds once it's moved on. If moving the counter on failed, the code's button also stayed off until the app was opened again; it can now be tapped again at once
- Merging a backup from another device could take a counter-based code's counter back, as using a code doesn't change when the item was last edited, so the next code would be one already used. A merge now keeps the higher counter of the same code, whichever copy it keeps
- Auto-backup missed some changes, so the newest backup could be older than the vault. Using a counter-based code, moving an item, changing an item's or a tag's colour, an item moving to the stronger key derivation, and the keys a restore adds never started one, and an edit made while a backup was being made counted as backed up when it wasn't in it. Auto-backup now compares everything a backup holds, and what the backup it made holds, so each of these makes a new backup
- Cancelling a backup's password while it was checked, or going back on the Mac, and then trying again could leave several of its slow key derivations running at once, each needing 512 MiB, which could make iOS close the app. A derivation can't stop once it's started, so the next try now waits for the one before it to end
- On the iPhone and iPad, the prompt to rate Vault could come back after every unlock, rather than at most once each time the app is opened, as unlocking made the vault's screens again and with them a fresh record of not having asked. The record is now kept for the whole time the app is open

## [2.3] - 2026-11-21

Released on iOS and the Mac on 21 November 2026.

### Added

- Rate Vault, in About on iOS and in the Mac's About window and Help menu, opens Vault's App Store page to write a review. On the iPhone and iPad, Vault may also ask for a rating with Apple's own prompt, a moment after a backup is saved or Check a Backup opens one, at most once each time the app is opened, and Apple decides whether the prompt shows. Vault keeps no record of asking, so a copy of its files says nothing of it and it's the same in every vault, and the AutoFill extension and the widgets never ask
- Check a Backup, on iOS and the Mac, in Backups: choose a PDF backup or an auto-backup, or on iOS scan a printed backup's QR codes, and type its password. Vault opens the backup and reads all of it, as a restore would, then says it opens and forgets it. Nothing on the device changes, and it says nothing about what the backup holds. Vault keeps the backup password so it can make backups without asking, so this is how to find out that a backup's password is still remembered, before it's needed. About Backups in Help says how

### Fixed

- The Mac app could crash the first time a counter-based code's row was drawn while the window was being laid out, such as during a resize. Registering the codes' previews to be cleared when Vault locks could make the list draw itself again before the previews were ready. The previews are now made at launch, and registering them redraws nothing, on iOS too
- On iOS 27.2, in a vault without an App Lock Password, merging a backup could take a tag off an item the backup didn't have. It took the item editing, Import & Override giving it the tag, then a merge giving another item the same tag. A merge now starts from what's saved, staged on its own as Import & Override already was, so a failed merge also leaves nothing to undo

## [2.2] - 2026-10-21

Released on iOS on 21 October 2026. The Mac app, with the camera removed, followed on 3 November 2026, as its first release.

### Added

- On the iPhone Duo's inner screen, partly folded, nothing sits across the crease. Held open like a book, the lock screen has the vault door and its words on one page and the Unlock button on the other, the sidebar meets the items at the crease, the items fill both pages either side of it when they fill the screen, and an item's page keeps to one page. Stood on a table, the lock screen has the door in the top half and the Unlock button in the bottom half. iOS says when the screen is partly folded but not where the crease is, so Vault takes it to run through the middle of the screen. Open flat, the screen keeps its usual layout
- Private keys as a new item type, on iOS and the Mac: WIF keys, extended private keys (xprv, yprv, zprv, tprv and the other SLIP-132 versions), raw hex secp256k1 keys, Nostr nsec keys, and OpenPGP, OpenSSH and PEM private keys, or any other text. Vault says what it recognises a key as, such as "WIF · mainnet · compressed" or "OpenSSH · Ed25519", checks its checksum where it has one, and warns about a public key entered by mistake, but derives nothing from it: no public key or address. Like a recovery phrase, a private key is always encrypted with a password and locked, masked until tapped, hidden while Vault is in the background or the screen is captured, and never copied or shown as a QR code. Help has a new page, "About Private Keys"

### Changed

- Vault for iPhone and iPad now needs iOS 27 or iPadOS 27. With pointer authentication, the iPad app can't run on a Mac before macOS 26.5 (App Store Connect warning ITMS-91305), and moving to 27 takes care of that. The Mac app still runs on macOS 26
- Recovery phrases and private keys now come first when adding an item, and in Help. The new-item sheet on iOS and the Mac's New Item and File menus offer Recovery Phrase, Private Key, Note, then Code, with new descriptions, and on the Mac ⌘N makes a recovery phrase (a note stays on ⇧⌘N). A vault with no items offers the same four to add, in the same order, so a new person's first view points at phrases and keys. Help has a new page, "About Recovery Phrases", which opens the list with "About Private Keys", above the page about codes. The error for items that can't be loaded says items rather than codes, and the Mac's About lists recovery phrases, private keys, notes and codes in that order
- The iPhone, iPad and Mac apps run with Apple's Enhanced Security: pointer authentication, a hardened heap, checked allocations, and read-only dyld state, so a memory-safety bug in Vault or a library it uses is much harder to exploit. The AutoFill and widget extensions run with it too, as the AutoFill extension opens the vault with the App Lock Password. On iPhones with an A20 Pro chip or later, pointer arithmetic is checked for overflow too, in an `arm64e.x1` slice of its own

### Fixed

- On the iPhone Duo's outer screen, the lock screen's words and Unlock button sat to one side of the vault door, as its safe area is narrower on the camera's side. Everything beneath the door is now laid out across the middle of the screen, inside the safe area, so it's always lined up under the door
- App Review rejected the Mac app (guideline 2.4.5) as its AutoFill extension had the app's QR code scanner in it, which uses the camera, without the camera entitlement, which only the app has. The extension is now built from only what it needs, the lock screen, the codes and their search, so it has no camera code at all, and `make validate` and the release lane fail for any Mac bundle whose code uses the camera without the entitlement

### Removed

- The Mac app no longer uses the camera. App Review asked the Mac's 2.2 to say how it used the camera entitlement (guideline 2.4.5), and scanning with a Mac's camera is much less useful than with an iPhone's, so the scanner and the entitlement are gone. A code's QR code is read from an image of it instead, or its secret typed in. A vault comes to the Mac as a PDF backup, and the Mac still shows the QR transfer for an iPhone or iPad to scan

## [2.1] - 2026-10-13

Released on iOS. App Review rejected the Mac app's 2.1, so the Mac app is first released with 2.2.

### Added

- A native Mac app, on the same App Store record as the iPhone and iPad app, free and with no in-app purchases. It keeps a vault of its own, with no sync: items move between devices with a backup or the QR transfer, as between iPhones. Its App Lock Password is always on, set at the first launch, and asked for after Touch ID or the Mac's password. It has the iPhone app's codes, notes and recovery phrases, search, duress passwords, hidden items, killphrases, backups and auto-backups, AutoFill of time-based codes in Safari, and a desktop widget that shows codes only while Vault is unlocked. Hide While Recording keeps its windows out of screenshots, recordings and screen sharing, and it locks when another app comes to the front (or once the Require Unlock delay has passed), when the Mac locks or sleeps, and when its window closes. See `docs/mac-app.md`

### Changed

- Backup passwords and encrypted items' passwords are turned into keys with Argon2id, using 512 MB and 256 MB of memory, so each guess at a leaked backup or a copied item costs far more. Setting a backup password, or restoring a backup, takes seconds rather than minutes, and says it can take up to a minute. A backup password set before is strengthened in the background the first time Backups opens, without asking for it again, and backups made with it before still restore with it. An encrypted item is strengthened the first time its password opens it, with nothing else about it changed. A backup or item made by a newer version of Vault says to update Vault
- The count of wrong App Lock Passwords is kept in the keychain where only Vault and its AutoFill extension can read it, and Vault's widgets can't. It moves there the first time Vault or AutoFill opens after updating, as it was
- iOS and the Mac are released together, always with the same version and build number. Every target's version comes from `VaultApp/Version.xcconfig`, and `make validate` checks they all match

### Fixed

- With an App Lock Password, killphrases and search passphrases stopped working in a vault moved to another Mac with Migration Assistant or a Time Machine restore: the keys that check them were kept in the keychain, beside the vault rather than in it. Each vault now keeps its own inside its encryption, so they go wherever it goes, and a duress vault has keys of its own. A vault made before this takes its keys in the first time it's opened, so open each vault once before moving it. Without the password, the keys stay in the keychain, as the vault isn't encrypted
- On a screen whose safe area is wider on one side than the other, such as the iPhone Duo's unfolded, the lock screen's vault door sat off-centre, as did the privacy and screen-capture covers'. The door is now in the middle of the screen, and the words and buttons beneath it move across to be under it as far as they can while staying clear of the screen's edges

## [2.0] - 2026-10-07

### Added

- Initial release
- Minimum deployment target is iOS 26 (iOS 26.5 for the widgets)
- Storage for secure notes
- Storage for 2FA codes (TOTP, HOTP)
- Backup export
- Backup encryption
- App icon generated from a SwiftUI view (`VaultAppIcon`) with light, dark and tinted variants, via `make app-icon`
- Locked items show the vault door from the app icon, which spins open when the item is unlocked. Turning the lock on and saving locks the item on the spot, door shutting and wheel spinning, so the lock is seen to work
- Recovery phrases (crypto wallet seed words) as a new item type. They're always encrypted with a password and locked with the device passcode, shown as a numbered list, and checked against the wordlist and checksum of BIP39 (all 10 languages), SLIP-39, Electrum and Monero phrases, with any unrecognized words highlighted, plus an optional description that's encrypted along with the words. Even once unlocked, the words stay masked until tapped. They're hidden while the app is in the background or the screen is being recorded, and there's no way to copy them
- App Lock, in a new Security section of Settings and off by default: Vault stays behind Face ID, Touch ID or the passcode, starting locked and locking again in the background, straight away or after 1, 5 or 15 minutes (Require Unlock). While it's on, the app switcher and Control Center only ever see a cover with the vault door
- An App Lock Password, set from App Lock in Settings, that encrypts the vault on this device and is asked for after Face ID or the passcode. It can't be reset, so the screen that sets it says so and shows when you last backed up. Wrong passwords wait longer each time, as iOS does, and the password can be changed or turned off. While it's on, widgets show Vault as locked, QuickType offers nothing, and AutoFill asks for the password before it shows any codes
- A duress password, set from the App Lock Password screen, that opens a separate, empty vault instead of the real one, with its own backups. Vault can also erase every vault after 10 wrong App Lock Passwords in a row, if you turn that on. Delete All Data deletes every vault, whichever one it's done from. The FAQ explains duress passwords, and how to start a duress vault again without it
- Hide While Recording, on by default: a cover hides the whole app, and the AutoFill sheet, while the screen is recorded, mirrored or shared, and it works without App Lock
- New Items settings: whether new codes and notes start locked, and whether new codes start out offered in QuickType
- Tap a Code To, in a new Codes section of Settings: tapping a code copies it (as before) or opens its details. Either way, touch and hold a code for Copy Code and Show Details
- Show Next Code, off by default: in the last seconds of its countdown, a time-based code shows the next code, smaller, above its timer bar. Copying still takes the current code
- Show in Spotlight, in the Codes section of Settings and off by default: find a code by its site's name in Spotlight and Apple Intelligence, and open it in Vault. Only while App Lock is off, and never account names, locked or hidden codes. Turning on App Lock turns it off

### Fixed

- A scanned or imported code whose period or counter Vault can't work with is refused with an error, instead of being saved
- Backups containing an encrypted item (such as an encrypted note) couldn't be restored: the encryption IV's key didn't survive the backup's key encoding. The backup format is unchanged, so backups made before the fix restore too
- Removing a tag from an item didn't stick: the tag came back once the item was saved
- Restoring a backup turned QuickType back on for every code and reset every note's preview. Backups now keep both choices, and older backups restore as before
- A restore over the vault (Import & Override) that failed part way could leave the vault empty or half replaced. Now it leaves the vault untouched
- Deleted items, killphrases and search passphrases could linger in the vault's database files. Vault now scrubs them out after deleting or changing them, and again at launch, along with the database's own history of changes
- The Backups page could stop showing that a backup password was set when you came back to it
- Copying a PDF backup from its share sheet counted as saving it, and put the backup on the clipboard. Copy and Markup are gone from that share sheet, and a backup PDF's file only lasts while its share sheet is open, or until the Backups page next opens if Vault closed with the sheet open
- The editor's Tags, Encryption and Password rows needed a second tap to open their sheets
- VoiceOver read the editor's text fields and recovery phrase words without their names
- Killphrases didn't delete anything, and items that only show for their passphrase couldn't be found, after restoring a backup on another iPhone or after an erase. Backups now carry the keys that check them, and restoring one adds them to this device. Backups made before this don't carry them, so their phrases only work on the device that made them
- Moving the vault to another device with QR codes counted as a backup, so the Backups page and the App Lock Password screen could show a recent backup when nothing had been saved. Transfers aren't counted any more, including one made before this change
- At the largest text sizes, codes in the feed ran off the edge of the screen, and the item editor wrapped its titles a word to a line with "Continue" split in two. The feed now shows a card per row at those sizes, and the editor puts each step's icon above its title
- Codes with a period other than 30 seconds, such as 60, came out wrong in AutoFill's QuickType bar and in widgets, which always worked them out as 30 second codes. They now use the code's own period, as the feed does

### Changed

- The keyboard no longer learns from anything typed into Vault: every text field, from note bodies and descriptions to passphrases, killphrases, searches and tag names, has autocorrection, predictive text and Writing Tools turned off, so none of it can turn up as a suggestion from Apple's keyboard in another app. Fields written like sentences still capitalize them. A third-party keyboard still sees what's typed outside password fields
- App icon refreshed: the same door and wheel, drawn flat in black on a white background (silver in the dark icon). A locked or encrypted item's door and the lock screen match
- The export page explains itself: a header says every export is the whole vault encrypted with your backup password, then the two options sit under "Keep a Backup" (a PDF to save or print) and "Move to Another Device" (QR codes for another device to scan, with no file saved), each saying what it makes and how to restore it
- Scanning a backup's QR codes says what to scan under the camera, then counts the codes as they come in. Each new code ticks off its tile with a light tap, and the last one plays the success haptic
- The vault inside a PDF backup or auto-backup is padded to a fixed size, at least 32 KB and then doubling, so a backup doesn't show how much its vault holds. A small vault's PDF backup has more QR codes as a result. Moving to another device isn't padded this way, so it stays quick
- A PDF backup's Password Hint starts empty, so all it shows in plain text is that it's a Vault backup, when it was made and how many pages and QR codes it has, unless you write a hint. It used to start with a sample description
- Decrypting an encrypted item plays its own take on the vault door: the wheel works a combination, turning one way, back the other and round to seat, then the door swings wide and the item opens. A wrong password floods the header red from the door, which rattles in its frame, and the error turns white as the red reaches it
- The feed's bottom bar minimizes while scrolling down, to a capsule showing the item count and active filter beside the search button (or the current search), and returns on scrolling up, at the top, or with a tap. It keeps its space while minimized, so the feed doesn't jump and still bounces at the bottom
- Search lives in the feed's bottom bar: the status bar sits bottom left and a search button bottom right, which opens the search field beneath the status bar. While searching, the status bar counts the matches alongside any tag filter
- The feed's bottom bar uses clear Liquid Glass with a scroll edge effect, and its tag filters and buttons have larger tap targets
- Everything copied from Vault follows the clipboard settings: text copied from notes and descriptions, text cut or copied while editing, a backup key's ID and codes copied from a widget are cleared after the Clear Clipboard time, and only reach other devices if Universal Clipboard allows it, which gains a Notes switch. The edit menu on notes and descriptions offers only Copy. Dragging a code out of the feed no longer drops it into another app, and still reorders the feed
- Text being edited offers only Cut, Copy, Paste, Select, Select All and Delete in its edit menu, without Share, Look Up, Translate or Search Web, and can't be dragged into another app. A recovery phrase's words can't be cut or copied while they're typed either
- Copied codes are cleared from the clipboard after 1 minute by default. Anyone who chose Never keeps it
- New codes are no longer offered in QuickType unless Show New Codes in QuickType is on
- QuickType no longer suggests locked codes
- Settings has a heading and short footer for every section, with icons colored by section, and Universal Clipboard opens its own sheet
- The App Lock Password shows the lock screen's vault door wherever it's set, changed or managed, so it's plainly the password the lock screen asks for. The backup password has a shield wherever it's set, entered or changed
- Decrypting a backup asks for its password under the backup password's shield, with the field ready to type in and Return to decrypt. While it works, it says how long it can take, and Cancel stops it. A wrong password shakes the field, and the right one opens the lock
- The Danger Zone is a sheet that says what deleting removes and what's kept, and asks you to confirm before it deletes anything. Deleting all data also deletes the backup password, so restoring an old backup afterwards needs its password
- Item pages look like the editor: the item's badge at the top and cards beneath it, with a larger live code on a code's page
- Tapping + opens one sheet that starts with the kinds of item to choose from, under its New Item title, and slides straight into the editor for the one chosen
- The Backups, Auto-Backup and Restore pages open with headers, and Backups leads with when you last backed up. Restore asks for Face ID or the passcode before it imports anything, even with no backup password set
- Auto-backup always keeps the newest backup it made, however long ago, so a shorter Keep Backups For time, or a vault that hasn't changed in a while, still leaves one
- Restore's import sheet opens with a header saying what's about to happen, with the symbol of the Restore row that opened it: importing, merging, or replacing the vault, in red. Choosing a PDF and scanning QR codes are rows beneath it. A file that isn't a backup says so in the header, with an error haptic, instead of in a red card
- Once the backup is decrypted, the import sheet's header says what importing will do, over a button named for it: Import, Merge, or Replace Vault in red. When it's done, a green tick bounces with the success haptic. If it fails, the header says why, with the button beneath to try again
- On a device with no passcode, Restore, the Backup Password sheet, the Danger Zone and deleting a set-aside vault say to set up a passcode, instead of asking to authenticate and failing
- When the vault can't be opened, its screen suggests restoring a backup of your iPhone or getting in touch, and says to keep Vault installed, since deleting the app deletes its data
- Auto-backup's cleanup only deletes backups it recorded making, instead of any auto-backup PDF in the folder. Existing setups are seeded once with the files the old cleanup would have deleted, so they carry on being cleaned up
- Choosing a shorter time in Keep Backups For asks first, and says that older auto-backups are deleted straight away
- The text in a code's timer bar is smaller and readable on every bar color
- Images in Markdown notes aren't loaded, so opening a note never goes online
- Widgets on the Lock Screen and in StandBy hide their codes, sites and accounts until the iPhone is unlocked, and copying a code from a widget asks for the iPhone to be unlocked first
- The Restore page offers Import & Merge and Import & Override only when the feed shows items. When it shows none, it offers Import Backup, which keeps anything already in the vault
- The AutoFill sheet locks when the iPhone does, as Vault does: with App Lock on, locking the iPhone with the sheet open hides the codes until the sheet is unlocked again
- Restoring a backup always asks for the password it was made with, even when it's the backup password set now. The backup password kept on the device only makes backups
- A new backup password has to be at least 8 characters, and not only numbers, like the App Lock Password. The form says so, and a password set before this keeps working
- The Backups FAQ explains that deleted items, including those a killphrase deleted, stay in backups made before they were deleted, and in an auto-backup folder until its older backups are cleaned up
- Any App Lock Password that opens Vault, your real one or a duress one, starts the waits after wrong passwords again, as well as the count towards erasing after 10, and the erasing settings say so. The Duress Password FAQ explains what that means for someone who has your duress password
- Setting a duress password asks for the current App Lock Password, which waits after wrong ones as changing the password does
- Encrypted items, recovery phrases and backups are encrypted with Apple's CryptoKit instead of the CryptoSwift library. It's the same AES-GCM, so everything encrypted before opens as it always has, and saving a backup is faster. All of Vault's encryption is now Apple's
- Help and the privacy policy say more exactly where Vault's data goes: the iPhone's own backups include the vault, and Vault has no analytics. The Duress Password page explains killphrases, and what can still give a duress vault away

### Removed

- The hand-made `VaultLogo.png` app icon (replaced by the generated set)
- The Universal Clipboard switches for passwords and other content, which had no effect
