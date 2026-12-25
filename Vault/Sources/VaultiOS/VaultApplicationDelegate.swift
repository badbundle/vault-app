import UIKit

/// Searches and notes can be as sensitive as password fields. Use the system keyboard throughout the app.
public final class VaultApplicationDelegate: NSObject, UIApplicationDelegate {
    public func application(
        _: UIApplication,
        shouldAllowExtensionPointIdentifier identifier: UIApplication.ExtensionPointIdentifier,
    ) -> Bool {
        identifier != .keyboard
    }
}
