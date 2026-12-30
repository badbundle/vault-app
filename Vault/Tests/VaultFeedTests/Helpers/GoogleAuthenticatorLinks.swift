/// Exports from Google Authenticator, made with Google's own protocol buffer library from the published message.
///
/// None has a key anyone uses: each is "12345678901234567890", the test key of RFC 4226.
enum GoogleAuthenticatorLinks {
    /// "ada@example.com" at Example, "grace" at Sha256, "alan" at Sha512, and "counter" at Counter, counter-based at 4.
    static let onlyPart =
        "otpauth-migration://offline?data=Cj4KFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEhdFeGFtcGxlOmFkYUBleGFtcGxlLmNvbRoHRXhhbXBsZSABKAEwAgorChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIFZ3JhY2UaBlNoYTI1NiACKAIwAgoqChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIEYWxhbhoGU2hhNTEyIAMoATACCjAKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgdjb3VudGVyGgdDb3VudGVyIAEoATABOAQQAhgBKK76p7P7%2F%2F%2F%2F%2FwE%3D"
    /// Codes Vault can't add, and "fine" at H, which it can.
    static let unsupported =
        "otpauth-migration://offline?data=CiQKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgNtZDUaAUEgBCgBMAIKJAoUMTIzNDU2Nzg5MDEyMzQ1Njc4OTASA2FsZxoBQiAJKAEwAgonChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIGZGlnaXRzGgFDIAEoAzACCiMKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgR0eXBlGgFEIAEoAQolChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIEdHlwZRoBRSABKAEwAwoQEgVub2tleRoBRiABKAEwAgo0ChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIIbmVnYXRpdmUaAUcgASgBMAE4%2F%2F%2F%2F%2F%2F%2F%2F%2F%2F%2F%2FAQolChQxMjM0NTY3ODkwMTIzNDU2Nzg5MBIEZmluZRoBSCABKAEwAhACGAE%3D"
    /// "one" and "two", then "three", then "four" and "one" again, all at Example.
    static let part1 =
        "otpauth-migration://offline?data=CioKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgNvbmUaB0V4YW1wbGUgASgBMAIKKgoUMTIzNDU2Nzg5MDEyMzQ1Njc4OTASA3R3bxoHRXhhbXBsZSABKAEwAhACGAMoTQ%3D%3D"
    static let part2 =
        "otpauth-migration://offline?data=CiwKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgV0aHJlZRoHRXhhbXBsZSABKAEwAhACGAMgAShN"
    static let part3 =
        "otpauth-migration://offline?data=CisKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgRmb3VyGgdFeGFtcGxlIAEoATACCioKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgNvbmUaB0V4YW1wbGUgASgBMAIQAhgDIAIoTQ%3D%3D"
    /// The second of three, of another export.
    static let anotherExport =
        "otpauth-migration://offline?data=CiwKFDEyMzQ1Njc4OTAxMjM0NTY3ODkwEgVvdGhlchoHRXhhbXBsZSABKAEwAhACGAMgAShO"
}
