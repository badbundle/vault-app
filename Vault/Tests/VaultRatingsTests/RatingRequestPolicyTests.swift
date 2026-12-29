import Foundation
import Testing
import VaultCore
import VaultRatings

@MainActor
struct RatingRequestPolicyTests {
    // MARK: - Once each launch

    @Test
    func shouldAsk_asksOnceEachLaunch() {
        let sut = makeSUT(timeSinceInstall: .days(30))

        #expect(sut.shouldAsk())
        #expect(!sut.shouldAsk())
        #expect(!sut.shouldAsk())
    }

    @Test
    func shouldAsk_whenDisabled_neverAsks() {
        let sut = makeSUT(isEnabled: false, timeSinceInstall: .days(30))

        #expect(!sut.shouldAsk())
        #expect(!sut.shouldAsk())
    }

    /// A policy made afresh, as at the next launch, asks again: nothing about the last time was saved anywhere (G107).
    @Test
    func shouldAsk_atTheNextLaunch_asksAgainAsNothingWasSaved() {
        let lastLaunch = makeSUT(timeSinceInstall: .days(30))
        #expect(lastLaunch.shouldAsk())

        let sut = makeSUT(timeSinceInstall: .days(30))

        #expect(sut.shouldAsk())
    }

    // MARK: - Time in use

    @Test(arguments: [TimeInterval.zero, .days(1), .days(14) - 1])
    func shouldAsk_withinTwoWeeksOfInstalling_doesntAsk(timeSinceInstall: TimeInterval) {
        let sut = makeSUT(timeSinceInstall: timeSinceInstall)

        #expect(!sut.shouldAsk())
    }

    @Test(arguments: [TimeInterval.days(14), .days(15), .days(1000)])
    func shouldAsk_onceInstalledForTwoWeeks_asks(timeSinceInstall: TimeInterval) {
        let sut = makeSUT(timeSinceInstall: timeSinceInstall)

        #expect(sut.shouldAsk())
    }

    /// Being too new to ask doesn't use up the launch's one time.
    @Test
    func shouldAsk_onceTwoWeeksPassWhileTheAppIsOpen_asks() {
        let clock = EpochClockMock(currentTime: Self.installTime + .days(13))
        let sut = makeSUT(clock: clock)
        #expect(!sut.shouldAsk())

        clock.currentTime += .days(1)

        #expect(sut.shouldAsk())
    }

    @Test
    func shouldAsk_withoutAnInstallDate_doesntAsk() {
        let sut = RatingRequestPolicy(
            isEnabled: true,
            installDate: nil,
            clock: EpochClockMock(currentTime: Self.installTime),
        )

        #expect(!sut.shouldAsk())
    }

    /// The device's clock was put back since.
    @Test
    func shouldAsk_installedInTheFuture_doesntAsk() {
        let sut = makeSUT(timeSinceInstall: -.days(30))

        #expect(!sut.shouldAsk())
    }

    // MARK: - Helpers

    private static let installTime: Double = 1_800_000_000

    private func makeSUT(isEnabled: Bool = true, timeSinceInstall: TimeInterval) -> RatingRequestPolicy {
        makeSUT(isEnabled: isEnabled, clock: EpochClockMock(currentTime: Self.installTime + timeSinceInstall))
    }

    private func makeSUT(isEnabled: Bool = true, clock: EpochClockMock) -> RatingRequestPolicy {
        RatingRequestPolicy(
            isEnabled: isEnabled,
            installDate: Date(timeIntervalSince1970: Self.installTime),
            clock: clock,
        )
    }
}

extension TimeInterval {
    fileprivate static func days(_ days: Double) -> TimeInterval {
        days * 24 * 60 * 60
    }
}
