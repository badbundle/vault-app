import Foundation
import Testing
@testable import VaultSettings

/// `MacAppLaunchTests` tests what's found in the Mac app itself, which has the entitlements these tests' runner
/// doesn't.
struct MemoryProtectionTests {
    #if targetEnvironment(simulator)
    /// The simulator has none of what the kernel and the hardware do, whichever Mac it runs on, so none is listed.
    @Test
    func active_inTheSimulator_listsNothingOfTheKernelsOrHardwares() {
        let found = Set(MemoryProtection.active)

        #expect(found.isSubset(of: [.typedAllocation, .stackZeroInitialization]))
    }
    #endif

    /// `VaultApp/Hardening.xcconfig` turns on both or, in a build without it, neither. They're found in different ways,
    /// typed allocation from the compiler and zeroed stack memory by looking at some, so each checks the other.
    @Test
    func active_listsBothOfTheCompilersProtectionsOrNeither() {
        let found = MemoryProtection.active

        #expect(found.contains(.typedAllocation) == found.contains(.stackZeroInitialization))
    }

    /// Looking again finds the same: none of it is down to what happened to be in memory.
    @Test
    func isActive_foundManyTimes_isAlwaysTheSame() {
        for _ in 0 ..< 1000 {
            #expect(MemoryProtection.allCases.filter(\.isActive) == MemoryProtection.active)
        }
    }

    @Test
    func name_isDifferentForEach() {
        #expect(Set(MemoryProtection.allCases.map(\.name)).count == MemoryProtection.allCases.count)
    }
}
