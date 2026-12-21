import Foundation
import Testing
@testable import VaultFeed

/// Damage done to a file's bytes at a chosen place, so a test makes each damaged state in
/// `docs/vault-storage-states.md` the same way every run.
enum FileDamage: Equatable, Sendable, CustomTestStringConvertible {
    /// The file is there, with nothing in it.
    case emptied
    /// Cut short to its first `length` bytes, as a write that stopped part way leaves a file on a file system that
    /// doesn't rename atomically.
    case truncated(toLength: Int)
    /// The byte at `offset` XORed with `mask`: one bit flipped, by default, as storage that's failing does.
    case flipped(atOffset: Int, mask: UInt8 = 0x01)
    /// `bytes` written over the file from `offset`, extending it if they run past its end.
    case overwritten(atOffset: Int, with: Data)
    /// `bytes` added to the end.
    case appended(Data)

    /// The bytes after the damage.
    func applied(to data: Data) -> Data {
        var bytes = Data(data)
        switch self {
        case .emptied:
            return Data()
        case let .truncated(length):
            return Data(bytes.prefix(length))
        case let .flipped(offset, mask):
            bytes[offset] ^= mask
        case let .overwritten(offset, replacement):
            let end = offset + replacement.count
            if end > bytes.count {
                bytes.append(Data(count: end - bytes.count))
            }
            bytes.replaceSubrange(offset ..< end, with: replacement)
        case let .appended(extra):
            bytes.append(extra)
        }
        return bytes
    }

    /// Damages the file on disk at `url`, keeping its other attributes.
    func apply(toFileAt url: URL) throws {
        let data = try Data(contentsOf: url)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: applied(to: data))
        try handle.synchronize()
    }

    var testDescription: String {
        switch self {
        case .emptied: "emptied"
        case let .truncated(length): "truncated to \(length) bytes"
        case let .flipped(offset, mask): "byte \(offset) XOR \(mask)"
        case let .overwritten(offset, bytes): "\(bytes.count) bytes overwritten at \(offset)"
        case let .appended(bytes): "\(bytes.count) bytes appended"
        }
    }
}

/// A part of the encrypted vault file (`VaultSlotFile`), to damage at a chosen offset.
enum SlotFileRegion: Equatable, Sendable, CustomTestStringConvertible {
    case magic
    case version
    case slotCount
    case slotSize
    case kdfID
    case argon2Memory
    case argon2Passes
    case argon2Lanes
    /// The five zero bytes after the lanes.
    case zeroGap
    case salt
    /// The 64 reserved bytes at the end of the header.
    case reserved
    /// The 32-byte nonce at the start of a slot.
    case slotNonce(Int)
    /// The 84-byte key box after the nonce.
    case keyBox(Int)
    /// The first byte of the sealed body.
    case bodyStart(Int)
    /// The middle of the sealed body.
    case bodyMiddle(Int)
    /// The last byte of the slot.
    case slotEnd(Int)

    static let headerFields: [SlotFileRegion] = [
        .magic, .version, .slotCount, .slotSize, .kdfID, .argon2Memory, .argon2Passes, .argon2Lanes, .zeroGap,
        .salt, .reserved,
    ]

    /// Where the region starts in `file`.
    func offset(in file: VaultSlotFile) -> Int {
        switch self {
        case .magic: 0
        case .version: 8
        case .slotCount: 10
        case .slotSize: 12
        case .kdfID: 16
        case .argon2Memory: 18
        case .argon2Passes: 22
        case .argon2Lanes: 26
        case .zeroGap: 27
        case .salt: 32
        case .reserved: 64
        case let .slotNonce(index): file.slotRange(index).lowerBound
        case let .keyBox(index): file.slotRange(index).lowerBound + VaultSlotFile.slotNonceLength
        case let .bodyStart(index): file.slotRange(index).lowerBound + VaultSlotFile.bodyOffset
        case let .bodyMiddle(index): file.slotRange(index).lowerBound + file.header.slotSize / 2
        case let .slotEnd(index): file.slotRange(index).upperBound - 1
        }
    }

    /// The region's byte flipped, in its lowest bit. For the version that's 0, which no version writes, and reading
    /// the vault file puts back; for the slot count, the KDF id, the zero gap and the reserved bytes, a value the
    /// format never writes.
    func flipped(in file: VaultSlotFile) -> FileDamage {
        switch self {
        case .version, .slotCount, .kdfID:
            // The low byte of a big-endian field.
            .flipped(atOffset: offset(in: file) + 1)
        case .argon2Memory, .argon2Passes:
            // The low byte, so the value stays in range and the header parses: only the key it derives changes. One
            // pass becomes three, rather than none.
            .flipped(atOffset: offset(in: file) + 3, mask: 0x02)
        case .argon2Lanes:
            // One lane becomes three: in range, and with enough memory for them.
            .flipped(atOffset: offset(in: file), mask: 0x02)
        case .slotSize:
            // 1 MiB becomes 3 MiB: not a power of two.
            .flipped(atOffset: offset(in: file) + 1, mask: 0x20)
        default:
            .flipped(atOffset: offset(in: file))
        }
    }

    var testDescription: String {
        switch self {
        case .magic: "magic"
        case .version: "version"
        case .slotCount: "slot count"
        case .slotSize: "slot size"
        case .kdfID: "KDF id"
        case .argon2Memory: "Argon2 memory"
        case .argon2Passes: "Argon2 passes"
        case .argon2Lanes: "Argon2 lanes"
        case .zeroGap: "zero gap"
        case .salt: "salt"
        case .reserved: "reserved bytes"
        case let .slotNonce(index): "slot \(index)'s nonce"
        case let .keyBox(index): "slot \(index)'s key box"
        case let .bodyStart(index): "the start of slot \(index)'s body"
        case let .bodyMiddle(index): "the middle of slot \(index)'s body"
        case let .slotEnd(index): "the end of slot \(index)"
        }
    }
}
