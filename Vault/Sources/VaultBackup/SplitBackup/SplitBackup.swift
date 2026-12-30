import CryptoKit
import Foundation
import FoundationExtensions

/// What a set of Split Backup sheets opens to: a backup password, and a note if the user wrote one.
///
/// Any two of the three sheets give this back (`SplitBackup.contents(of:_:)`). One alone gives nothing away.
public struct SplitBackupContents: Equatable, Hashable, Sendable {
    public var password: String
    public var note: String

    public init(password: String, note: String = "") {
        self.password = password
        self.note = note
    }
}

extension SplitBackupContents: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Neither may end up in a log, a crash report or a test's failure message.
    public var description: String {
        "SplitBackupContents(<redacted>)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: [:], displayStyle: .struct)
    }
}

/// Splits a backup password over three sheets, any two of which give it back.
///
/// The format is version 1, and is printed on paper, so it never changes: `SplitBackupTests` pins it with the vectors
/// published in `docs/split-backup.md`, which describes it in full, so two sheets can be opened without Vault.
///
/// - `S` is 32 random bytes, new for each set.
/// - The box is AES-256-GCM over the password and the note, padded to 512 bytes so its size says nothing about them.
///   Its key is HKDF-SHA256 of `S`. The version and the set's ID are authenticated with it.
/// - `S` is split afresh for each pair of sheets, as `S = a XOR b` with `a` random. Sheet 1 has `a12` and `a13`, sheet
///   2 has `b12` and `a23`, and sheet 3 has `b13` and `b23`. The two halves on any one sheet are random and don't
/// depend
///   on each other or on `S`, so they say nothing about it. All that's left to go on is the box, and reading that
///   without `S` means breaking AES-256.
///
/// Each sheet has the whole box, so any two are enough. All the encryption is CryptoKit's.
public enum SplitBackup {
    /// How many sheets are in a set.
    public static let sheetCount = 3
    /// How many of them it takes.
    public static let requiredSheetCount = 2
    /// The most bytes a password and a note can take together, in UTF-8.
    public static let maximumContentsLength = boxPlaintextLength - 4

    public enum SplitError: Error, Equatable {
        /// The password and the note are longer than a sheet has room for.
        case contentsTooLong
    }

    public enum OpenError: Error, Equatable {
        /// Both are the same sheet.
        case sameSheet
        /// The sheets are from two sets.
        case differentSets
        /// The box doesn't open, so what's on one of the sheets isn't what Vault printed.
        case damaged
    }

    /// Makes the three sheets of a new set.
    public static func split(_ contents: SplitBackupContents) throws -> [SplitBackupSheet] {
        try split(contents, randomness: .random())
    }

    /// Opens the box with any two sheets of a set, in either order.
    public static func contents(
        of first: SplitBackupSheet,
        _ second: SplitBackupSheet,
    ) throws(OpenError) -> SplitBackupContents {
        guard first.setID == second.setID else { throw .differentSets }
        guard first.number != second.number else { throw .sameSheet }
        guard first.box == second.box else { throw .damaged }
        let (low, high) = first.number < second.number ? (first, second) : (second, first)
        let secret: Data = switch (low.number, high.number) {
        case (.one, .two): low.firstHalf ^ high.firstHalf
        case (.one, .three): low.secondHalf ^ high.firstHalf
        default: low.secondHalf ^ high.secondHalf
        }
        do {
            let plaintext = try AES.GCM.open(
                AES.GCM.SealedBox(combined: low.box),
                using: boxKey(secret: secret, setID: low.setID),
                authenticating: authenticatedData(setID: low.setID),
            )
            return try unpad(plaintext)
        } catch {
            throw .damaged
        }
    }
}

// MARK: - Making a set

extension SplitBackup {
    /// Everything random in a set. Only a test has any that isn't `random()`.
    struct Randomness {
        var setID: Data
        var secret: Data
        /// One half of the secret for each pair of sheets. The other half is worked out from it.
        var a12: Data
        var a13: Data
        var a23: Data
        var nonce: Data

        /// New for each set, from the system's secure random number generator.
        static func random() -> Randomness {
            Randomness(
                setID: .random(count: SplitBackupSheet.setIDLength),
                secret: .random(count: secretLength),
                a12: .random(count: secretLength),
                a13: .random(count: secretLength),
                a23: .random(count: secretLength),
                nonce: .random(count: nonceLength),
            )
        }
    }

    static func split(_ contents: SplitBackupContents, randomness: Randomness) throws -> [SplitBackupSheet] {
        let plaintext = try pad(contents)
        let setID = randomness.setID
        let secret = randomness.secret
        let box = try AES.GCM.seal(
            plaintext,
            using: boxKey(secret: secret, setID: setID),
            nonce: AES.GCM.Nonce(data: randomness.nonce),
            authenticating: authenticatedData(setID: setID),
        )
        // The nonce, the encrypted bytes, then the tag, as CryptoKit combines them.
        let combined = Data(box.nonce) + box.ciphertext + box.tag
        func sheet(_ number: SplitBackupSheet.Number, _ first: Data, _ second: Data) -> SplitBackupSheet {
            SplitBackupSheet(setID: setID, number: number, firstHalf: first, secondHalf: second, box: combined)
        }
        return [
            sheet(.one, randomness.a12, randomness.a13),
            sheet(.two, secret ^ randomness.a12, randomness.a23),
            sheet(.three, secret ^ randomness.a13, secret ^ randomness.a23),
        ]
    }

    static let secretLength = 32
    static let boxPlaintextLength = 512
    static let nonceLength = 12
    static let boxLength = nonceLength + boxPlaintextLength + 16

    private static func boxKey(secret: Data, setID: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: secret),
            salt: setID,
            info: Data("vault.split-backup.v1".utf8),
            outputByteCount: 32,
        )
    }

    private static func authenticatedData(setID: Data) -> Data {
        Data([SplitBackupSheet.version]) + setID
    }
}

// MARK: - What's in the box

extension SplitBackup {
    /// The password then the note, each as a big-endian 16-bit length and its UTF-8, then zeros up to 512 bytes.
    private static func pad(_ contents: SplitBackupContents) throws(SplitError) -> Data {
        var plaintext = Data()
        for text in [contents.password, contents.note] {
            let bytes = Data(text.utf8)
            guard plaintext.count + 2 + bytes.count <= boxPlaintextLength else { throw .contentsTooLong }
            plaintext.append(UInt8(bytes.count >> 8))
            plaintext.append(UInt8(bytes.count & 0xFF))
            plaintext.append(bytes)
        }
        plaintext.append(Data(count: boxPlaintextLength - plaintext.count))
        return plaintext
    }

    private static func unpad(_ plaintext: Data) throws(OpenError) -> SplitBackupContents {
        var remaining = plaintext
        func next() throws(OpenError) -> String {
            guard remaining.count >= 2 else { throw .damaged }
            let length = Int(remaining.removeFirst()) << 8 | Int(remaining.removeFirst())
            // Exactly the bytes that went in: `String(data:encoding:)` would leave out a byte order mark at the start,
            // which gives a different key.
            guard length <= remaining.count, let text = String(validating: remaining.prefix(length), as: UTF8.self)
            else { throw .damaged }
            remaining = remaining.dropFirst(length)
            return text
        }
        let password = try next()
        let note = try next()
        return SplitBackupContents(password: password, note: note)
    }
}

extension Data {
    /// Each byte of one XORed with the same byte of the other. Both are the same length.
    fileprivate static func ^ (lhs: Data, rhs: Data) -> Data {
        precondition(lhs.count == rhs.count)
        return Data(zip(lhs, rhs).map { $0 ^ $1 })
    }
}
