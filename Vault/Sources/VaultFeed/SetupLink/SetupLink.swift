import Foundation
import VaultCore

/// A site's `otpauth://` link for setting up a code, opened in Vault from a browser or another app.
///
/// Any web page can offer one, so a link is only ever used to fill in a new code for the user to check and save. It
/// holds the code's secret, so it's never logged or stored, and only the code read from it is kept, in memory, until
/// it's shown (`ExternalRequestInbox`).
public enum SetupLink: Equatable, Sendable {
    case code(OTPAuthCode)
    /// A setup link that Vault can't use: it's malformed, too long, or has no key.
    case unusable

    /// The URL scheme that both apps register, in their `Info.plist`.
    public static let scheme = "otpauth"
    /// The longest link that's read: about as much as the largest QR code holds.
    public static let maximumLength = 4096

    /// Reads a link, checking it as a scanned code is checked (G77). `nil` if it isn't a setup link at all.
    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return nil }
        guard url.absoluteString.utf8.count <= Self.maximumLength,
              case let .endScanning(.dataRetrieved(.code(code))) = OTPCodeScanningHandler()
              .decode(data: url.absoluteString),
              code.data.secret.data.isNotEmpty
        else {
            self = .unusable
            return
        }
        self = .code(code)
    }
}

// MARK: - Wording

extension SetupLink {
    /// Shown when a link can't be used.
    public static let unusableTitle = "Can't Use This Link"
    public static let unusableMessage =
        "The setup link isn't a code that Vault can use. Scan the site's QR code or enter its key instead."
}
