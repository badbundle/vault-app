import Foundation
import Testing
@testable import TestHelpers

struct LeakTrackingTests {
    @Test
    func cleanDeallocation_recordsNoIssue() throws {
        withLeakTracking {
            _ = trackForMemoryLeaks(Probe())
        }
    }

    @Test
    func retainedInstance_recordsIssue() {
        let probe = Probe()
        withKnownIssue {
            withLeakTracking {
                _ = trackForMemoryLeaks(probe)
            }
        }
        _ = probe
    }

    @Test
    func trackWithoutScope_recordsIssue() {
        withKnownIssue {
            _ = trackForMemoryLeaks(Probe())
        }
    }

    @Test
    @MainActor
    func mainActor_cleanDeallocation_recordsNoIssue() throws {
        withLeakTracking {
            _ = trackForMemoryLeaks(Probe())
        }
    }

    @Test
    @MainActor
    func mainActor_async_cleanDeallocation_recordsNoIssue() throws {
        withLeakTracking {
            _ = trackForMemoryLeaks(Probe())
        }
    }
}

// MARK: - Helpers

extension LeakTrackingTests {
    fileprivate final class Probe {}
}
