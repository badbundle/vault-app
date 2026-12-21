import CryptoKit
import Foundation

/// Copies of the encrypted vault file set aside, still encrypted, because a vault in it didn't open in full, or
/// didn't open at all and the user started again.
///
/// - **When a vault opens without some of its records** (`VaultUnreadableRecords`), the next save would write it back
///   without them. So before it opens, the whole file, exactly as it was read, is copied beside it, and the vault
///   only opens once the copy is flushed. If it can't be copied, the vault doesn't open.
/// - **When the user starts again** after a vault didn't open (`VaultEraser.erase(keepingTheVaultSetAside:)`), the
///   file is renamed into a copy instead of being deleted.
///
/// Each is named `vault-slots.set-aside-<hash>`, the hash being the start of the file's SHA-256, so the same file is
/// kept once however often it's opened. A copy is the encrypted file byte for byte: every slot in it is as sealed as
/// it was, its header says nothing about any vault (G33), and nothing in Vault ever decrypts it to disk. Only a later
/// version of Vault, or someone helping the user recover it, with the vault's password, could read what's in it.
///
/// They're kept until the user deletes them, or an erase, a killphrase that fires, or Delete All Data deletes every
/// copy (see `docs/security-model.md`). A copy holds every vault in the file, so it's deleted whichever vault the
/// killphrase was in.
struct EncryptedVaultSetAside: Sendable {
    /// The start of every copy's name.
    static let fileNamePrefix = "vault-slots.set-aside-"

    let directory: URL
    let fileSystem: any SlotFileSystem

    /// Copies the file's bytes aside, unless a copy of them is there already, and flushes the copy and the directory.
    /// Hold the file's lock.
    ///
    /// - Returns: The copy's location.
    @discardableResult
    func keep(_ bytes: Data) throws -> URL {
        let url = directory.appending(path: Self.fileName(for: bytes))
        if try fileSystem.fileSize(of: url) == bytes.count {
            return url
        }
        // A copy cut short by a crash is replaced.
        try fileSystem.removeItem(at: url)
        try fileSystem.createFile(at: url, contents: bytes, protection: .complete)
        try fileSystem.synchronizeFile(at: url)
        try fileSystem.synchronizeDirectory(at: directory)
        return url
    }

    /// Renames the encrypted vault file into a copy set aside, if it's there. Hold the file's lock.
    func moveTheVaultFileAside() throws {
        let url = directory.appending(path: EncryptedVaultFile.fileName)
        guard let bytes = try fileSystem.contents(of: url) else { return }
        let copy = directory.appending(path: Self.fileName(for: bytes))
        try fileSystem.moveItem(at: url, replacing: copy)
        try fileSystem.synchronizeDirectory(at: directory)
    }

    /// Every copy set aside.
    func copies() throws -> [URL] {
        try fileSystem.contentsOfDirectory(at: directory)
            .filter { $0.lastPathComponent.hasPrefix(Self.fileNamePrefix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Deletes every copy set aside.
    func removeAll() throws {
        for url in try copies() {
            try fileSystem.removeItem(at: url)
        }
        try? fileSystem.synchronizeDirectory(at: directory)
    }

    static func fileName(for bytes: Data) -> String {
        let hash = SHA256.hash(data: bytes).prefix(16).map { String(format: "%02x", $0) }.joined()
        return fileNamePrefix + hash
    }
}

/// The copies of the encrypted vault file set aside, as the Backups page lists them and deletes them.
public struct SetAsideEncryptedVaults: VaultStoreArchiving {
    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func archives() -> [VaultStoreArchive] {
        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey]
        let copies = (try? EncryptedVaultSetAside(directory: directory, fileSystem: LiveSlotFileSystem()).copies())
            ?? []
        return copies.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return VaultStoreArchive(
                url: url,
                date: values?.creationDate ?? values?.contentModificationDate ?? .distantPast,
            )
        }
        .sorted { $0.date < $1.date }
    }

    public func deleteAll() throws {
        try EncryptedVaultSetAside(directory: directory, fileSystem: LiveSlotFileSystem()).removeAll()
    }
}

/// Every vault set aside: the plain stores that didn't open, and the encrypted copies.
public struct AllVaultStoreArchives: VaultStoreArchiving {
    private let parts: [any VaultStoreArchiving]

    public init(_ parts: [any VaultStoreArchiving]) {
        self.parts = parts
    }

    public func archives() -> [VaultStoreArchive] {
        parts.flatMap { $0.archives() }.sorted { $0.date < $1.date }
    }

    public func deleteAll() throws {
        for part in parts {
            try part.deleteAll()
        }
    }
}
