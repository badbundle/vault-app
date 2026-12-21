import Combine
import CryptoEngine
import Foundation
import FoundationExtensions
import TestHelpers
import Testing
import VaultCore
import VaultFeed

@MainActor
struct OTPCodeIncrementerViewModelTests {
    @Test
    func isButtonEnabled_isInitiallyTrue() throws {
        withLeakTracking {
            let sut = makeSUT()

            #expect(sut.isButtonEnabled)
        }
    }

    @Test
    func isButtonEnabled_becomesDisabledAfterIncrementing() async throws {
        try await withLeakTracking {
            let sut = makeSUT()

            try await sut.incrementCounter()

            #expect(sut.isButtonEnabled == false)
        }
    }

    @Test
    func isButtonEnabled_hasNoEffectIncrementingCounterMoreThanOnce() async throws {
        try await withLeakTracking {
            let sut = makeSUT()

            try await sut.incrementCounter()
            try await sut.incrementCounter()

            #expect(sut.isButtonEnabled == false)
        }
    }

    @Test
    func isButtonEnabled_enablesAfterTimerCompletion() async throws {
        try await withLeakTracking {
            let timer = IntervalTimerMock()
            let sut = makeSUT(timer: timer)

            try await sut.incrementCounter()
            #expect(sut.isButtonEnabled == false)

            try await timer.finishTimer()
            #expect(sut.isButtonEnabled == true)
        }
    }

    @Test
    func incrementCounter_incrementsCounterWhileButtonEnabled() async throws {
        try await withLeakTracking {
            let codePublisher = HOTPCodePublisher(hotpGenerator: .init(secret: Data()))
            let sut = makeSUT(codePublisher: codePublisher)

            try await codePublisher.counterIncrementedPublisher().expect(valueCount: 1) {
                try await sut.incrementCounter()
            }
        }
    }

    @Test
    func incrementCounter_doesNotIncrementCounterWhileButtonDisabled() async throws {
        try await withLeakTracking {
            let codePublisher = HOTPCodePublisher(hotpGenerator: .init(secret: Data()))
            let sut = makeSUT(codePublisher: codePublisher)

            try await sut.incrementCounter() // disable button

            try await codePublisher.counterIncrementedPublisher()
                .dropFirst() // the renderer publishes the first value right away, so ignore that
                .expect(valueCount: 0) {
                    try? await sut.incrementCounter()
                }
        }
    }

    @Test
    func incrementCounter_incrementsStore() async throws {
        try await withLeakTracking {
            let incrementerStore = VaultStoreHOTPIncrementerMock()
            let sut = makeSUT(incrementerStore: incrementerStore)

            try await confirmation { confirmation in
                incrementerStore.incrementCounterHandler = { _ in
                    confirmation.confirm()
                    return 1
                }
                try await sut.incrementCounter()
            }
        }
    }

    /// A widget, or AutoFill, can advance the stored counter while the app has the code on screen. The code shown
    /// must be the one for the counter the store holds then, not the one after the counter the app last saw, which
    /// has already been used.
    @Test
    func incrementCounter_showsTheCodeForTheCounterTheStoreAdvancedTo() async throws {
        try await withLeakTracking {
            let generator = HOTPGenerator(secret: Data(repeating: 1, count: 20))
            let codePublisher = HOTPCodePublisher(hotpGenerator: generator)
            let timer = IntervalTimerMock()
            let incrementerStore = VaultStoreHOTPIncrementerMock()
            let storedCounter = SharedMutex<UInt64>(0)
            incrementerStore.incrementCounterHandler = { _ in
                storedCounter.modify { counter in
                    counter += 1
                    return counter
                }
            }
            let sut = makeSUT(codePublisher: codePublisher, timer: timer, incrementerStore: incrementerStore)
            var shown = [String]()
            let subscription = codePublisher.renderedCodePublisher().sink { _ in } receiveValue: { shown.append($0) }
            defer { subscription.cancel() }

            try await sut.incrementCounter()
            storedCounter.modify { $0 += 2 } // a widget uses the next two codes
            try await timer.finishTimer()
            try await sut.incrementCounter()

            let expected = try [1, 4].map { try generator.renderedCode(counter: $0) }
            #expect(shown == expected)
        }
    }

    @Test
    func incrementCounter_failing_enablesTheButtonAgain() async throws {
        try await withLeakTracking {
            let incrementerStore = VaultStoreHOTPIncrementerMock()
            let sut = makeSUT(incrementerStore: incrementerStore)
            incrementerStore.incrementCounterHandler = { _ in throw TestError() }

            try await sut.incrementCounter()

            #expect(sut.isButtonEnabled)
            #expect(sut.incrementError != nil)
        }
    }

    @Test
    func incrementCounter_afterAFailure_triesTheStoreAgain() async throws {
        try await withLeakTracking {
            let incrementerStore = VaultStoreHOTPIncrementerMock()
            let sut = makeSUT(incrementerStore: incrementerStore)
            incrementerStore.incrementCounterHandler = { _ in throw TestError() }
            try await sut.incrementCounter()
            incrementerStore.incrementCounterHandler = { _ in 1 }

            try await sut.incrementCounter()

            #expect(incrementerStore.incrementCounterCallCount == 2)
            #expect(sut.incrementError == nil)
            #expect(sut.isButtonEnabled == false)
        }
    }

    @Test
    func incrementCounter_doesNotTriggerPublishIfIncrementFailed() async throws {
        try await withLeakTracking {
            let codePublisher = HOTPCodePublisher(hotpGenerator: .init(secret: Data()))
            let incrementerStore = VaultStoreHOTPIncrementerMock()
            let sut = makeSUT(codePublisher: codePublisher, incrementerStore: incrementerStore)

            incrementerStore.incrementCounterHandler = { _ in
                throw TestError()
            }

            try await codePublisher.counterIncrementedPublisher()
                .dropFirst() // the renderer publishes the first value right away, so ignore that
                .expect(valueCount: 0) {
                    try? await sut.incrementCounter()
                }
        }
    }

    // MARK: - Helpers

    private func makeSUT(
        codePublisher: HOTPCodePublisher = HOTPCodePublisher(hotpGenerator: .init(secret: Data())),
        timer: IntervalTimerMock = IntervalTimerMock(),
        incrementerStore: VaultStoreHOTPIncrementerMock = VaultStoreHOTPIncrementerMock(),
    ) -> OTPCodeIncrementerViewModel {
        trackForMemoryLeaks(codePublisher)
        trackForMemoryLeaks(timer)
        trackForMemoryLeaks(incrementerStore)
        if incrementerStore.incrementCounterHandler == nil {
            incrementerStore.incrementCounterHandler = { _ in 1 }
        }
        return trackForMemoryLeaks(OTPCodeIncrementerViewModel(
            id: .new(),
            codePublisher: codePublisher,
            timer: timer,
            incrementerStore: incrementerStore,
        ))
    }
}

extension HOTPCodePublisher {
    @MainActor
    func counterIncrementedPublisher() -> AnyPublisher<Void, any Error> {
        renderedCodePublisher().map { _ in }.eraseToAnyPublisher()
    }
}

extension HOTPGenerator {
    fileprivate func renderedCode(counter: UInt64) throws -> String {
        try OTPCodeRenderer().render(code: code(counter: counter), digits: digits)
    }
}
