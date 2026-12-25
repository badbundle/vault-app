import SwiftUI
import VaultiOS

@main
@MainActor
struct VaultApp: App {
    @UIApplicationDelegateAdaptor(VaultApplicationDelegate.self) private var appDelegate

    var body: some Scene {
        VaultMainScene()
    }
}
