import Combine
import Foundation
import VaultCore

@MainActor
@Observable
public final class OTPCodeIncrementerViewModel {
    public private(set) var isButtonEnabled = true
    public private(set) var incrementError: PresentationError?

    private let id: Identifier<VaultItem>
    private let timer: any IntervalTimer
    private let codePublisher: HOTPCodePublisher
    private let incrementerStore: any VaultStoreHOTPIncrementer
    private var timerTask: Task<Void, any Error>?

    /// Keeps no counter of its own: another process, such as a widget, can advance the stored one at any time, so
    /// each code shown is the one for the counter the store holds once it's advanced it.
    public init(
        id: Identifier<VaultItem>,
        codePublisher: HOTPCodePublisher,
        timer: any IntervalTimer,
        incrementerStore: any VaultStoreHOTPIncrementer,
    ) {
        self.id = id
        self.timer = timer
        self.codePublisher = codePublisher
        self.incrementerStore = incrementerStore
    }

    public func incrementCounter() async throws {
        do {
            try await lockingWithButton {
                guard let counter = try await incrementerStore.incrementCounter(id: id) else {
                    throw IncrementError.noCounter
                }
                codePublisher.set(counter: counter)
            }
            incrementError = nil
        } catch {
            incrementError = PresentationError(
                userTitle: "Error",
                userDescription: "Unable to update HOTP counter",
                debugDescription: error.localizedDescription,
            )
        }
    }

    private func lockingWithButton(operation: () async throws -> Void) async throws {
        guard isButtonEnabled else { return }
        isButtonEnabled = false

        do {
            try await operation()
        } catch {
            // Nothing was shown, so there's nothing to wait for: the next tap tries again.
            isButtonEnabled = true
            throw error
        }

        timerTask = timer.schedule(wait: 4) { @MainActor [weak self] in
            self?.isButtonEnabled = true
        }
    }
}

extension OTPCodeIncrementerViewModel {
    enum IncrementError: Error {
        /// The store has no counter for the item: it isn't a HOTP code.
        case noCounter
    }
}
