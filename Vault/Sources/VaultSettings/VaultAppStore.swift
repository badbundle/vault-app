import Foundation

/// Vault on the App Store.
public enum VaultAppStore {
    /// Vault's App Store ID, the same for the iPhone, iPad and Mac app.
    public static let appID = "6738931366"

    /// Vault's App Store page, opened at Write a Review. On the Mac it opens in the App Store rather than a browser.
    public static let writeReviewURL: URL = {
        #if os(macOS)
        let scheme = "macappstore"
        #else
        let scheme = "https"
        #endif
        return URL(string: "\(scheme)://apps.apple.com/app/id\(appID)?action=write-review")!
    }()
}
