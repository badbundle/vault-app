import CryptoEngine
import CryptoKit
import Foundation
import FoundationExtensions
import TestHelpers
import Testing
import VaultCore
@testable import VaultFeed

struct VaultUnlockServiceTests {
    let deadline = Duration.seconds(1)
    let realSlot = 4
    let duressSlot = 11
}

// MARK: - Unlocking

extension VaultUnlockServiceTests {
    @Test
    func unlock_withTheRealPassword_opensItsVaultAtTheDeadline() async throws {
        let item = uniqueVaultItem()
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [item])])
        let start = sut.clock.now

        let result = try await sut.service.unlock(password: "real")

        #expect(result == .unlocked)
        #expect(sut.clock.sleeps == [start.advanced(by: deadline)])
        #expect(try await sut.session.retrieve(query: .init()).items == [item])
        #expect(sut.log.value.last == "reset the count")
    }

    @Test
    func unlock_withADuressPassword_opensTheDuressVault() async throws {
        let duressItem = uniqueVaultItem()
        let sut = try makeSUT(vaults: [
            .init(password: "real", slot: realSlot, items: [uniqueVaultItem()]),
            .init(password: "duress", slot: duressSlot, items: [duressItem]),
        ])

        let result = try await sut.service.unlock(password: "duress")

        #expect(result == .unlocked)
        #expect(try await sut.session.retrieve(query: .init()).items == [duressItem])
    }

    @Test
    func unlock_withAWrongPassword_opensNothingAtTheDeadline() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])])
        let start = sut.clock.now

        let result = try await sut.service.unlock(password: "wrong")

        #expect(result == .wrongPassword(reachesEraseThreshold: false))
        #expect(sut.clock.sleeps == [start.advanced(by: deadline)])
        #expect(await sut.session.isLocked)
        #expect(!sut.log.value.contains("reset the count"))
    }

    /// Real, duress and wrong passwords take the same steps, the same number of times, open a body of the same
    /// length, and return at the deadline, even though opening a body that opens takes longer than the decoy.
    @Test
    func everyPassword_doesTheSameWorkAndReturnsAtTheDeadline() async throws {
        let vaults: [TestVault] = [
            .init(password: "real", slot: realSlot, items: [uniqueVaultItem()]),
            .init(password: "duress", slot: duressSlot, items: []),
        ]
        let timings = SpyUnlockWork.Timings(body: .milliseconds(80), bodyThatFails: .milliseconds(5))
        var logs = [[String]]()
        var bodyLengths = [[Int]]()
        var returnedAfter = [Duration]()

        for password in ["real", "duress", "wrong"] {
            let sut = try makeSUT(vaults: vaults, timings: timings)
            let start = sut.clock.now
            _ = try await sut.service.unlock(password: password)
            returnedAfter.append(start.duration(to: sut.clock.now))
            logs.append(sut.log.value.filter { $0 != "reset the count" })
            bodyLengths.append(sut.work.bodyLengths)
        }

        let expectedSteps = ["count the attempt", "derive"]
            + VaultSlotFile.slotIndices.map { "try slot \($0)" }
            + ["open a body"]
        #expect(logs == Array(repeating: expectedSteps, count: 3))
        #expect(bodyLengths == Array(repeating: [(1 << 20) - VaultSlotFile.bodyOffset], count: 3))
        #expect(returnedAfter == Array(repeating: deadline, count: 3))
    }

    @Test
    func unlock_passwordOpeningMoreThanOneSlot_opensTheMostRecentlyWrapped() async throws {
        let newer = uniqueVaultItem()
        let sut = try makeSUT(vaults: [
            .init(password: "same", slot: 2, items: [uniqueVaultItem()], wrappedAt: Date(timeIntervalSince1970: 1000)),
            .init(password: "same", slot: 9, items: [newer], wrappedAt: Date(timeIntervalSince1970: 2000)),
            .init(password: "same", slot: 14, items: [uniqueVaultItem()], wrappedAt: Date(timeIntervalSince1970: 1500)),
        ])

        _ = try await sut.service.unlock(password: "same")

        #expect(try await sut.session.retrieve(query: .init()).items == [newer])
    }

    /// Keyboards can compose accented letters either way, and both must open the vault.
    @Test
    func unlock_derivesFromTheComposedFormOfThePassword() async throws {
        let sut = try makeSUT(vaults: [.init(password: "caf\u{E9}", slot: realSlot, items: [])])

        let result = try await sut.service.unlock(password: "cafe\u{301}")

        #expect(result == .unlocked)
    }

    @Test
    func unlock_passwordOpeningADamagedVault_throwsAtTheDeadline() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])])
        try await sut.damageBody(ofSlot: realSlot)
        let start = sut.clock.now

        await #expect(throws: VaultUnlockError.vaultUnreadable) {
            try await sut.service.unlock(password: "real")
        }

        #expect(sut.clock.sleeps == [start.advanced(by: deadline)])
        #expect(await sut.session.isLocked)
        // The password was right, so the attempt isn't left counted towards an erase.
        #expect(sut.log.value.last == "reset the count")
    }

    @Test
    func unlock_withoutAVaultFile_throwsWithoutCountingAnAttempt() async throws {
        let sut = try makeSUT(vaults: [])
        try sut.fileSystem.removeItem(at: sut.file.url)

        await #expect(throws: VaultUnlockError.noEncryptedVault) {
            try await sut.service.unlock(password: "real")
        }

        #expect(sut.log.value.isEmpty)
    }

    @Test
    func unlock_whileAnotherAttemptIsUnderway_throws() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])
        sut.clock.hold()
        let first = Task { try await sut.service.unlock(password: "real") }
        await sut.clock.waitUntilHolding()

        await #expect(throws: VaultUnlockError.attemptUnderway) {
            try await sut.service.unlock(password: "real")
        }

        sut.clock.release()
        #expect(try await first.value == .unlocked)
    }
}

// MARK: - The attempt counter

extension VaultUnlockServiceTests {
    @Test
    func unlock_countsTheAttemptBeforeDerivingAndResetsItOnceUnlocked() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])

        _ = try await sut.service.unlock(password: "real")

        let log = sut.log.value
        #expect(log.first == "count the attempt")
        #expect(log.dropFirst().first == "derive")
        #expect(log.last == "reset the count")
    }

    /// Whichever vault opens, the counter is left the same: reset, with no attempts and no wait (MANIFESTO.md C2,
    /// VAULT-93).
    @Test(arguments: ["real", "duress"])
    func unlock_withAnyVaultsPassword_resetsTheCounter(password: String) async throws {
        let sut = try makeSUT(vaults: [
            .init(password: "real", slot: realSlot, items: [uniqueVaultItem()]),
            .init(password: "duress", slot: duressSlot, items: []),
        ])
        sut.attemptStorage.setRecord(count: 4, latestAt: sut.attemptClock.now)

        #expect(try await sut.service.unlock(password: password) == .unlocked)

        #expect(try sut.attemptStorage.load() == nil)
    }

    /// The tenth wrong attempt in a row says so, for the erase after too many (VAULT-34). The ninth doesn't.
    @Test(arguments: [(earlier: 8, reaches: false), (earlier: 9, reaches: true), (earlier: 12, reaches: true)])
    func unlock_withAWrongPassword_saysWhetherItReachesTheEraseThreshold(earlier: Int, reaches: Bool) async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])
        // The earlier attempts' wait is over.
        sut.attemptStorage.setRecord(count: earlier, latestAt: sut.attemptClock.now)
        sut.attemptClock.advance(by: .seconds(60 * 60))

        let result = try await sut.service.unlock(password: "wrong")

        #expect(result == .wrongPassword(reachesEraseThreshold: reaches))
    }

    /// A password that opens a vault unlocks it, however many wrong attempts came before.
    @Test
    func unlock_withTheRightPasswordAtTheEraseThreshold_unlocks() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])
        sut.attemptStorage.setRecord(count: 9, latestAt: sut.attemptClock.now)
        sut.attemptClock.advance(by: .seconds(60 * 60))

        let result = try await sut.service.unlock(password: "real")

        #expect(result == .unlocked)
    }

    /// A vault that's being erased mustn't open again, even if removing its file keeps failing: the attempt is refused
    /// with the right password too, and nothing is counted or tried.
    @Test
    func unlock_whileErasing_refusesWithoutCountingOrTrying() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])])
        sut.deadlineStore.startErasing()

        await #expect(throws: VaultUnlockError.erasing) {
            try await sut.service.unlock(password: "real")
        }

        #expect(sut.log.value.isEmpty)
        #expect(sut.clock.sleeps.isEmpty)
        #expect(await sut.session.isLocked)
    }

    /// The storage state file, as the deadline store, says when an erase is underway.
    @Test
    func stateFile_asTheDeadlineStore_saysWhenAnEraseIsUnderway() async throws {
        try await withTemporaryDirectory { directory in
            let stateFile = VaultStorageStateFile(directory: directory)
            try stateFile.write(VaultStorageState(mode: .password, unlockDeadline: deadline))
            #expect(try await !stateFile.isErasing())

            try stateFile.write(VaultStorageState(mode: .password, transition: .erasing, unlockDeadline: deadline))

            #expect(try await stateFile.isErasing())
        }
    }

    @Test
    func unlock_whileTheUserMustWait_triesNothing() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])
        // Five wrong attempts in a row, the latest 20 seconds ago: a minute's wait, 40 seconds of it left.
        sut.attemptStorage.setRecord(count: 5, latestAt: sut.attemptClock.now)
        sut.attemptClock.advance(by: .seconds(20))

        let result = try await sut.service.unlock(password: "real")

        #expect(result == .mustWait(.seconds(40)))
        #expect(sut.log.value.isEmpty)
        #expect(sut.clock.sleeps.isEmpty)
        #expect(await sut.session.isLocked)
    }

    @Test
    func unlock_thatCantCountTheAttempt_triesNothing() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])
        sut.attemptStorage.failToSave()

        await #expect(throws: LoggingAttemptStorage.Failure.self) {
            try await sut.service.unlock(password: "real")
        }

        #expect(sut.log.value.isEmpty)
        #expect(await sut.session.isLocked)
    }

    /// The count only goes back to zero when a vault opens, so a vault can't open without it.
    @Test
    func unlock_thatCantResetTheCount_staysLocked() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])
        sut.attemptStorage.failToReset()

        await #expect(throws: LoggingAttemptStorage.Failure.self) {
            try await sut.service.unlock(password: "real")
        }

        #expect(await sut.session.isLocked)
    }
}

// MARK: - The deadline

extension VaultUnlockServiceTests {
    @Test
    func unlock_workWithinTwoThirdsOfTheDeadline_leavesItAlone() async throws {
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [])],
            timings: .init(derivation: .milliseconds(600)),
        )

        _ = try await sut.service.unlock(password: "wrong")

        #expect(sut.deadlineStore.current == deadline)
    }

    /// For example after a restore onto a slower iPhone. The attempt holds to the raised deadline too.
    @Test(arguments: ["real", "wrong"])
    func unlock_derivingAndTryingSlotsForMoreThanTwoThirdsOfTheDeadline_raisesIt(password: String) async throws {
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [])],
            timings: .init(derivation: .milliseconds(1984)),
        )
        let start = sut.clock.now

        _ = try await sut.service.unlock(password: password)

        // 1,984 ms deriving and 16 ms trying slots: 2 s of work that's the same whatever the password.
        #expect(sut.deadlineStore.current == .seconds(3))
        #expect(sut.clock.sleeps == [start.advanced(by: .seconds(3))])
    }

    /// The saved deadline mustn't show how large a vault that opened is: every later attempt, a duress one included,
    /// waits for it.
    @Test
    func unlock_openingAVaultThatDecodesSlowly_doesNotRaiseTheDeadline() async throws {
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])],
            timings: .init(body: .seconds(2)),
        )

        #expect(try await sut.service.unlock(password: "real") == .unlocked)

        #expect(sut.deadlineStore.current == deadline)
    }

    /// A derivation with more than one lane runs them on threads of their own, so the work is timed with the file's
    /// lanes (`LiveVaultUnlockWork.cpuTime(lanes:)`).
    @Test
    func unlock_timesTheWorkForTheFilesLanes() async throws {
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [])],
            kdfParameters: Argon2idParameters(memoryKiB: 64, iterations: 1, parallelism: 4),
        )

        _ = try await sut.service.unlock(password: "real")

        #expect(sut.work.cpuTimeLanes == [4, 4])
    }

    @Test
    func unlock_raisesTheDeadlineNoFurtherThanTheMaximum() async throws {
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [])],
            timings: .init(derivation: .seconds(60)),
        )
        let start = sut.clock.now

        _ = try await sut.service.unlock(password: "wrong")

        #expect(sut.deadlineStore.current == VaultUnlockService.maximumDeadline)
        #expect(sut.clock.sleeps == [start.advanced(by: VaultUnlockService.maximumDeadline)])
    }

    @Test
    func unlock_takesAStoredDeadlineBeyondTheMaximumAsTheMaximum() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])
        try await sut.deadlineStore.raiseUnlockDeadline(to: .seconds(600))
        let start = sut.clock.now

        _ = try await sut.service.unlock(password: "wrong")

        #expect(sut.clock.sleeps == [start.advanced(by: VaultUnlockService.maximumDeadline)])
    }

    /// Time the app spends suspended mid-derivation passes on the clock, but isn't work.
    @Test
    func unlock_doesNotCountTimeSuspendedAsWork() async throws {
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [])],
            timings: .init(suspendedDuringDerivation: .seconds(600)),
        )

        _ = try await sut.service.unlock(password: "wrong")

        #expect(sut.deadlineStore.current == deadline)
    }

    /// For example, the AutoFill sheet dismissed mid-derivation.
    @Test
    func unlock_thatIsThrownAway_doesNotRaiseTheDeadline() async throws {
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [])],
            timings: .init(derivation: .seconds(2)),
        )
        sut.work.holdDerivation()
        let attempt = Task { try await sut.service.unlock(password: "real") }
        await sut.work.waitUntilDeriving()

        await sut.service.lock()
        sut.work.releaseDerivation()

        await #expect(throws: CancellationError.self) {
            try await attempt.value
        }
        #expect(sut.deadlineStore.current == deadline)
    }

    @Test
    func unlock_thatCantSaveTheRaisedDeadline_stillHoldsToIt() async throws {
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [])],
            timings: .init(derivation: .seconds(2)),
        )
        sut.deadlineStore.failToRaise()
        let start = sut.clock.now

        let result = try await sut.service.unlock(password: "real")

        #expect(result == .unlocked)
        #expect(sut.deadlineStore.current == deadline)
        #expect(sut.clock.sleeps.count == 1)
        #expect(try #require(sut.clock.sleeps.first) > start.advanced(by: deadline))
    }

    @Test
    func unlock_whoseDerivationFails_throwsAtTheDeadlineWithoutRaisingIt() async throws {
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [])],
            timings: .init(derivation: .seconds(2)),
        )
        sut.work.failDerivation()
        let start = sut.clock.now

        await #expect(throws: SpyUnlockWork.DerivationFailure.self) {
            try await sut.service.unlock(password: "real")
        }

        #expect(sut.clock.sleeps == [start.advanced(by: deadline)])
        #expect(sut.deadlineStore.current == deadline)
        #expect(!sut.log.value.contains("reset the count"))
        #expect(await sut.session.isLocked)
    }
}

// MARK: - Locking

extension VaultUnlockServiceTests {
    @Test
    func lock_locksTheSessionThenPurges() async throws {
        let lockedWhenPurged = SharedMutex([Bool]())
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])],
            purge: { session in
                let isLocked = await session.isLocked
                lockedWhenPurged.modify { $0.append(isLocked) }
            },
        )
        _ = try await sut.service.unlock(password: "real")

        await sut.service.lock()

        #expect(lockedWhenPurged.value == [true])
        #expect(await sut.session.isLocked)
        #expect(try await sut.session.retrieve(query: .init()).items == [])
    }

    @Test
    func lock_waitsForAChangeThatIsSavingToFinish() async throws {
        let gate = GatedSlotFileSystem(wrapping: InMemorySlotFileSystem())
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])], fileSystem: gate)
        _ = try await sut.service.unlock(password: "real")
        let events = SharedMutex([String]())

        gate.holdNextWrite()
        let saving = Task {
            try await sut.session.insert(item: uniqueVaultItem().makeWritable())
            events.modify { $0.append("saved") }
        }
        await gate.waitUntilHolding()
        let locking = Task {
            await sut.service.lock()
            events.modify { $0.append("locked") }
        }
        try await Task.sleep(for: .milliseconds(50))
        gate.release()
        try await saving.value
        await locking.value

        #expect(events.value == ["saved", "locked"])
        #expect(try await sut.savedItemCount(inSlot: realSlot, password: "real") == 1)
    }

    /// The lock lands on the session between the attempt's last check and its switch. The switch is conditional on
    /// the session itself, so the lock wins.
    @Test
    func lock_racingTheSwitchToTheVault_wins() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [uniqueVaultItem()])])
        let session = sut.session
        sut.attemptStorage.doWhileResetting {
            let locked = DispatchSemaphore(value: 0)
            Task.detached {
                await session.lock()
                locked.signal()
            }
            // Bounded, so a starved thread pool fails the test rather than hanging it.
            _ = locked.wait(timeout: .now() + 5)
        }

        await #expect(throws: CancellationError.self) {
            try await sut.service.unlock(password: "real")
        }

        #expect(await sut.session.isLocked)
        #expect(try await sut.session.retrieve(query: .init()).items == [])
    }

    /// A right password's attempt that's thrown away still resets the count, as it would if it had been wanted: left
    /// counted, a right tenth attempt would make the next one erase every vault. A wrong one stays counted.
    @Test(arguments: [("real", true), ("duress", true), ("wrong", false)])
    func unlock_cancelledWhileWaitingForTheDeadline_throwsTheAttemptAway(password: String, resets: Bool) async throws {
        let sut = try makeSUT(vaults: [
            .init(password: "real", slot: realSlot, items: []),
            .init(password: "duress", slot: duressSlot, items: []),
        ])
        sut.clock.hold()
        let attempt = Task { try await sut.service.unlock(password: password) }
        await sut.clock.waitUntilHolding()

        attempt.cancel()
        sut.clock.release()

        await #expect(throws: CancellationError.self) {
            try await attempt.value
        }
        #expect(await sut.session.isLocked)
        #expect(sut.log.value.contains("reset the count") == resets)
        #expect(try (sut.attemptStorage.load() == nil) == resets)
    }

    @Test
    func unlock_whileAVaultIsOpen_throwsWithoutCountingAnAttempt() async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])
        _ = try await sut.service.unlock(password: "real")
        let steps = sut.log.value.count

        await #expect(throws: VaultUnlockError.notLocked) {
            try await sut.service.unlock(password: "real")
        }

        #expect(sut.log.value.count == steps)
    }

    /// As when a call comes in during an attempt: the vault stays locked, and a right password still resets the count.
    @Test(arguments: [("real", true), ("wrong", false)])
    func lock_duringAnAttempt_throwsTheAttemptAway(password: String, resets: Bool) async throws {
        let sut = try makeSUT(vaults: [.init(password: "real", slot: realSlot, items: [])])
        sut.clock.hold()
        let attempt = Task { try await sut.service.unlock(password: password) }
        await sut.clock.waitUntilHolding()

        await sut.service.lock()
        sut.clock.release()

        await #expect(throws: CancellationError.self) {
            try await attempt.value
        }
        #expect(await sut.session.isLocked)
        #expect(sut.log.value.contains("reset the count") == resets)
    }

    /// The system could suspend the app mid-attempt, with the attempt counted and a right password's reset still to
    /// come, so every attempt holds background time until it's finished.
    @Test
    func unlock_holdsBackgroundTimeUntilTheAttemptHasFinished() async throws {
        let events = SharedMutex([String]())
        let sut = try makeSUT(
            vaults: [.init(password: "real", slot: realSlot, items: [])],
            backgroundTime: VaultBackgroundTime {
                events.modify { $0.append("begin") }
                return { events.modify { $0.append("end") } }
            },
            attemptLog: events,
        )

        _ = try await sut.service.unlock(password: "real")

        #expect(events.value.first == "begin")
        #expect(events.value.last == "end")
        #expect(events.value.contains("reset the count"))
    }
}

// MARK: - Memory

extension VaultUnlockServiceTests {
    @Test
    func hasMemoryHeadroomToUnlock_needsTheDerivationTheFileAndAMargin() async throws {
        let needed = Int(EncryptedVaultFixture.kdfParameters.memoryKiB) * 1024 + (128 + 16 * (1 << 20)) + (16 << 20)

        // No figure means no limit, as in the simulator. On an iPhone, 0 means the process is over its limit.
        for (available, expected) in [(needed, true), (needed - 1, false), (0, false), (nil, true)] {
            let sut = try makeSUT(vaults: [], availableMemory: available)
            #expect(try await sut.service.hasMemoryHeadroomToUnlock() == expected, "\(String(describing: available))")
        }
    }

    @Test
    func hasMemoryHeadroomToUnlock_readsOnlyTheHeader() async throws {
        let fileSystem = FaultInjectingSlotFileSystem(wrapping: InMemorySlotFileSystem())
        let sut = try makeSUT(vaults: [], fileSystem: fileSystem, availableMemory: 0)
        let steps = fileSystem.log.count

        _ = try await sut.service.hasMemoryHeadroomToUnlock()

        #expect(Array(fileSystem.log.dropFirst(steps)) == ["read the start of vault-slots.v1"])
    }

    @Test
    func hasMemoryHeadroomToUnlock_withoutAVaultFile_throws() async throws {
        let sut = try makeSUT(vaults: [])
        try sut.fileSystem.removeItem(at: sut.file.url)

        await #expect(throws: VaultUnlockError.noEncryptedVault) {
            try await sut.service.hasMemoryHeadroomToUnlock()
        }
    }
}

// MARK: - Duress vaults

extension VaultUnlockServiceTests {
    private var realVault: TestVault {
        TestVault(
            password: "real",
            slot: realSlot,
            items: [uniqueVaultItem()],
            duressSlots: [duressSlot, 0, 1, 2, 3, 5, 6, 7, 8, 9],
        )
    }

    @Test
    func unlock_withThePasswordOfADuressVaultMadeFromTheRealVault_opensTheDuressVault() async throws {
        let sut = try makeSUT(vaults: [realVault])
        try await sut.makeDuressVault(
            fromSlot: realSlot,
            password: "real",
            newPassword: "duress",
            now: Date(timeIntervalSince1970: 1_790_000_100),
        )

        let result = try await sut.service.unlock(password: "duress")

        #expect(result == .unlocked)
        #expect(try await sut.session.retrieve(query: .init()).items.isEmpty)
    }

    /// A duress vault made by the store takes the same work to unlock as the real vault, and a wrong password the
    /// same again: the same steps, a body of the same length, and the same deadline.
    @Test
    func everyPassword_withADuressVaultMadeByTheStore_doesTheSameWorkAndReturnsAtTheDeadline() async throws {
        let timings = SpyUnlockWork.Timings(body: .milliseconds(80), bodyThatFails: .milliseconds(5))
        var logs = [[String]]()
        var bodyLengths = [[Int]]()
        var returnedAfter = [Duration]()

        for password in ["real", "duress", "wrong"] {
            let sut = try makeSUT(vaults: [realVault], timings: timings)
            try await sut.makeDuressVault(
                fromSlot: realSlot,
                password: "real",
                newPassword: "duress",
                now: Date(timeIntervalSince1970: 1_790_000_100),
            )
            let start = sut.clock.now
            _ = try await sut.service.unlock(password: password)
            returnedAfter.append(start.duration(to: sut.clock.now))
            logs.append(sut.log.value.filter { $0 != "reset the count" })
            bodyLengths.append(sut.work.bodyLengths)
        }

        let expectedSteps = ["count the attempt", "derive"]
            + VaultSlotFile.slotIndices.map { "try slot \($0)" }
            + ["open a body"]
        #expect(logs == Array(repeating: expectedSteps, count: 3))
        #expect(bodyLengths == Array(repeating: [(1 << 20) - VaultSlotFile.bodyOffset], count: 3))
        #expect(returnedAfter == Array(repeating: deadline, count: 3))
    }

    /// From inside a duress vault, a new duress vault can be given the real vault's password without anything
    /// saying so. Then that password opens both slots, and unlocking opens the more recently wrapped: the new, empty
    /// vault. The real vault is unreachable, but still there.
    @Test
    func unlock_realPasswordReusedForANewerDuressVault_opensTheNewerVault() async throws {
        let sut = try makeSUT(vaults: [realVault])
        let first = try await sut.makeDuressVault(
            fromSlot: realSlot,
            password: "real",
            newPassword: "first",
            now: Date(timeIntervalSince1970: 1_790_000_100),
        )
        try await sut.makeDuressVault(
            fromSlot: first,
            password: "first",
            newPassword: "real",
            now: Date(timeIntervalSince1970: 1_790_000_200),
        )

        let result = try await sut.service.unlock(password: "real")

        #expect(result == .unlocked)
        #expect(try await sut.session.retrieve(query: .init()).items.isEmpty)
        #expect(try await sut.savedItemCount(inSlot: realSlot, password: "real") == 1)
    }
}

// MARK: - Wrap times

/// Which vault a shared password opens can't depend on the device's clock: setting it back before making a duress
/// vault would otherwise make the new vault older than the real one, and a guess that matched the real vault's
/// password would open it, with every unlock resetting the attempt counter.
extension VaultUnlockServiceTests {
    private static let longAgo = Date(timeIntervalSince1970: 0)

    private static func milliseconds(_ date: Date) -> UInt64 {
        UInt64(date.timeIntervalSince1970 * 1000)
    }

    @Test
    func unlock_realPasswordReusedWithTheClockSetBack_stillOpensTheNewerVault() async throws {
        let sut = try makeSUT(vaults: [realVault], wrapStamp: Self.milliseconds(realVault.wrappedAt))
        let first = try await sut.makeDuressVault(
            fromSlot: realSlot,
            password: "real",
            newPassword: "first",
            now: Date(timeIntervalSince1970: 1_790_000_100),
        )
        try await sut.makeDuressVault(fromSlot: first, password: "first", newPassword: "real", now: Self.longAgo)

        let result = try await sut.service.unlock(password: "real")

        #expect(result == .unlocked)
        #expect(try await sut.session.retrieve(query: .init()).items.isEmpty)
        #expect(try await sut.savedItemCount(inSlot: realSlot, password: "real") == 1)
    }

    /// The real vault rewrapped after the duress vault was made, as a password change does, is newer than it. A
    /// duress vault made from that older duress vault is still newer than both.
    @Test
    func unlock_realPasswordReusedAfterTheRealVaultWasRewrapped_opensTheNewerVault() async throws {
        let sut = try makeSUT(vaults: [realVault], wrapStamp: Self.milliseconds(realVault.wrappedAt))
        let first = try await sut.makeDuressVault(
            fromSlot: realSlot,
            password: "real",
            newPassword: "first",
            now: Date(timeIntervalSince1970: 1_790_000_100),
        )
        try await sut.rewrap(slot: realSlot, password: "real", now: Date(timeIntervalSince1970: 1_790_000_200))
        try await sut.makeDuressVault(fromSlot: first, password: "first", newPassword: "real", now: Self.longAgo)

        let result = try await sut.service.unlock(password: "real")

        #expect(result == .unlocked)
        #expect(try await sut.session.retrieve(query: .init()).items.isEmpty)
    }

    /// On a device without a stamp, as after a restore, opening the real vault raises the stamp to its wrap time, so
    /// a duress vault made after that, with the clock set back, is still newer than it.
    @Test
    func unlock_onADeviceWithoutAStamp_raisesTheClockToTheVaultThatOpens() async throws {
        let realWrappedAt = Date(timeIntervalSince1970: 1_790_000_500)
        var real = realVault
        real.wrappedAt = realWrappedAt
        let duress = TestVault(
            password: "duress",
            slot: duressSlot,
            items: [],
            wrappedAt: Date(timeIntervalSince1970: 1_790_000_100),
            duressSlots: [12, 0, 1, 2, 3, 5, 6, 7, 8, 9],
        )
        let sut = try makeSUT(vaults: [real, duress], wrapStamp: nil)

        #expect(try await sut.service.unlock(password: "real") == .unlocked)
        #expect(sut.wrapStamp.value == Self.milliseconds(realWrappedAt))
        await sut.service.lock()
        try await sut.makeDuressVault(fromSlot: duressSlot, password: "duress", newPassword: "real", now: Self.longAgo)

        #expect(try await sut.service.unlock(password: "real") == .unlocked)
        #expect(try await sut.session.retrieve(query: .init()).items.isEmpty)
    }

    /// Every unlock moves the stamp on and saves it, the real vault's and a duress vault's alike, so the stamp says
    /// when the device was last used, and doesn't show whether a wrap came after the vault that opened.
    @Test(arguments: ["real", "duress"])
    func unlock_movesTheStampOnToNowAndSavesIt(password: String) async throws {
        let duress = TestVault(
            password: "duress",
            slot: duressSlot,
            items: [],
            wrappedAt: Date(timeIntervalSince1970: 1_790_000_100),
        )
        let sut = try makeSUT(vaults: [realVault, duress], wrapStamp: 1_790_000_200_000)
        sut.wrapDate.modify { $0 = Date(timeIntervalSince1970: 1_790_000_300) }

        #expect(try await sut.service.unlock(password: password) == .unlocked)

        #expect(sut.wrapStamp.value == 1_790_000_300_000)
        #expect(sut.wrapStamp.saveCount == 1)
    }

    /// A wrong password opens nothing, so it raises nothing.
    @Test
    func unlock_withAWrongPassword_leavesTheStampAlone() async throws {
        let sut = try makeSUT(vaults: [realVault], wrapStamp: nil)

        _ = try await sut.service.unlock(password: "wrong")

        #expect(sut.wrapStamp.value == nil)
    }
}

// MARK: - Helpers

extension VaultUnlockServiceTests {
    struct TestVault {
        var password: String
        var slot: Int
        var items: [VaultItem]
        var wrappedAt = Date(timeIntervalSince1970: 1_790_000_000)
        /// The slots its duress vaults go in: none unless the test makes one from it.
        var duressSlots: [Int] = []
        /// What its slot holds instead of the items, encoded as they are: for a payload that's damaged, or from
        /// another version.
        var payload: VaultSlotPayload?
    }

    struct SUT {
        let service: VaultUnlockService
        let session: VaultStoreSession
        let file: EncryptedVaultFile
        let fileSystem: any SlotFileSystem
        let clock: ManualUnlockClock
        let work: SpyUnlockWork
        /// Where the real attempt counter keeps its count, and the clock it times delays with.
        let attemptStorage: LoggingAttemptStorage
        let attemptClock: FakeAppLockClock
        let deadlineStore: FakeUnlockDeadlineStore
        /// What the counter and the work did, in order.
        let log: SharedMutex<[String]>
        /// The stamp the wrap stamper keeps, and what it says the time is.
        let wrapStamp: InMemoryWrapStampStorage
        let wrapDate: SharedMutex<Date>
        let wrapStamper: VaultDeviceWrapStamper

        /// Flips a byte in the middle of the slot's body.
        func damageBody(ofSlot index: Int) async throws {
            var contents = try #require(try await file.open())
            var bytes = contents.bytes
            bytes[contents.slotRange(index).lowerBound + 1000] ^= 0x01
            contents = try VaultSlotFile(bytes: bytes)
            try await file.withLock { [contents] in try $0.write(contents) { _ in } }
        }

        /// Makes a duress vault from the vault `password` opens in `slot`, as the open vault's store does, with the
        /// wrap stamper telling the time as `now`.
        ///
        /// - Returns: The slot the duress vault went in.
        @discardableResult
        func makeDuressVault(
            fromSlot slot: Int,
            password: String,
            newPassword: String,
            now: Date,
        ) async throws -> Int {
            wrapDate.modify { $0 = now }
            let contents = try #require(try await file.open())
            let store = try EncryptedVaultStore(
                file: file,
                contents: contents,
                slot: contents.openSlot(slot, with: contents.header.passwordKey(for: password)),
                wrapStamper: wrapStamper,
            )
            let target = await store.records.state.vault.duressSlots[0]
            try await store.makeDuressVault(password: newPassword)
            return target
        }

        /// Rekeys the vault `password` opens in `slot` to its password, as a password change does, stamped by the
        /// wrap stamper with the time as `now`.
        func rewrap(slot: Int, password: String, now: Date) async throws {
            wrapDate.modify { $0 = now }
            try await file.withLock { [wrapStamper] file in
                var contents = try #require(try file.read())
                let key = try contents.header.passwordKey(for: password)
                let opened = try contents.openSlot(slot, with: key)
                let stamp = try wrapStamper.nextWrapStamp(rewrapping: opened.wrappedAt)
                try contents.rekey(opened, to: key, payload: contents.openPayload(of: opened), wrappedAt: stamp)
                try file.write(contents) { _ in }
            }
        }

        func savedItemCount(inSlot index: Int, password: String) async throws -> Int {
            let contents = try #require(try await file.open())
            let key = try contents.header.passwordKey(for: password)
            let slot = try contents.openSlot(index, with: key)
            return try EncryptedVaultPayload.decode(slot: slot, in: contents).items.count
        }
    }

    /// A file with the given vaults and every other slot random, and a service to unlock it, starting locked.
    ///
    /// - Parameter removesCopiesSetAside: Whether the session removes the copies set aside before a change that
    ///   deletes or replaces something, as the app's does, with a device key store of its own.
    func makeSUT(
        vaults: [TestVault],
        kdfParameters: Argon2idParameters = EncryptedVaultFixture.kdfParameters,
        fileSystem: any SlotFileSystem = InMemorySlotFileSystem(),
        timings: SpyUnlockWork.Timings = .init(),
        availableMemory: Int? = nil,
        wrapStamp: UInt64? = nil,
        purge: @escaping @Sendable (VaultStoreSession) async -> Void = { _ in },
        backgroundTime: VaultBackgroundTime = .none,
        attemptLog: SharedMutex<[String]> = SharedMutex([String]()),
        removesCopiesSetAside: Bool = false,
    ) throws -> SUT {
        var contents = try VaultSlotFile(kdfParameters: kdfParameters)
        for vault in vaults {
            var state = try EncryptedVaultStoreTests.state(items: vault.items)
            state.vault.duressSlots = vault.duressSlots
            try contents.createVault(
                inSlot: vault.slot,
                rootKey: contents.header.passwordKey(for: vault.password),
                payload: vault.payload ?? EncryptedVaultPayload.encode(state),
                wrappedAt: vault.wrappedAt,
            )
        }
        let file = EncryptedVaultFile(directory: EncryptedVaultFixture.inMemoryDirectory, fileSystem: fileSystem)
        try fileSystem.createFile(at: file.url, contents: contents.bytes)

        let copies = VaultSetAsideCopies(
            directory: EncryptedVaultFixture.inMemoryDirectory,
            fileSystem: fileSystem,
            deviceKeyStore: InMemoryDeviceKeyStore(),
        )
        let session = VaultStoreSession(target: .locked, setAsideCopies: removesCopiesSetAside ? copies : nil)
        let clock = ManualUnlockClock()
        let log = attemptLog
        let attemptStorage = LoggingAttemptStorage(log: log)
        let attemptClock = FakeAppLockClock()
        let deadlineStore = FakeUnlockDeadlineStore(deadline: deadline)
        let work = SpyUnlockWork(log: log, clock: clock, timings: timings)
        let wrapStamp = InMemoryWrapStampStorage(stamp: wrapStamp)
        let wrapDate = SharedMutex(Date(timeIntervalSince1970: 1_790_000_000))
        let wrapStamper = VaultDeviceWrapStamper.inMemory(storage: wrapStamp) { wrapDate.value }
        let service = VaultUnlockService(
            file: file,
            session: session,
            attemptCounter: AppLockPasswordAttemptCounter(storage: attemptStorage, clock: attemptClock),
            deadlineStore: deadlineStore,
            purgeVaultContents: { await purge(session) },
            clock: clock,
            work: work,
            availableMemory: { availableMemory },
            wrapStamper: wrapStamper,
            backgroundTime: backgroundTime,
        )
        return SUT(
            service: service,
            session: session,
            file: file,
            fileSystem: fileSystem,
            clock: clock,
            work: work,
            attemptStorage: attemptStorage,
            attemptClock: attemptClock,
            deadlineStore: deadlineStore,
            log: log,
            wrapStamp: wrapStamp,
            wrapDate: wrapDate,
            wrapStamper: wrapStamper,
        )
    }
}

/// Wraps a file system, and can hold the next file written until the test lets it go.
final class GatedSlotFileSystem: SlotFileSystem {
    private let base: any SlotFileSystem
    private let holdsNextWrite = SharedMutex(false)
    private let isHolding = SharedMutex(false)
    private let gate = DispatchSemaphore(value: 0)

    init(wrapping base: any SlotFileSystem) {
        self.base = base
    }

    func holdNextWrite() {
        holdsNextWrite.modify { $0 = true }
    }

    func release() {
        gate.signal()
    }

    /// Waits (for up to 5 seconds) until a write is being held.
    func waitUntilHolding() async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !isHolding.value, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    func createFile(at url: URL, contents: Data, protection: SlotFileProtection) throws {
        let holds = holdsNextWrite.modify { holds in
            defer { holds = false }
            return holds
        }
        if holds {
            isHolding.modify { $0 = true }
            _ = gate.wait(timeout: .now() + 5)
        }
        try base.createFile(at: url, contents: contents, protection: protection)
    }

    func tryLock(_ url: URL) throws -> SlotFileLock? {
        try base.tryLock(url)
    }

    func unlock(_ lock: SlotFileLock) {
        base.unlock(lock)
    }

    func contents(of url: URL) throws -> Data? {
        try base.contents(of: url)
    }

    func prefix(of url: URL, length: Int) throws -> (bytes: Data, fileSize: Int)? {
        try base.prefix(of: url, length: length)
    }

    func fileSize(of url: URL) throws -> Int? {
        try base.fileSize(of: url)
    }

    func synchronizeFile(at url: URL) throws {
        try base.synchronizeFile(at: url)
    }

    func moveItem(at source: URL, replacing destination: URL) throws {
        try base.moveItem(at: source, replacing: destination)
    }

    func synchronizeDirectory(at url: URL) throws {
        try base.synchronizeDirectory(at: url)
    }

    func removeItem(at url: URL) throws {
        try base.removeItem(at: url)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        try base.contentsOfDirectory(at: url)
    }
}
