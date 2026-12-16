import Foundation
import Synchronization
#if canImport(UIKit)
import UIKit
#endif

/// Keeps the app running for a little while if it goes to the background
/// before `end()`, so work like saving a rotated token isn't cut off by
/// suspension. It's a UIKit background task, which iOS ends when its time is
/// up; then it just stops holding on. (macOS, where `swift test` runs,
/// doesn't suspend apps: nothing to do.)
final class ExpiringActivity: Sendable {
    #if canImport(UIKit)
    private enum State {
        /// The task is being asked for on the main actor.
        case starting
        case running(UIBackgroundTaskIdentifier)
        case ended
    }

    private let state = Mutex(State.starting)
    #endif

    init(reason: String) {
        #if canImport(UIKit)
        Task { @MainActor [self] in
            let id = UIApplication.shared.beginBackgroundTask(withName: reason) { [self] in
                // Time's up. iOS wants the task ended before this returns.
                MainActor.assumeIsolated { finish() }
            }
            // No time to be had: nothing to hold on to or end.
            guard id != .invalid else {
                state.withLock { $0 = .ended }
                return
            }
            let endedMeanwhile = state.withLock { state in
                if case .ended = state { return true }
                state = .running(id)
                return false
            }
            if endedMeanwhile { UIApplication.shared.endBackgroundTask(id) }
        }
        #endif
    }

    func end() {
        #if canImport(UIKit)
        if let id = take() {
            Task { @MainActor in UIApplication.shared.endBackgroundTask(id) }
        }
        #endif
    }

    #if canImport(UIKit)
    @MainActor private func finish() {
        if let id = take() { UIApplication.shared.endBackgroundTask(id) }
    }

    /// Marks the activity ended, returning the task to end if one is running.
    private func take() -> UIBackgroundTaskIdentifier? {
        state.withLock { state in
            defer { state = .ended }
            if case .running(let id) = state { return id }
            return nil
        }
    }
    #endif
}
