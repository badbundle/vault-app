# Vault storage states

Every state the disk and the vault's files can be in, what Vault does in each, and the tests that pin it (VAULT-168).
A test names its row by ID in its documentation, so a search for the ID finds it.

For each state, the tests check three things:

- **What Vault shows**: the screen, error or result the user gets.
- **That it never makes things worse**: nothing it couldn't read is overwritten or deleted.
- **The way back to a working vault**: what gets the user there, and how quickly.

The storage itself is described in [`on-device-encryption.md`](./on-device-encryption.md), and the promises it keeps in
[`security-model.md`](./security-model.md).

## Making each state in a test

The tests make every state deterministically, without a real disk failing:

- `InMemorySlotFileSystem.damage(_:_:)` damages a file's bytes in place with a `FileDamage`: emptied, cut short at a
  chosen length, a bit flipped at a chosen offset, bytes written over a range, or bytes added at the end.
  `FileDamage.apply(toFileAt:)` does the same to a real file, such as the SQLite store.
- The plain store's tests copy a real store, made once per run and kept open, into a directory of their own with
  SQLite's `VACUUM INTO`, so no test damages, replaces or removes a file SQLite has open. Their directories are
  removed by the next run, once the process that had them open has ended.
- `SlotFileRegion` gives the offset of every part of the encrypted file: each header field, and each slot's nonce, key
  box, body and last byte. `SlotFileRegion.flipped(in:)` is the smallest change to that part.
- `FaultInjectingSlotFileSystem` makes any step fail (`fail(atSteps:)`), crash (`crash(atStep:)`), keep failing
  (`failEvery(stepNamed:fromStep:)`), or run out of space (`diskFull(fromStep:)`, `ENOSPC` on every create, flush and
  rename from then on) or go read-only (`readOnly(fromStep:)`, `EROFS`). `inject(_:errorCode:)` picks the `POSIXError`
  a failing step throws, such as `EIO`.
- `InMemorySlotFileSystem.isDeviceLocked` makes files with complete protection unreadable, as on a locked iPhone.
- `InMemoryDeviceKeyStore.failToRead()`, `failToMake()` and `failToRemove()` make the keychain fail.

## The encrypted vault file

`vault-slots.v1`: a 128-byte header, then 16 slots. Each slot is a nonce, a key box and a body, the body one
AES-GCM box ([`on-device-encryption.md`](./on-device-encryption.md#on-disk-format)).

| ID | State | What Vault shows | Never makes it worse | Way back | Pinned by |
| --- | --- | --- | --- | --- | --- |
| E1 | Missing, with the password on | Launch recovery's "Vault Unavailable" screen (`vaultMissing`) when nothing else is left either; otherwise the lock screen's error | Nothing is deleted, the keychain items included, unless the count of wrong attempts shows an erase was meant | Restore a device backup with Vault's data, or erase and start again, then restore a backup PDF | `VaultStorageRecoveryTests` `recover_encryptedWithNoVaultLeftAndNoSignOfAnErase_touchesNothing`; `VaultUnlockServiceTests` `unlock_withoutAVaultFile_throwsWithoutCountingAnAttempt` |
| E2 | Emptied, cut short, or longer than its slots | The lock screen's error: `notASlotFile` or `malformed` | Refused before the attempt is counted or anything derived; the file is left as it was | Restore a backup | `VaultUnlockServiceTests` `unlock_fileThatIsntASlotFileAnyMore_throwsBeforeCountingAndLeavesTheFile` |
| E3 | Header damaged in a field with one right value: magic, a version of 0, slot count, slot size, KDF id, the zero gap, the reserved bytes | Nothing: the field is put back as the file is read, so the vault opens with its password, and a wrong password is wrong, as with the header intact. A version above this one is refused as a newer app's file, as in E2 (`unsupportedVersion`) | The file is left as it was until the vault's next save, which writes the header back as it should be. Every password does the same work as with the header intact, so nothing shows the header was damaged (G111) | None needed | `VaultUnlockServiceTests` `unlock_headerDamagedInFieldsWithOneRightValue_doesTheSameWorkForEveryPassword`, `unlock_headerDamagedInAFieldWithOneRightValue_isWrittenBackByTheNextSave`; `VaultSlotFileTests` `initRepairingTheHeader_putsBackAFieldWithOneRightValue` |
| E4 | Header damaged in what the key is derived from: Argon2 memory, passes, lanes, or the salt | "Wrong password", for every password | The file is left as it was. **Limit:** it can't be told from a wrong password, so each try counts towards erasing after failed passwords, when that's on | Restore a backup | `VaultUnlockServiceTests` `unlock_headerDamagedInWhatTheKeyIsDerivedFrom_isAWrongPasswordAndLeavesTheFile` |
| E5 | A slot's nonce or key box damaged | "Wrong password" for that vault; every other vault opens | As E4 | Restore a backup | `VaultUnlockServiceTests` `unlock_slotDamagedBeforeItsBody_isAWrongPasswordForThatVaultOnly` |
| E6 | A slot's body damaged anywhere | "This vault is damaged and couldn't be opened. Nothing was deleted." (`vaultUnreadable`) | The file is left as it was. The password was right, so the attempt isn't left counted: tries of the right password never erase the vault | Start again with the vault set aside, from the lock screen, then restore a backup | `VaultUnlockServiceTests` `unlock_bodyDamaged_throwsResetsTheCountAndLeavesTheFile`, `unlock_passwordOpeningADamagedVault_throwsAtTheDeadline` |
| E7 | Another vault's slot damaged | Nothing: this vault opens | Nothing changes | None needed | `VaultUnlockServiceTests` `unlock_anotherSlotDamaged_opensThisVault` |
| E8 | A payload saved by a newer version of Vault | "This vault was saved by a newer version of Vault." (`vaultFromANewerVersion`) | Never opened, so this version can't drop what the newer one added by saving over it; the count is reset | Update Vault | `VaultUnlockServiceTests` `unlock_vaultFromANewerVersion_throwsResetsTheCountAndLeavesTheFile` |
| E9 | A body that opens, with a payload that doesn't decode: not JSON, empty, cut short, missing `items`, the vault's own metadata damaged, or a payload version below the first | `vaultUnreadable`, as for E6, and none of the vault opens | The file is left as it was; the count is reset | As for E6 | `VaultUnlockServiceDamageTests` `unlock_payloadThatDoesntDecode_throwsResetsTheCountAndLeavesTheFile` |
| E10 | A body compressed in a way this version doesn't know | As for E8 (`vaultFromANewerVersion`) | Never opened | Update Vault | `VaultSlotFileTests` `openPayload_refusesACompressionItDoesNotKnow` |
| E11 | A payload that decodes, except for some items or tags | The vault opens without them, and the feed says how many couldn't be read. The vault keeps that in its own metadata, so it still says so after a save. Its items and tags aren't edited, deleted or restored over, and no duress vault is made from it, until the user allows changes there | Before anything opens, the file is kept as it was read, with any header field that has one right value put back (E3), still encrypted, under a name of its own (`vault-slots.set-aside-…`), once for each different file. If it can't be kept, nothing opens (`vaultCouldntKeepACopy`: free up space and try again). A change that deletes or replaces anything removes the copies first, and isn't made if they can't be (G108). Auto-backup deletes no older backup meanwhile, as the new ones lack what couldn't be read (G62) | Restore what's missing from a backup | `VaultUnlockServiceDamageTests` `unlock_payloadWithARecordDamaged_opensWhatDecodesAndSetsTheFileAside`, `unlock_damagedVaultAgainAndAfterSaving_keepsOneCopy`, `unlock_damagedVaultThatCantBeSetAside_throwsAndOpensNothing`; `VaultSetAsideTests`; `AutoBackupServiceImplTests` `forceBackup_whileTheVaultLacksRecords_deletesNoBackupUntilItNoLongerDoes` |

## The storage state

`vault-storage-state.json`: the mode, and the journal of a change underway.

| ID | State | What Vault shows | Never makes it worse | Way back | Pinned by |
| --- | --- | --- | --- | --- | --- |
| J1 | Damaged: empty, not JSON, or cut short | "Vault Unavailable" (`storeUnreadable`); the extensions treat the vault as locked | Recovery stops before deleting anything, temp files included | Restore a device backup | `VaultStorageRecoveryDamageTests` `recover_stateFileThatDoesntRead_throwsAndTouchesNothing`, `extensions_stateFileThatDoesntRead_isNotPlain` |
| J2 | Written by a newer version, with a mode or transition this one doesn't know | As J1 | As J1 | Update Vault | As J1 |
| J3 | Missing, beside an encrypted file | "Vault Unavailable", unless the plain store holds items and the encrypted file is a stray | The encrypted file is only deleted if the plain store holds items | Restore a device backup | `VaultStorageRecoveryTests` `recover_plainWithAnEncryptedFileButNoPlainStore_deletesNothing`, `recover_noStateFileWithAnEncryptedFileAndNoItemsInThePlainStore_deletesNothing` |

## Launch recovery with damaged files

| ID | State | What Vault shows | Never makes it worse | Way back | Pinned by |
| --- | --- | --- | --- | --- | --- |
| R1 | Password on, encrypted file damaged | The lock screen, which then shows E2 to E9 | Recovery never reads the file, and keeps a leftover device key it can't show opens nothing | As E2 to E9 | `VaultStorageRecoveryDamageTests` `recover_passwordModeWithADamagedEncryptedFile_isPasswordAndDeletesNothing` |
| R2 | A turn off or on stopped part way, encrypted file damaged in a way reading it doesn't put back (E2, or a version above this one). A header damaged only in fields with one right value is put back, and the turn settles from what the device key opens, as with the header intact (E3) | "Vault Unavailable" | Nothing changes: the journal stays, and the device key | Restore a backup | `VaultStorageRecoveryDamageTests` `recover_turningThePasswordOffOrOnWithADamagedFile_throwsAndChangesNothing`; `VaultStorageRecoveryTests` `recover_whileTurningThePasswordOffOrOn_withARepairableHeader_settlesFromWhatTheDeviceKeyOpens` |
| R3 | A committed conversion deleting the plain store, with the encrypted file's header damaged | "Vault Unavailable" (`plainStoreWithoutEncryptedFile`) | The plain store stays: it may be the only copy that reads. While the device is locked only the size can be checked, and a file the right size finishes the deletion | Restore a device backup | `VaultStorageRecoveryDamageTests` `recover_deletingThePlainStoreWithADamagedEncryptedFile_deletesNothing`; `VaultStorageRecoveryTests` `recover_whileDeletingThePlainStore_onALockedDevice_finishes` |
| R4 | A turn off or on stopped part way, with the header damaged in what the key is derived from (E4) | "Vault Unavailable" (`headerDamagedWhileTurning`). Any password tried meanwhile is refused without being counted | Nothing changes: the device key opens nothing, but the header isn't the one journaled, so that says nothing about the key. It's kept, and the journal stays. Turning the password back on journals nothing if the header is damaged already. **Limits:** a journal written by a version before this one has no header digest, so it settles from what the device key opens. A damaged nonce or key box (E5) can't be told from a rekeyed slot | The next launch settles it once the file is good again, such as from a device backup | `VaultPasswordChangeServiceTests` `operation_stoppedThenHeaderDamaged_keepsTheDeviceKeyUntilTheFileIsGoodAgain`, `turnOnPassword_headerDamagedSinceTheVaultOpened_keepsTheDeviceKey`; `VaultStorageRecoveryTests` `recover_whileTurningThePasswordOffOrOn_journaledByAnEarlierVersion_settles` |

## The plain store

`vault-primary.sqlite`, with its `-wal` and `-shm`, while the App Lock Password is off on iOS. The Mac's is only in
memory. When the app can't open it, it moves its files into a `vault-primary.failed-open-<date>` folder beside it
and opens an empty store. The extensions never move anything.

| ID | State | What Vault shows | Never makes it worse | Way back | Pinned by |
| --- | --- | --- | --- | --- | --- |
| P1 | Not a database, or its header damaged | An empty vault. The Backups page lists the copy set aside. An extension shows nothing | Its files are set aside byte for byte, never deleted; an extension touches nothing | Restore a backup PDF or a device backup. **Gap:** nothing says so at launch | `PersistedLocalVaultStoreDamageTests` `open_storeDamagedInItsHeader_setsItAsideExactlyAndOpensEmpty`, `openOnly_storeThatDoesntOpen_throwsAndTouchesNothing`; `PersistedLocalVaultStoreFactoryTests` `makeVaultStore_archivesUnreadableExistingStoreThenCreatesFreshStore` |
| P2 | Cut short | As P1 | As P1 | As P1 | As P1 |
| P3 | A page Core Data reads as it opens damaged | As P1 | As P1 | As P1 | `PersistedLocalVaultStoreDamageTests` `open_storeDamagedInADataPage_setsItAsideExactlyAndOpensEmpty` |
| P4 | Emptied to no bytes | An empty vault | Nothing was in it to lose | Restore a backup | `PersistedLocalVaultStoreDamageTests` `open_emptiedStore_startsANewStoreInIt` |
| P5 | The write-ahead log lost | The vault as last checkpointed | **Limit:** what was only in the log is gone, and SQLite can't tell | Restore a backup | `PersistedLocalVaultStoreDamageTests` `open_storeWhoseWriteAheadLogIsLost_opensWithWhatWasCheckpointed` |
| P6 | Stale shared memory | The vault | SQLite rebuilds it | None needed | `PersistedLocalVaultStoreDamageTests` `open_storeWithStaleSharedMemory_opensWithEverything` |
| P7 | The log and shared memory without their database | An empty vault | The log can't be read without its database | Restore a backup | `PersistedLocalVaultStoreDamageTests` `open_sidecarsWithoutTheirDatabase_startsANewStore` |
| P8 | Written by a newer version, with a model this one doesn't know | As P1 | As P1: this version never writes over it | Update Vault, then restore the copy set aside | `PersistedLocalVaultStoreDamageTests` `open_storeFromANewerVersion_setsItAsideExactlyAndOpensEmpty` |
| P9 | Read-only | The vault | Nothing is set aside or deleted | None needed to read it | `PersistedLocalVaultStoreDamageTests` `open_readOnlyStore_opensWithEverythingAndSetsNothingAside` |
| P10 | Locked by another process | Not tested: Core Data waits out SQLite's busy timeout | — | — | none |
| P11 | Left part way through a migration | Core Data migrates each stage in a transaction, so a stopped migration leaves the last version | Each version's store migrates to the latest | None needed | `PersistedSchemaMigrationExecutionTests`. A crash in a migration isn't emulated |

## Writes that fail

Each step of every write: `FaultInjectingSlotFileSystem` names them, and the tests try a fault at every one.

| ID | State | What Vault shows | Never makes it worse | Way back | Pinned by |
| --- | --- | --- | --- | --- | --- |
| W1 | A save, on a full disk from any step up to the rename | The save's error, `ENOSPC` | The file and the open vault are as they were, with no temp file | Free some space: the next change saves | `EncryptedVaultStoreTests` `save_diskFullOrReadOnlyFromAnyStep_throwsWhyAndLeavesTheFileAndTheStoreAsTheyWere` |
| W2 | A save, on a volume gone read-only | `EROFS` | As W1; a temp file made before can't be removed until the next save | As W1 | As W1 |
| W3 | A save failing, or crashing, at any step | The save's error | The old vault or the new one, never a mix; stray temp files are removed | The next launch | `EncryptedVaultStoreTests` `save_failingAtAnyStepUpToTheRename_leavesTheFileAndTheStoreAsTheyWere`, `save_crashingAtAnyStep_leavesTheOldOrNewVaultForTheNextLaunch`, `save_failingToFlushTheDirectory_stillSaves` |
| W4 | Changing, turning off or turning on the password: a full disk, `EIO`, a failure or a crash from any step | The change's error | The next launch finds the vault intact, wrapped with the old key or the new one, never neither | The next launch | `VaultPasswordChangeServiceTests` `operation_diskFullFromAnyStep_recoversAtLaunch`, `operation_failingWithAnIOErrorAtAnyStep_recoversAtLaunch`, `operation_failingAtAnyStep_recoversAtLaunch`, `operation_stoppedAtAnyStep_recoversAtLaunch` |
| W5 | Setting the password, converting the plain store: a full disk, a failure or a crash from any step | The error | The plain vault if it hadn't committed, the encrypted one if it had: never both, never neither | The next launch | `VaultEncryptionConverterTests` `encrypt_diskFullFromAnyStep_leavesThePlainVaultOrTheEncryptedOneForTheNextLaunch`, `encrypt_failingAtAnyStep_leavesThePlainVaultOrTheEncryptedOne`, `encrypt_crashingAtAnyStep_leavesThePlainVaultOrTheEncryptedOneForTheNextLaunch` |
| W6 | Importing a backup over the vault on a full disk | `ENOSPC` | The vault is as it was | Free some space and import again | `EncryptedVaultStoreTests` `importAndOverrideVault_diskFull_leavesTheVaultAsItWas` |
| W7 | Erasing: a failure or a crash at any step | The erase's error | No vault is left half erased: the next launch finishes | Erase again, or relaunch | `VaultEraserTests` `erase_failingAtAnyStep_leavesNoVaultAndErasingAgainFinishes`, `erase_crashingAtAnyStep_isFinishedByTheNextLaunch` |
| W8 | The directory can't be listed at launch | "Vault Unavailable" | Recovery stops before deleting anything | Relaunch | `VaultStorageRecoveryDamageTests` `recover_directoryUnreadable_throwsAndDeletesNothing` |
| W9 | The plain store's SQLite save on a full disk | Not tested: a real SQLite file can't be given a full disk in a test | SQLite rolls the transaction back | — | none |

## Data protection and keys

| ID | State | What Vault shows | Never makes it worse | Way back | Pinned by |
| --- | --- | --- | --- | --- | --- |
| K1 | The encrypted file unreadable while the device is locked | The lock screen's error | Nothing counted or derived | Unlock the device and try again | `VaultUnlockServiceTests` `unlock_fileUnreadableWhileTheDeviceIsLocked_throwsWithoutCountingThenOpensOnceItsUnlocked` |
| K2 | The password off, and the device key missing | "Vault Unavailable" (`deviceKeyMissing`) | Nothing is deleted | Restore an encrypted or iCloud device backup | `VaultStorageRecoveryDamageTests` `recover_deviceKeyModeWithoutTheKey_reportsItMissingAndDeletesNothing` |
| K3 | The password off, and the keychain failing at launch | "Vault Unavailable" (`storeUnreadable`) | Nothing is deleted; the key isn't taken to be missing | Relaunch | `VaultStorageRecoveryDamageTests` `recover_deviceKeyModeWithTheKeychainFailing_throwsAndDeletesNothing` |
| K4 | A turn off or on stopped part way, and the keychain failing | "Vault Unavailable" | The journal stays for the next launch | Relaunch | `VaultStorageRecoveryDamageTests` `recover_turningThePasswordOffWithTheKeychainFailing_throwsAndChangesNothing` |

## Leftovers from a crash

| ID | State | What Vault shows | Never makes it worse | Way back | Pinned by |
| --- | --- | --- | --- | --- | --- |
| C1 | Temp copies of the encrypted file | Nothing | Removed by the next open or save, under the lock | None needed | `EncryptedVaultStoreTests` `open_removesTemporaryFilesACrashLeftBehind`; `EncryptedVaultFileTests` `open_removesOnlyTemporaryFiles`, `write_thatCantRemoveAStrayTempFile_writesNothing` |
| C2 | The plain store's log or shared memory without its database, beside an encrypted file, with no journal | "Vault Unavailable" (`encryptedFileWithoutPlainStore`) | Nothing is deleted: the encrypted file might be the vault | Restore a device backup | `VaultStorageRecoveryDamageTests` `recover_plainWithOnlyTheStoresSidecarsAndAnEncryptedFile_deletesNothing` |
| C3 | Temp copies of the storage state | Nothing | Removed at launch | None needed | `VaultStorageRecoveryTests` `recover_encrypted_touchesNothingButStrayStateTempFiles` |
| C4 | A copy of the plain store set aside | The Backups page lists it | Never deleted but by the user, or by setting the password once they agree | Delete it from the Backups page | `PersistedLocalVaultStoreFactoryTests`; `VaultEncryptionConverterTests` `encrypt_withArchives_refusesUntilTheUserAgreesToDeleteThem` |

## Gaps

What the tests show Vault doesn't do yet:

- **E11:** nothing in the app opens a copy set aside, and no page lists them. A copy is kept for a later tool to read
  back what it can, and goes with the first change that deletes or replaces anything, on iOS and the Mac alike. An
  older app, which reads the same payload version, drops the vault's record that it opened part way the next time it
  saves (G108).
- **P1 to P3, P8:** the app opens an empty vault after setting the store aside, and says so only on the Backups page.
- **P10, W9:** a plain store locked by another process, and a full disk under SQLite, aren't tested.

## Decisions

- **E3:** decided: the slots of a file whose header is damaged only in fields with one right value are tried, with
  those values put back, as long as every password does the same work. Those fields never reach what the key
  boxes authenticate, so putting them back can't change which slot opens. A version above this one isn't put back: a newer app's file
  would otherwise count every password as wrong, towards erasing.
- **E4:** a checksum of the header in its reserved bytes, so a damaged header can be told from a wrong password and
  isn't counted towards erasing, comes later, with the next format change. Today's versions put the reserved bytes
  back to zero as they read the vault file, so a checksum there needs a new version.
- **Starting again with the password off:** the device key is kept for the copies, apart from the device key, until
  the last copy goes. Decided, since erasing it instead would leave nothing on the device that opens the copy.
- **Changing a vault after a partial open:** once the user allows changes, deleting or replacing anything removes
  the copies set aside, with what couldn't be read in them, so the device keeps no memory of what was deleted
  (MANIFESTO C6). Decided: keeping them instead would need C6 to make them an exception, as it does for backups.
- **A killphrase on an item that couldn't be read:** it can't fire, as the item's hash is in what didn't decode.
  Accepted as a limit (G108).
