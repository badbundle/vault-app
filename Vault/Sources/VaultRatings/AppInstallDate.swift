import Foundation

/// When the app was installed.
public enum AppInstallDate {
    /// Reads when iOS made `directory`, one of those it gives an app as it installs it, and keeps as the app updates.
    ///
    /// The system wrote this date, so reading it leaves nothing on the device that wasn't there already. It starts
    /// again if the app is deleted and installed again.
    ///
    /// - Returns: `nil` if it can't be read.
    public static func read(from directory: URL = .documentsDirectory) -> Date? {
        try? directory.resourceValues(forKeys: [.creationDateKey]).creationDate
    }
}
