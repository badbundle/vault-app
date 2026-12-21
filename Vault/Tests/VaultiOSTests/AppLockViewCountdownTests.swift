import Foundation
import SwiftUI
import Synchronization
import TestHelpers
import Testing
import UIKit
import VaultFeed
@testable import VaultiOS

/// The lock screen while the password has to wait, after wrong passwords: the field and Unlock come back once the
/// wait's over, by the app lock's clock.
@MainActor
struct AppLockViewCountdownTests {
    @Test
    func passwordWait_endsWhenTheClockPassesIt() async throws {
        let clock = TestClock()
        let view = AppLockView(
            state: .init(
                step: .password,
                failure: .wrongPassword,
                passwordRetryAt: clock.now.advanced(by: .seconds(60)),
            ),
            unlock: {},
            clock: clock,
        )
        let field = try host(view)
        #expect(!field.isEnabled)

        try await clock.advanceAndWaitForTheLockScreen(by: .seconds(59))
        #expect(!field.isEnabled, "A second is still to wait")

        try await clock.advanceAndWaitForTheLockScreen(by: .seconds(1))
        try await Self.waitUntil { field.isEnabled }
    }
}

// MARK: - Helpers

extension AppLockViewCountdownTests {
    /// Time that moves only when the test says so.
    ///
    /// The lock screen looks at the clock on a tick of real time, once a second, which can come late while other tests
    /// hold the main thread. So this counts its looks, and a test waits until it has seen the time moved on before
    /// checking what it shows, rather than for an amount of time.
    final class TestClock: AppLockClock {
        private let state = Mutex((now: ContinuousClock.now, reads: 0))

        var now: ContinuousClock.Instant {
            state.withLock { state in
                state.reads += 1
                return state.now
            }
        }

        private var reads: Int {
            state.withLock { $0.reads }
        }

        /// Moves the time on, then waits until every part of the lock screen that counts down has looked at the clock
        /// since. Each looks once a second, on ticks of its own, so after two looks at different ticks, both have.
        @MainActor
        func advanceAndWaitForTheLockScreen(by duration: Duration) async throws {
            let readsBefore = state.withLock { state in
                state.now = state.now.advanced(by: duration)
                return state.reads
            }
            try await AppLockViewCountdownTests.waitUntil { reads > readsBefore }
            let firstLook = reads
            try await AppLockViewCountdownTests.waitUntil { reads > firstLook }
        }
    }

    /// Hosts the lock screen in a window and returns its password field. The test runner has no scene to put one in,
    /// so this uses the window initializer that doesn't take a scene, deprecated as it is.
    @diagnose(DeprecatedDeclaration, as: ignored)
    private func host(_ view: AppLockView) throws -> UITextField {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let controller = UIHostingController(rootView: view)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        Self.windows.append(window)
        return try #require(textFields(in: controller.view).first)
    }

    /// Windows kept up for the rest of the run, as taking one down while SwiftUI is still updating it can crash.
    private static var windows = [UIWindow]()

    private func textFields(in view: UIView) -> [UITextField] {
        let own = (view as? UITextField).map { [$0] } ?? []
        return own + view.subviews.flatMap(textFields(in:))
    }

    /// Waits for SwiftUI to catch up: long enough for a main thread that other tests keep busy.
    private static func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(60)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                Issue.record("Timed out waiting")
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
