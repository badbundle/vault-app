import Foundation

/// How many of a vault's records couldn't be read when it was opened, so it opened without them.
///
/// The vault as it was is kept, still encrypted, in a copy set aside (`EncryptedVaultSetAside`), because the next
/// save writes the vault back without them.
public struct VaultUnreadableRecords: Codable, Equatable, Sendable {
    /// The items that couldn't be read.
    public var items: Int
    /// The tags that couldn't be read.
    public var tags: Int

    public init(items: Int, tags: Int) {
        self.items = items
        self.tags = tags
    }

    /// What the feed says while the vault is open without them: how many couldn't be read, that the vault as it was
    /// is kept, and how to get them back.
    public var summary: String {
        let counts = [(items, "item", "items"), (tags, "tag", "tags")]
            .filter { $0.0 > 0 }
            .map { count, one, many in "\(count) \(count == 1 ? one : many)" }
        let what = counts.isEmpty ? "Nothing" : counts.joined(separator: " and ")
        return "\(what) in this vault couldn't be read. Vault set a copy of the vault as it was aside, still encrypted, and changes or deletes nothing in it until you allow it. To restore what's missing from a backup, allow changes first."
    }

    /// None: every record was read.
    public static let none = VaultUnreadableRecords(items: 0, tags: 0)

    public var isEmpty: Bool {
        items == 0 && tags == 0
    }
}

/// Says how many of the open vault's records couldn't be read when it opened, and hears when the user allows changes
/// to it.
public protocol VaultStoreDamageReporting: Sendable {
    /// The records the open vault opened without, or `nil` if it opened in full, or no vault is open.
    var unreadableRecords: VaultUnreadableRecords? { get async }
    /// Allows the changes to the open vault that remove the copies set aside, once the user has confirmed it.
    func allowRemovingTheCopySetAside() async
}
