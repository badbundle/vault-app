A Split Backup is three printed sheets. Any two of them open your backups, in place of typing your backup password.
One sheet on its own says nothing about the password.

It's for two things: getting back into your backups if you forget the password, and letting someone you trust open them if you can't.

## Is it a backup?

No. **The sheets open a backup, they don't contain one.** Whoever uses them also needs a backup you made in Vault, printed or saved, so make sure they can find one.

The sheets open every backup made with the password you have set now, including automatic backups made long after you print them.

## Where should I keep them?

In three different places, or with three different people.
You can lose one and still open your backups with the other two.
If someone finds one, it tells them that you use Vault and have backups, and the day you made it, but nothing about your password.

Anyone with two sheets can read your backup password, and your private note if you wrote one, even without a backup. So never keep two together.
Print them if you can. If you save them, don't keep two in the same place, such as the same cloud storage.

## What still stays locked?

**Items with a password of their own.** Recovery phrases, private keys, and any notes you gave a password, stay locked after a backup is opened, and need their own passwords.
Vault doesn't store those passwords, so it can't put them on the sheets.

If someone may need those items without you, write in the private note where to find their passwords, or the passwords themselves.
The note is only as up to date as the day you made the sheets.

## What if I change my backup password?

The sheets you have still open the backups you made before the change. They don't open new ones, so make a new set for those.
Changing the password doesn't cancel old sheets: destroy them if you no longer want them to work, or destroy the backups they open.

Vault keeps no record of the sheets you've made, so it can't tell you how many sets there are.

## How do I use them?

In Backups, choose Restore or Check a Backup and open your backup. When Vault asks for its password, choose **Use Split Backup** and scan two sheets.
Check a Backup changes nothing, so it's a good way to test a new set.

## Why do I have to type my password to make them?

Vault keeps the key your password makes, but not the password, so it can't print it for you.
It's also why nobody can make sheets with only your unlocked device: Face ID isn't enough.

## What if someone makes me unlock Vault?

A sheet they find shows that you have backups. If you use a duress password, don't keep a sheet where it would give that away.
The set code printed on a sheet is random, so it says nothing about which backups or which vault the sheet is for. A sheet does have the date it was made on it.

## Can a sheet be faked?

Someone who gets hold of a sheet could put a bad copy in its place. Vault refuses a sheet that doesn't open with yours, and any two good ones still work.
The set code only helps you keep a set together. It doesn't prove who made a sheet, so test your set with Check a Backup if you think someone has touched one.

## Can they be opened without Vault?

The sheets can, but a backup still needs Vault. How the sheets work is published in full with Vault's source code, with a short program that reads the password and note from two of them.
A new random 256-bit key encrypts the password and note with AES-256-GCM, and is then split so that each sheet has two random halves that belong to different pairs.
One sheet's halves fit every possible key equally well. So with one sheet, reading your password means breaking AES-256, the encryption that protects your backups too.
