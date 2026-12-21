import Foundation

/// How an encrypted vault's records are encoded in its slot: as JSON, which the slot file compresses with LZFSE.
///
/// ```
/// { "items": [VaultItemRecord], "tags": [VaultTagRecord], "vault": VaultMetadata }
/// ```
///
/// - **Version 1** has no keyrings in `vault`.
/// - **Version 2** adds `vault.keyrings`, the vault's own killphrase and search passphrase keys
///   (`VaultPhraseKeyrings`). A version 1 payload reads with none. An app that only knew version 1 would drop them the
///   next time it saved, and every phrase they check would stop working, so it refuses version 2 instead.
///
/// - **Keys** are the records' property names.
/// - **Dates** are `Date`'s own encoding, seconds since 2001, which reads back exactly. Milliseconds since 1970 would
///   round about half of all dates, and a vault read back would no longer equal the one saved.
/// - **Data** is base64.
///
/// **Versions.** The slot's body records the payload version (`VaultSlotPayload.version`). A later version may add
/// fields, and must read every earlier one. This version refuses anything newer than itself, rather than dropping
/// what it doesn't understand the next time it saves.
enum EncryptedVaultPayload {
    static let currentVersion: UInt32 = 2

    static func encode(_ state: VaultRecordState) throws -> VaultSlotPayload {
        let contents = Contents(items: state.items, tags: state.tags, vault: state.vault)
        return try VaultSlotPayload(version: currentVersion, data: encoder.encode(contents))
    }

    /// Opens and decodes the payload of a slot opened in `file`, then wipes the JSON it decoded.
    ///
    /// - Throws: As `VaultSlotFile.openPayload(of:)` and `decode(_:)` do.
    static func decode(slot: VaultSlotFile.OpenedSlot, in file: VaultSlotFile) throws -> VaultRecordState {
        var payload = try file.openPayload(of: slot)
        defer { SlotRandom.wipe(&payload.data) }
        return try decode(payload)
    }

    /// - Throws: `EncryptedVaultStoreError.unsupportedPayloadVersion(_:)` for a version this app doesn't know, or a
    ///   decoding error.
    static func decode(_ payload: VaultSlotPayload) throws -> VaultRecordState {
        guard (1 ... currentVersion).contains(payload.version) else {
            throw EncryptedVaultStoreError.unsupportedPayloadVersion(payload.version)
        }
        let contents = try decoder.decode(Contents.self, from: payload.data)
        return VaultRecordState(items: contents.items, tags: contents.tags, vault: contents.vault)
    }

    /// A vault as it decoded, and how many of its records didn't.
    struct Salvaged: Sendable {
        var state: VaultRecordState
        var unreadable: VaultUnreadableRecords
    }

    /// Opens and decodes the payload of a slot opened in `file`, leaving out the items and tags that don't decode
    /// (`decodeSalvaging(_:)`), then wipes the JSON it decoded.
    static func decodeSalvaging(slot: VaultSlotFile.OpenedSlot, in file: VaultSlotFile) throws -> Salvaged {
        var payload = try file.openPayload(of: slot)
        defer { SlotRandom.wipe(&payload.data) }
        return try decodeSalvaging(payload)
    }

    /// As `decode(_:)`, but an item or a tag that doesn't decode is left out and counted, rather than stopping the
    /// whole vault opening.
    ///
    /// Everything else still has to decode: the JSON, the lists of items and tags, and the vault's own metadata, which
    /// holds its killphrase and search passphrase keys, its duress slots and its backup settings. Opening without
    /// them could stop the vault's killphrases firing, or lose its duress vaults the next time it saved, so the vault
    /// doesn't open then. A newer payload version is never salvaged either: this version would drop what that one
    /// added.
    ///
    /// - Throws: As `decode(_:)` does, when the vault can't open even without its damaged records.
    static func decodeSalvaging(_ payload: VaultSlotPayload) throws -> Salvaged {
        do {
            return try Salvaged(state: decode(payload), unreadable: .none)
        } catch let EncryptedVaultStoreError.unsupportedPayloadVersion(version) {
            throw EncryptedVaultStoreError.unsupportedPayloadVersion(version)
        } catch {
            let contents = try decoder.decode(SalvagedContents.self, from: payload.data)
            let items = contents.items.compactMap(\.value)
            let tags = contents.tags.compactMap(\.value)
            let unreadable = VaultUnreadableRecords(
                items: contents.items.count - items.count,
                tags: contents.tags.count - tags.count,
            )
            var vault = contents.vault
            if !unreadable.isEmpty {
                // Kept in the vault, so it still shows once a save has written it back without them. A vault that
                // opened part way before, and lost more records since, counts those as well.
                let earlier = vault.openedPartWay ?? .none
                vault.openedPartWay = VaultUnreadableRecords(
                    items: earlier.items + unreadable.items,
                    tags: earlier.tags + unreadable.tags,
                )
            }
            return Salvaged(state: VaultRecordState(items: items, tags: tags, vault: vault), unreadable: unreadable)
        }
    }

    /// The contents, with each item and tag decoded on its own.
    private struct SalvagedContents: Decodable {
        var items: [Salvageable<VaultItemRecord>]
        var tags: [Salvageable<VaultTagRecord>]
        var vault: VaultMetadata

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Contents.CodingKeys.self)
            items = try container.decode([Salvageable<VaultItemRecord>].self, forKey: .items)
            tags = try container.decode([Salvageable<VaultTagRecord>].self, forKey: .tags)
            vault = try container.decodeIfPresent(VaultMetadata.self, forKey: .vault) ?? VaultMetadata()
        }
    }

    /// A record, or `nil` if it didn't decode.
    private struct Salvageable<Record: Decodable>: Decodable {
        var value: Record?

        init(from decoder: any Decoder) throws {
            value = try? Record(from: decoder)
        }
    }

    private struct Contents: Codable {
        enum CodingKeys: String, CodingKey {
            case items, tags, vault
        }

        var items: [VaultItemRecord]
        var tags: [VaultTagRecord]
        var vault: VaultMetadata

        init(items: [VaultItemRecord], tags: [VaultTagRecord], vault: VaultMetadata) {
            self.items = items
            self.tags = tags
            self.vault = vault
        }

        /// A missing `vault` reads as no metadata: fields added later read as their defaults when they're missing.
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            items = try container.decode([VaultItemRecord].self, forKey: .items)
            tags = try container.decode([VaultTagRecord].self, forKey: .tags)
            vault = try container.decodeIfPresent(VaultMetadata.self, forKey: .vault) ?? VaultMetadata()
        }
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .deferredToDate
        encoder.dataEncodingStrategy = .base64
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        decoder.dataDecodingStrategy = .base64
        return decoder
    }
}
