Backups are required to be encrypted with a password, which ensures that if a copy of your backup falls into the wrong hands, that person cannot access your data without the password.

## How does the encryption work?

When you enter an encryption password, it runs through a key derivation function (KDF) with some random salt that is used to generate a 256 bit key.
This key is then used with AES-GCM to perform a symmetric encryption of your vault.

The salt is chosen when you set the password, and every backup made with that password uses it.
So backups made with the same password can be told apart from ones made with another, though neither can be read.

This means the source of truth for the backup is the password that you choose, so you should make this as strong as possible.
The longer and more complex the better.

## What if my backup is leaked?

The KDF we use for backups in optimized builds of Vault is extremely strong: Argon2id, using 512 MB of memory, which is why it takes several seconds to generate your key (up to a minute on an older iPhone).
This dramatically increases the cost for an attacker to bruteforce your password in the event that your backup document is leaked, because they will have to do this long generation, and find that much memory, for every bruteforce attempt.

A backup password set in an earlier version of Vault used a different KDF. Vault never stores your password, so it strengthens the key it keeps instead: the first time you open Backups after updating, it runs the new KDF on that key in the background, without asking for your password. Backups made from then on need both, so restoring one takes a little longer. Backups made before keep the older protection, and the same salt, so someone with one of those can still try guesses at its cost.

Once you have chosen a sufficiently secure password, it should be infeasible that an attacker will be able to bruteforce your password within your lifetime (assuming the underlying encryption algorithms are not broken).

Please follow best-practices for creating strong passwords when choosing a backup password, it is the single point of failure for the security of your backups.
A **Split Backup** can get you back in if you forget it, but it doesn't make a weak password any harder to guess.
Vault asks for at least 8 characters, and not only numbers, but that's a minimum: it should be of similar complexity to a master password for a password manager.

## What else is in a backup?

Everything in your vault, and the keys Vault checks killphrases and search passphrases with, so they still work once the backup is restored.
That means someone who knows a backup's password could also try guesses at its killphrases and passphrases, so don't use a password from anywhere else as one.
