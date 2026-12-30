import Foundation

/// One call of the app to a source. The user can leave it, and then the source waits for nothing more.
final class AidokuCall: @unchecked Sendable {
    private let lock = NSLock()
    private var left = false
    /// Ends the wait of the queue of the source. Nil when it does not wait.
    private var wake: (() -> Void)?

    var isCancelled: Bool { lock.withLock { left } }

    func cancel() {
        let wake = lock.withLock { () -> (() -> Void)? in
            left = true
            return self.wake
        }
        wake?()
    }

    /// Waits for a signal, or until the user leaves the call. `stop` ends the work that gives the signal.
    func wait(for signal: DispatchSemaphore, until limit: DispatchTime = .distantFuture, stop: @escaping () -> Void = {}) {
        let wake = {
            stop()
            signal.signal()
        }
        let cancelled = lock.withLock { () -> Bool in
            self.wake = wake
            return left
        }
        if cancelled { wake() }
        _ = signal.wait(timeout: limit)
        lock.withLock { self.wake = nil }
    }
}
