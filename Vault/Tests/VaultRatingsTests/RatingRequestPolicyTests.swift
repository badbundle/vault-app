import Foundation
import Testing
import VaultCore
import VaultRatings

@MainActor
struct RatingRequestPolicyTests {
    // MARK: - Once each launch

    @Test(arguments: RatingMoment.allCases)
    func shouldAsk_asksOnceEachLaunch(moment: RatingMoment) {
        let sut = makeSUT(timeSinceInstall: .days(30))

        #expect(sut.shouldAsk(after: moment))
        #expect(!sut.shouldAsk(after: moment))
        #expect(!sut.shouldAsk(after: moment))
    }

    @Test
    func shouldAsk_isOnceEachLaunchWhateverTheMoment() {
        let backupFirst = makeSUT(timeSinceInstall: .days(30))
        #expect(backupFirst.shouldAsk(after: .backup))
        #expect(!backupFirst.shouldAsk(after: .item))

        let itemFirst = makeSUT(timeSinceInstall: .days(30))
        #expect(itemFirst.shouldAsk(after: .item))
        #expect(!itemFirst.shouldAsk(after: .backup))
    }

    @Test(arguments: RatingMoment.allCases)
    func shouldAsk_whenDisabled_neverAsks(moment: RatingMoment) {
        let sut = makeSUT(isEnabled: false, timeSinceInstall: .days(30))

        #expect(!sut.shouldAsk(after: moment))
        #expect(!sut.shouldAsk(after: moment))
    }

    /// A policy made afresh, as at the next launch, asks again: nothing about the last time was saved anywhere (G107).
    @Test(arguments: RatingMoment.allCases)
    func shouldAsk_atTheNextLaunch_asksAgainAsNothingWasSaved(moment: RatingMoment) {
        let lastLaunch = makeSUT(timeSinceInstall: .days(30))
        #expect(lastLaunch.shouldAsk(after: moment))

        let sut = makeSUT(timeSinceInstall: .days(30))

        #expect(sut.shouldAsk(after: moment))
    }

    // MARK: - Time in use

    @Test(arguments: [TimeInterval.zero, .days(1), .days(14) - 1])
    func shouldAsk_afterAnItem_withinTwoWeeksOfInstalling_doesntAsk(timeSinceInstall: TimeInterval) {
        let sut = makeSUT(timeSinceInstall: timeSinceInstall)

        #expect(!sut.shouldAsk(after: .item))
    }

    @Test(arguments: [TimeInterval.days(14), .days(15), .days(1000)])
    func shouldAsk_afterAnItem_onceInstalledForTwoWeeks_asks(timeSinceInstall: TimeInterval) {
        let sut = makeSUT(timeSinceInstall: timeSinceInstall)

        #expect(sut.shouldAsk(after: .item))
    }

    @Test
    func shouldAsk_afterAnItem_asksOnceTwoWeeksPassWhileTheAppIsOpen() {
        let clock = EpochClockMock(currentTime: Self.installTime + .days(13))
        let sut = makeSUT(clock: clock)
        #expect(!sut.shouldAsk(after: .item))

        clock.currentTime += .days(1)

        #expect(sut.shouldAsk(after: .item))
    }

    @Test
    func shouldAsk_afterAnItem_withoutAnInstallDate_doesntAsk() {
        let sut = RatingRequestPolicy(
            isEnabled: true,
            installDate: nil,
            clock: EpochClockMock(currentTime: Self.installTime),
        )

        #expect(!sut.shouldAsk(after: .item))
    }

    /// The device's clock was put back since.
    @Test
    func shouldAsk_afterAnItem_installedInTheFuture_doesntAsk() {
        let sut = makeSUT(timeSinceInstall: -.days(30))

        #expect(!sut.shouldAsk(after: .item))
    }

    @Test
    func shouldAsk_afterABackup_asksHoweverNewVaultIs() {
        let sut = makeSUT(timeSinceInstall: 0)

        #expect(sut.shouldAsk(after: .backup))
    }

    @Test
    func shouldAsk_tooNewToAskAfterAnItem_leavesTheLaunchsAskForABackup() {
        let sut = makeSUT(timeSinceInstall: .days(1))
        #expect(!sut.shouldAsk(after: .item))

        #expect(sut.shouldAsk(after: .backup))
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
