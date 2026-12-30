# Split Backup sheets

A Split Backup is three printed sheets. Any two of them open a backup, in place of typing its password. One alone says
nothing about the password.

This is the whole format, so the password can be read from two sheets without Vault, whatever happens to it. Sheets are on paper, so
version 1 never changes: `SplitBackupTests` checks Vault against the examples below, which an implementation that shares
no code with Vault made.

## Read this first

- **The sheets hold the backup password, not a backup.** To restore anything you also need a backup made with that
  password: a PDF backup, printed or saved, or an auto-backup. Opening the backup itself still takes Vault, or its
  source code: the format of backups isn't described here.
- **Items with a password of their own stay locked** when the backup is open. Recovery phrases, private keys and some
  notes need their own passwords too. They're not on the sheets, unless whoever made them wrote them in the note.

## Opening two sheets without Vault

Scan each sheet's QR code with any app that shows its text, on a device you trust, with no network if you can. Never paste
it into a website. Both QR codes on a sheet are the same, so one is enough. Then run this with Python 3 and its
`cryptography` package, giving it the text of two sheets:

```python
import base64, hashlib, sys
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

def read(text):
    encoded = text.strip().removeprefix("VAULT-SPLIT-BACKUP:")
    data = base64.b32decode(encoded + "=" * (-len(encoded) % 8))
    assert data[0] == 1 and len(data) == 626, "not a version 1 sheet"
    assert hashlib.sha256(data[:-4]).digest()[:4] == data[-4:], "misread"
    return {"set": data[1:17], "number": data[17], "halves": (data[18:50], data[50:82]), "box": data[82:622]}

low, high = sorted((read(text) for text in sys.argv[1:3]), key=lambda sheet: sheet["number"])
assert low["set"] == high["set"], "the sheets are from two sets"
assert low["number"] != high["number"], "that's the same sheet twice"
assert low["box"] == high["box"], "one of the sheets isn't what Vault printed"
which = {(1, 2): (0, 0), (1, 3): (1, 0), (2, 3): (1, 1)}[low["number"], high["number"]]
secret = bytes(a ^ b for a, b in zip(low["halves"][which[0]], high["halves"][which[1]]))
key = HKDF(hashes.SHA256(), 32, salt=low["set"], info=b"vault.split-backup.v1").derive(secret)
plain = AESGCM(key).decrypt(low["box"][:12], low["box"][12:], b"\x01" + low["set"])
for name in ("Password", "Note"):
    length = int.from_bytes(plain[:2], "big")
    print(f"{name}: {plain[2:2 + length].decode()}")
    plain = plain[2 + length:]
```

It prints the backup password, and the note if there is one.

## The format

The QR code is `VAULT-SPLIT-BACKUP:`, then these 626 bytes in base 32 (RFC 4648, section 6), without padding.

| Offset | Bytes | What it is |
|---|---|---|
| 0 | 1 | Version: 1 |
| 1 | 16 | Set ID: random, and the same on all three sheets |
| 17 | 1 | Sheet number: 1, 2 or 3 |
| 18 | 32 | First half |
| 50 | 32 | Second half |
| 82 | 540 | Box: a 12-byte nonce, 512 encrypted bytes, then a 16-byte tag. The same on all three sheets |
| 622 | 4 | Checksum: the first 4 bytes of the SHA-256 of everything before it |

If there's ever another version, its sheets will also start with `VAULT-SPLIT-BACKUP:` and base 32, with the version as
the first byte. Everything after that byte may differ, its length too.

The set code printed on a sheet, such as `7KQ-M2X`, is only there to keep a set together. It's the first 30 bits of the
set ID, 5 at a time, in the alphabet `0123456789ABCDEFGHJKMNPQRSTVWXYZ`.

### The secret and its halves

`S` is 32 random bytes, new for each set. For each pair of sheets it's split afresh into two halves, one of them random
and the other `S` XOR that one:

| Sheet | First half | Second half |
|---|---|---|
| 1 | `a12` | `a13` |
| 2 | `b12` = `S` XOR `a12` | `a23` |
| 3 | `b13` = `S` XOR `a13` | `b23` = `S` XOR `a23` |

So `S` is `a12` XOR `b12` from sheets 1 and 2, `a13` XOR `b13` from sheets 1 and 3, and `a23` XOR `b23` from sheets 2
and 3.

The two halves on one sheet belong to different pairs. Each is as likely to be any 32 bytes as any other, and neither
depends on the other or on `S`, so they say nothing about it.

Every sheet has the box as well, which shows when a guess at `S` is right. So one sheet's secrecy rests on the box:
there are 2^256 values of `S` to try, and reading the box any other way means breaking AES-256.

### The box

- **Key:** HKDF-SHA256 (RFC 5869) with `S` as the input, the set ID as the salt, `vault.split-backup.v1` as the info, and 32 bytes
  out.
- **Encryption:** AES-256-GCM (NIST SP 800-38D). The authenticated data is the version byte, then the set ID.
- **Plaintext, always 512 bytes:** the length of the password in 2 bytes, the highest first, then the password in UTF-8,
  then the note the same way, then zeros. A set with no note has a length of zero for it. The password is exactly what
  was typed, with no Unicode normalization, as a different spelling of an accent gives a different key. Together the
  two can take at most 508 bytes.

The box has no slow key derivation, as `S` is random and can't be guessed.

### What the checks are for

The checksum only catches a misread code. It has no key, so anyone can make a sheet with a good one. What shows that two
sheets are what Vault printed is that their boxes are the same and open. Nothing proves who made a set.

## Example

The password is `correct horse battery staple`, and the note is `Café: the phrase's password is in the safe.` In place of
random bytes, the set ID is the bytes 0 to 15, `S` is 16 to 47, `a12` is 48 to 79, `a13` is 80 to 111, `a23` is 112 to
143, and the nonce is 144 to 155.

Sheet 1:

```
VAULT-SPLIT-BACKUP:AEAACAQDAQCQMBYIBEFAWDANBYHQCMBRGIZTINJWG44DSOR3HQ6T4P2AIFBEGRCFIZDUQSKKJNGE2TSPKBIVEU2UKVLFOWCZLJNVYXK6L5QGCYTDMRSWMZ3INFVGW3DNNZXZBEMSSOKJLFUXTCMZVGYM7K5SVHVVHLPGZOUENK43UYEBQWQU3VS7VJ4JOEUEQBLIV7DPPKGARXSLCL6K2KCURM2OB5Y6CVEBGCNJOXWGCUNBDIAWKLIFLPXIWP3YVFQU3D5CDETFLWKKRJCBRM75TUAHY6XLWMCFONQ3XCL5P7U2FE2S3465FDZWBZT4XXSKSQVEDZECXMYUINZ7RZYXPF7CQ7QETL45YEF3ZQMUYPH7HE7TCMMFW5U2S2SMAUCTDJTD6EYNMQBQJM4NMRKEXRTEODCMAIEHA2DZBFKO4FALBHUON5BU5FRLO4XRYECD5E5FFSX4RLBZWBC3YPSQQZYV5GWERLN3VUFYS7L227ANIMQQW76VLQKKDRRJF2KZW6FU4WZGODRSRMLHMV3SR7L4JIJXWWRQJRVIGWZ2RPERBLQYNZ5WHIRMYF4IPVONLVOHZ3IJLWZQGKX6GNYMWQOV7G2INPR6BPVUNVRUYS7PHBBMQFI7WFQRJCNVAXXLVEMTSUYEUDWFRM2Q7PRJ6CDMCVN6ZFRUJ7MYKVQGQ4HZGWXYQIK6ABV4NGSJJPTRC5B2A64OQTBKUHUGSUEVGOIEZR66HLK2KDUWOLV64HHZIVQENIZWRC7KUJPEC5XEWHCTNX7WKIYDCTT54XKUHIZFY72MSB7O4AHA3QANN3VRQJQCVKLA2M5QZEKB2LL3BGEZXPIM63TAYZJDVASVGEVSL2LKXCXQNKHRNSCYKPKNDVJLMHUCQU7FHKKGC5ZGT3KGTQ5PSQVCYYXQO5FZRHLWTZGT66CSPKFMDB42UPNNQ6RWE6RZFRT7LBJEY4D5K2RITMYCGEHLIJ2RYP5UF5KHUP672LXCLEBOMU
```

Sheet 2:

```
VAULT-SPLIT-BACKUP:AEAACAQDAQCQMBYIBEFAWDANBYHQEIBAEAQCAIBAEAQCAIBAEAQCAIDAMBQGAYDAMBQGAYDAMBQGAYDAOBYXE43UOV3HO6DZPJ5XY7L6P6AIDAUDQSCYNB4IRGFIXDENR2HZBEMSSOKJLFUXTCMZVGYM7K5SVHVVHLPGZOUENK43UYEBQWQU3VS7VJ4JOEUEQBLIV7DPPKGARXSLCL6K2KCURM2OB5Y6CVEBGCNJOXWGCUNBDIAWKLIFLPXIWP3YVFQU3D5CDETFLWKKRJCBRM75TUAHY6XLWMCFONQ3XCL5P7U2FE2S3465FDZWBZT4XXSKSQVEDZECXMYUINZ7RZYXPF7CQ7QETL45YEF3ZQMUYPH7HE7TCMMFW5U2S2SMAUCTDJTD6EYNMQBQJM4NMRKEXRTEODCMAIEHA2DZBFKO4FALBHUON5BU5FRLO4XRYECD5E5FFSX4RLBZWBC3YPSQQZYV5GWERLN3VUFYS7L227ANIMQQW76VLQKKDRRJF2KZW6FU4WZGODRSRMLHMV3SR7L4JIJXWWRQJRVIGWZ2RPERBLQYNZ5WHIRMYF4IPVONLVOHZ3IJLWZQGKX6GNYMWQOV7G2INPR6BPVUNVRUYS7PHBBMQFI7WFQRJCNVAXXLVEMTSUYEUDWFRM2Q7PRJ6CDMCVN6ZFRUJ7MYKVQGQ4HZGWXYQIK6ABV4NGSJJPTRC5B2A64OQTBKUHUGSUEVGOIEZR66HLK2KDUWOLV64HHZIVQENIZWRC7KUJPEC5XEWHCTNX7WKIYDCTT54XKUHIZFY72MSB7O4AHA3QANN3VRQJQCVKLA2M5QZEKB2LL3BGEZXPIM63TAYZJDVASVGEVSL2LKXCXQNKHRNSCYKPKNDVJLMHUCQU7FHKKGC5ZGT3KGTQ5PSQVCYYXQO5FZRHLWTZGT66CSPKFMDB42UPNNQ6RWE6RZFRT7LBJEY4D5K2RITMYCGEHLIJ2RYP5UF5KHUP672LXBGHBYZA
```

Sheet 3:

```
VAULT-SPLIT-BACKUP:AEAACAQDAQCQMBYIBEFAWDANBYHQGQCAIBAEAQCAIBAEAQCAIBAEAQCAIBAEAQCAIBAEAQCAIBAEAQCAMBQGAYDAMBQGAYDAMBQGAYDAMCQKBIFAUCQKBIFAUCQKBIFAUCQJBEMSSOKJLFUXTCMZVGYM7K5SVHVVHLPGZOUENK43UYEBQWQU3VS7VJ4JOEUEQBLIV7DPPKGARXSLCL6K2KCURM2OB5Y6CVEBGCNJOXWGCUNBDIAWKLIFLPXIWP3YVFQU3D5CDETFLWKKRJCBRM75TUAHY6XLWMCFONQ3XCL5P7U2FE2S3465FDZWBZT4XXSKSQVEDZECXMYUINZ7RZYXPF7CQ7QETL45YEF3ZQMUYPH7HE7TCMMFW5U2S2SMAUCTDJTD6EYNMQBQJM4NMRKEXRTEODCMAIEHA2DZBFKO4FALBHUON5BU5FRLO4XRYECD5E5FFSX4RLBZWBC3YPSQQZYV5GWERLN3VUFYS7L227ANIMQQW76VLQKKDRRJF2KZW6FU4WZGODRSRMLHMV3SR7L4JIJXWWRQJRVIGWZ2RPERBLQYNZ5WHIRMYF4IPVONLVOHZ3IJLWZQGKX6GNYMWQOV7G2INPR6BPVUNVRUYS7PHBBMQFI7WFQRJCNVAXXLVEMTSUYEUDWFRM2Q7PRJ6CDMCVN6ZFRUJ7MYKVQGQ4HZGWXYQIK6ABV4NGSJJPTRC5B2A64OQTBKUHUGSUEVGOIEZR66HLK2KDUWOLV64HHZIVQENIZWRC7KUJPEC5XEWHCTNX7WKIYDCTT54XKUHIZFY72MSB7O4AHA3QANN3VRQJQCVKLA2M5QZEKB2LL3BGEZXPIM63TAYZJDVASVGEVSL2LKXCXQNKHRNSCYKPKNDVJLMHUCQU7FHKKGC5ZGT3KGTQ5PSQVCYYXQO5FZRHLWTZGT66CSPKFMDB42UPNNQ6RWE6RZFRT7LBJEY4D5K2RITMYCGEHLIJ2RYP5UF5KHUP672LXN22FUL4
```
