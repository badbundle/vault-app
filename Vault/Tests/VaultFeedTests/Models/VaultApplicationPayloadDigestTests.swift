import CryptoEngine
import Foundation
import FoundationExtensions
import Testing
import VaultCore
@testable import VaultFeed

/// Auto-backup compares this digest with the one of the last backup to decide whether there's anything to back up,
/// so it has to change with anything a backup holds.
struct VaultApplicationPayloadDigestTests {
    @Test
    func digest_ofTheSameContent_isTheSame() throws {
        let tagIDs = (0 ..< 20).map { _ in Identifier<VaultItemTag>(id: UUID()) }
        let item = uniqueVaultItem(tags: Set(tagIDs))
        var sameItem = item
        // The same tags, in a set built another way, so very likely in another order.
        sameItem.metadata.tags = Set(tagIDs.reversed())
        var other = payload(items: [sameItem])
        other.userDescription = "Not part of the content"

        #expect(try digest(payload(items: [item])) == digest(other))
    }

    @Test
    func digest_whenAHOTPCounterAdvances_changes() throws {
        var code = anyOTPAuthCode(type: .hotp(counter: 5))
        let item = uniqueVaultItem(item: .otpCode(code))
        var advanced = item
        code.type = .hotp(counter: 6)
        advanced.item = .otpCode(code)

        #expect(try digest(payload(items: [item])) != digest(payload(items: [advanced])))
    }

    @Test
    func digest_whenAnItemMoves_changes() throws {
        let item = uniqueVaultItem(relativeOrder: 1)
        var moved = item
        moved.metadata.relativeOrder = 2

        #expect(try digest(payload(items: [item])) != digest(payload(items: [moved])))
    }

    @Test
    func digest_whenAnItemsColourChanges_changes() throws {
        let item = uniqueVaultItem()
        var recoloured = item
        recoloured.metadata.color = VaultItemColor(red: 0.1, green: 0.2, blue: 0.3)

        #expect(try digest(payload(items: [item])) != digest(payload(items: [recoloured])))
    }

    /// As when an encrypted item moves to a stronger key derivation (VAULT-128), which leaves its dates as they were.
    @Test
    func digest_whenAnItemIsEncryptedAgain_changes() throws {
        let item = uniqueVaultItem(item: .encryptedItem(anyEncryptedItem()))
        var reencrypted = item
        reencrypted.item = .encryptedItem(anyEncryptedItem())

        #expect(try digest(payload(items: [item])) != digest(payload(items: [reencrypted])))
    }

    @Test
    func digest_whenATagsColourChanges_changes() throws {
        let tag = anyVaultItemTag()
        var recoloured = tag
        recoloured.color = VaultItemColor(red: 0.1, green: 0.2, blue: 0.3)

        #expect(try digest(payload(tags: [tag])) != digest(payload(tags: [recoloured])))
    }

    /// As when a restore adds the keys of the backup it restores.
    @Test
    func digest_whenAKillphraseKeyIsAdded_changes() throws {
        var withKey = payload()
        withKey.killphraseKeys = [.random()]

        #expect(try digest(payload()) != digest(withKey))
    }

    @Test
    func digest_whenASearchPassphraseKeyIsAdded_changes() throws {
        var withKey = payload()
        withKey.searchPassphraseKeys = [.random()]

        #expect(try digest(payload()) != digest(withKey))
    }

    // MARK: - Helpers

    private func payload(items: [VaultItem] = [], tags: [VaultItemTag] = []) -> VaultApplicationPayload {
        VaultApplicationPayload(userDescription: "", items: items, tags: tags)
    }

    private func digest(_ payload: VaultApplicationPayload) throws -> Digest<VaultApplicationPayload>.SHA256 {
        try Digest<VaultApplicationPayload>.SHA256.makeHash(payload)
    }
}
