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
/// They're kept until an erase or Delete All Data deletes them, or a change deletes or replaces something they could
/// still hold (`VaultSetAsideCopies`, and see `docs/security-model.md`). A copy holds every vault in the file, so it's
/// deleted whichever vault the change was in.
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
        if try fileSystem.contents(of: url) == bytes {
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

/// Removes the copies of the vault file set aside (`EncryptedVaultSetAside`) before anything they could still hold is
/// deleted or replaced, so the device keeps no memory of it (MANIFESTO C6), and the device key kept for them with the
/// last one.
///
/// A change removes them before it's saved, and if they can't be removed, the change isn't made: a crash in between
/// leaves the change unmade. A killphrase only knows it matched once it has deleted, so it marks the removal first
/// (`vault-slots.removing-set-aside`), and the next launch finishes a removal it finds marked.
public struct VaultSetAsideCopies: Sendable {
    /// Marks a removal to finish.
    static let markerName = "vault-slots.removing-set-aside"

    private let setAside: EncryptedVaultSetAside
    private let deviceKeyStore: any VaultDeviceKeyStoring

    public init(directory: URL, deviceKeyStore: any VaultDeviceKeyStoring = VaultDeviceKeychainStore()) {
        self.init(directory: directory, fileSystem: LiveSlotFileSystem(), deviceKeyStore: deviceKeyStore)
    }

    init(directory: URL, fileSystem: any SlotFileSystem, deviceKeyStore: any VaultDeviceKeyStoring) {
        setAside = EncryptedVaultSetAside(directory: directory, fileSystem: fileSystem)
        self.deviceKeyStore = deviceKeyStore
    }

    private var marker: URL {
        setAside.directory.appending(path: Self.markerName)
    }

    /// Whether any copy is set aside. If that can't be read, they're taken to be there.
    public var exist: Bool {
        (try? setAside.copies().isEmpty) != true
    }

    /// Removes every copy, then the key kept for them.
    func removeAll() throws {
        // The key first, so a crash never leaves a key with no copy to open.
        try deviceKeyStore.removeSetAsideDeviceKey()
        try setAside.removeAll()
        try setAside.fileSystem.synchronizeDirectory(at: setAside.directory)
    }

    /// Marks a removal, for the next launch to finish if this one doesn't.
    func markRemoval() throws {
        try setAside.fileSystem.createFile(at: marker, contents: Data(), protection: .complete)
        try setAside.fileSystem.synchronizeDirectory(at: setAside.directory)
    }

    /// Removes the marker, once there's nothing left for it to finish.
    func unmarkRemoval() throws {
        try setAside.fileSystem.removeItem(at: marker)
        try setAside.fileSystem.synchronizeDirectory(at: setAside.directory)
    }

    /// Finishes a removal that was marked and stopped part way, if there is one. Launch recovery calls it.
    public func finishAMarkedRemoval() throws {
        guard try setAside.fileSystem.fileSize(of: marker) != nil else { return }
        try removeAll()
        try unmarkRemoval()
    }
}
