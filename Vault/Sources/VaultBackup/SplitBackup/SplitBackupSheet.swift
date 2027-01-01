import CryptoKit
import Foundation
import VaultCore

/// One of the three sheets of a set (`SplitBackup`), as it's held in the QR code printed on it.
public struct SplitBackupSheet: Equatable, Hashable, Sendable {
    public enum Number: UInt8, CaseIterable, Comparable, Sendable {
        case one = 1
        case two = 2
        case three = 3

        public static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// Random, and the same on all three sheets. It isn't made from the password, a backup or the vault, so it can't be
    /// matched to any of them.
    let setID: Data
    public let number: Number
    let firstHalf: Data
    let secondHalf: Data
    let box: Data

    /// Whether both are from one set, so two of them can open it.
    public func isFromTheSameSet(as other: Self) -> Bool {
        setID == other.setID
    }

    /// A short code for the set, such as `7KQ-M2X`, printed on all three so they can be matched by eye: the ID's first
    /// 30 bits in Crockford's base 32, as a backup seal's code is. It's six characters and not eight, so it isn't
    /// mistaken for one.
    public var setCode: String {
        let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        let bits = setID.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let characters = (0 ..< 6).map { alphabet[Int((bits >> UInt32(27 - $0 * 5)) & 31)] }
        return String(characters[0 ..< 3]) + "-" + String(characters[3 ..< 6])
    }
}

extension SplitBackupSheet: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The halves must never end up in a log, a crash report or a test's failure message.
    public var description: String {
        "SplitBackupSheet(number: \(number.rawValue), <redacted>)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["number": number.rawValue], displayStyle: .struct)
    }
}

// MARK: - The QR code

extension SplitBackupSheet {
    static let version: UInt8 = 1
    static let setIDLength = 16

    public enum CodeError: Error, Equatable {
        /// It isn't a sheet's code at all.
        case notASheet
        /// It's one from a version of Vault newer than this one.
        case newerVersion
        /// It says it's a sheet's, but was misread or changed.
        case damaged
    }

    /// Starts every sheet's code, so someone who scans one with the camera can tell what it is.
    private static let prefix = "VAULT-SPLIT-BACKUP:"
    private static let checksumLength = 4
    private static let bytesLength =
        1 + setIDLength + 1 + 2 * SplitBackup.secretLength + SplitBackup.boxLength + checksumLength

    /// The text of the sheet's QR code: a name for it, then these bytes in base 32 (RFC 4648) without padding. They're
    /// the version, the set's ID, the sheet's number, its two halves, the box, and the first 4 bytes of the SHA-256 of
    /// all of that.
    ///
    /// It's all capitals and digits, which QR codes hold in less room than other text.
    public var code: String {
        var bytes = Data([Self.version]) + setID + [number.rawValue] + firstHalf + secondHalf + box
        bytes += Self.checksum(of: bytes)
        return Self.prefix + bytes.base32EncodedString.trimmingCharacters(in: CharacterSet(charactersIn: "="))
    }

    /// Whether `text` is a sheet's code, whether or not it can be read.
    public static func isSheet(_ text: String) -> Bool {
        text.hasPrefix(prefix)
    }

    /// Reads a sheet's code. Anyone can make a QR code, so its length is checked before anything is decoded, and every
    /// field before it's used.
    public init(code: String) throws(CodeError) {
        guard Self.isSheet(code) else { throw .notASheet }
        let encoded = code.dropFirst(Self.prefix.count)
        // Room for a later version's, which can be longer, up to the most a QR code holds.
        guard encoded.utf8.count <= 4296 else { throw .damaged }
        guard let decoded = try? String(encoded).base32DecodedData, let version = decoded.first else {
            throw .damaged
        }
        guard version >= Self.version else { throw .damaged }
        guard version == Self.version else { throw .newerVersion }
        guard decoded.count == Self.bytesLength else { throw .damaged }
        let bytes = decoded.dropLast(Self.checksumLength)
        guard Self.checksum(of: bytes) == decoded.suffix(Self.checksumLength) else { throw .damaged }

        var remaining = bytes.dropFirst()
        func next(_ count: Int) -> Data {
            defer { remaining = remaining.dropFirst(count) }
            return Data(remaining.prefix(count))
        }
        let setID = next(Self.setIDLength)
        guard let number = next(1).first.flatMap(Number.init) else { throw .damaged }
        self.init(
            setID: setID,
            number: number,
            firstHalf: next(SplitBackup.secretLength),
            secondHalf: next(SplitBackup.secretLength),
            box: next(SplitBackup.boxLength),
        )
    }

    private static func checksum(of bytes: Data) -> Data {
        Data(SHA256.hash(data: bytes).prefix(checksumLength))
    }
}
