import Foundation

/// Configuration data for the iCloud Drive provider.
struct iCloudDriveProviderConfiguration: Codable, Equatable {
    /// Security-scoped bookmark data for the selected folder.
    var folderBookmark: Data?

    /// Display name of the selected folder for UI.
    var folderDisplayName: String?
}

/// Backup storage provider for iCloud Drive.
///
/// Uses a user-selected folder in iCloud Drive via document picker.
/// Stores a security-scoped bookmark for persistent access.
///
/// This is an actor to ensure thread-safe access to the mutable configuration state.
public actor iCloudDriveProvider: BackupStorageProvider {
    public static let providerID = "icloud-drive"

    public nonisolated let id: String = iCloudDriveProvider.providerID
    public nonisolated let displayName: String = "Files"
    public nonisolated let iconSystemName: String = "folder"

    private let fileManager: FileManager
    private var config: iCloudDriveProviderConfiguration

    /// The display name of the currently selected folder.
    public var folderDisplayName: String? {
        config.folderDisplayName
    }

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        config = iCloudDriveProviderConfiguration()
    }

    public var isConfigured: Bool {
        config.folderBookmark != nil
    }

    public var configurationSummary: String? {
        config.folderDisplayName
    }

    public var isAvailable: Bool {
        get async {
            // If we have a configured folder, try to access it to verify availability
            if config.folderBookmark != nil {
                do {
                    let url = try accessFolder()
                    url.stopAccessingSecurityScopedResource()
                    return true
                } catch {
                    return false
                }
            }
            // If not configured, we're available if user can select a folder
            return true
        }
    }

    public var configurationData: Data? {
        try? JSONEncoder().encode(config)
    }

    public func restoreConfiguration(from data: Data) throws {
        config = try JSONDecoder().decode(iCloudDriveProviderConfiguration.self, from: data)
    }

    public func clearConfiguration() {
        config = iCloudDriveProviderConfiguration()
    }

    /// Configure the provider with a folder URL selected by the user.
    ///
    /// This should be called from the UI layer after the user selects a folder
    /// via UIDocumentPickerViewController.
    ///
    /// - Parameter folderURL: The URL of the selected folder.
    public func configure(with folderURL: URL) throws {
        let isAccessing = folderURL.startAccessingSecurityScopedResource()
        defer {
            if isAccessing {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }
        // iOS's document picker gives a security-scoped URL. The Mac's Open panel gives one the app can already use,
        // for which there's nothing to start.
        #if !os(macOS)
        guard isAccessing else {
            throw AutoBackupError.accessDenied
        }
        #endif

        let bookmark = try folderURL.bookmarkData(
            options: Self.bookmarkCreationOptions,
            includingResourceValuesForKeys: nil,
            relativeTo: nil,
        )

        config.folderBookmark = bookmark
        config.folderDisplayName = folderURL.lastPathComponent
    }

    /// Writes the backup to a hidden temp file first, then moves it into place, which fails rather than replace a
    /// file that's there: that could be another vault's backup (MANIFESTO C10). A file only in iCloud for now counts
    /// as there.
    @discardableResult
    public func write(data: Data, filename: String) async throws -> Data {
        let destination = try JSONEncoder().encode(config)
        let folderURL = try accessFolder()
        defer { folderURL.stopAccessingSecurityScopedResource() }

        let fileURL = folderURL.appendingPathComponent(filename)
        guard !contains(filename, in: folderURL) else { throw AutoBackupError.backupFileExists }
        let temporaryURL = folderURL.appendingPathComponent(".\(filename).\(UUID().uuidString).tmp")

        do {
            try data.write(to: temporaryURL)
            try fileManager.moveItem(at: temporaryURL, to: fileURL)
        } catch {
            try? fileManager.removeItem(at: temporaryURL)
            if fileManager.fileExists(atPath: fileURL.path) {
                throw AutoBackupError.backupFileExists
            }
            throw AutoBackupError.writeFailed(reason: error.localizedDescription)
        }
        return destination
    }

    public func listBackups() async throws -> [BackupFileInfo] {
        let folderURL = try accessFolder()
        defer { folderURL.stopAccessingSecurityScopedResource() }

        let contents = try fileManager.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles],
        )

        return try contents
            .filter { $0.lastPathComponent.hasPrefix("vault-auto-backup-") }
            .filter { $0.pathExtension.lowercased() == "pdf" }
            .map { url -> BackupFileInfo in
                let attributes = try url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
                return BackupFileInfo(
                    filename: url.lastPathComponent,
                    createdDate: attributes.creationDate ?? Date.distantPast,
                    size: Int64(attributes.fileSize ?? 0),
                )
            }
            .sorted { $0.createdDate > $1.createdDate }
    }

    public func containsBackup(filename: String) async throws -> Bool {
        let folderURL = try accessFolder()
        defer { folderURL.stopAccessingSecurityScopedResource() }
        return contains(filename, in: folderURL)
    }

    /// Whether the file is in the folder, or only in iCloud for now: then there's a hidden placeholder for it,
    /// `.<name>.icloud`, until it's downloaded again.
    private func contains(_ filename: String, in folderURL: URL) -> Bool {
        fileManager.fileExists(atPath: folderURL.appendingPathComponent(filename).path)
            || fileManager.fileExists(atPath: folderURL.appendingPathComponent(".\(filename).icloud").path)
    }

    public func delete(filename: String) async throws {
        let folderURL = try accessFolder()
        defer { folderURL.stopAccessingSecurityScopedResource() }

        let fileURL = folderURL.appendingPathComponent(filename)

        do {
            try fileManager.removeItem(at: fileURL)
        } catch {
            throw AutoBackupError.cleanupFailed(reason: error.localizedDescription)
        }
    }

    public func delete(filename: String, writtenWith configuration: Data) async throws {
        let destination = try JSONDecoder().decode(iCloudDriveProviderConfiguration.self, from: configuration)
        let folderURL = try accessFolder(destination)
        defer { folderURL.stopAccessingSecurityScopedResource() }

        do {
            try fileManager.removeItem(at: folderURL.appendingPathComponent(filename))
        } catch {
            throw AutoBackupError.cleanupFailed(reason: error.localizedDescription)
        }
    }

    // MARK: - Private

    /// - Parameter destination: The destination to reach, if not the one it's set up with.
    private func accessFolder(_ destination: iCloudDriveProviderConfiguration? = nil) throws -> URL {
        guard let bookmark = (destination ?? config).folderBookmark else {
            throw AutoBackupError.providerNotConfigured
        }

        var isStale = false
        let url: URL

        do {
            url = try URL(
                resolvingBookmarkData: bookmark,
                options: Self.bookmarkResolutionOptions,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale,
            )
        } catch {
            throw AutoBackupError.accessDenied
        }

        if isStale {
            // Bookmark is stale, need to reconfigure
            if destination == nil {
                config.folderBookmark = nil
            }
            throw AutoBackupError.accessDenied
        }

        guard url.startAccessingSecurityScopedResource() else {
            throw AutoBackupError.accessDenied
        }

        return url
    }
}

extension iCloudDriveProvider {
    /// How the folder's bookmark is made. A sandboxed Mac app only gets back into a folder the user chose, after it
    /// relaunches, through a security-scoped bookmark, which its app-scope bookmarks entitlement allows
    /// (docs/mac-app.md, "App Sandbox").
    static var bookmarkCreationOptions: URL.BookmarkCreationOptions {
        #if os(macOS)
        .withSecurityScope
        #else
        .minimalBookmark
        #endif
    }

    /// How the folder's bookmark is read, to match how it was made.
    static var bookmarkResolutionOptions: URL.BookmarkResolutionOptions {
        #if os(macOS)
        .withSecurityScope
        #else
        []
        #endif
    }
}
