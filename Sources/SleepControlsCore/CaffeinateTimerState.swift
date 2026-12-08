import Foundation

/// Pure state model for an active `caffeinate -dimu` countdown timer, enabling deterministic testing.
public struct CaffeinateTimerState: Equatable, Sendable {
    public let totalSeconds: Int
    public let startedAt: Date
    public let endsAt: Date

    public init(totalSeconds: Int, startedAt: Date) {
        let clamped = max(1, totalSeconds)
        self.totalSeconds = clamped
        self.startedAt = startedAt
        self.endsAt = startedAt.addingTimeInterval(TimeInterval(clamped))
    }

    public func remainingSeconds(at now: Date) -> Int {
        max(0, Int(ceil(endsAt.timeIntervalSince(now))))
    }

    public func isExpired(at now: Date) -> Bool {
        now >= endsAt
    }

    /// Progress fraction from `0.0` (just started) to `1.0` (finished).
    public func progress(at now: Date) -> Double {
        let elapsed = now.timeIntervalSince(startedAt)
        guard totalSeconds > 0 else { return 1.0 }
        return min(max(elapsed / TimeInterval(totalSeconds), 0.0), 1.0)
    }

    /// Returns a new timer extended by `extraSeconds` from the current remaining time.
    public func extended(by extraSeconds: Int, at now: Date) -> CaffeinateTimerState {
        let newRemaining = remainingSeconds(at: now) + max(0, extraSeconds)
        return CaffeinateTimerState(totalSeconds: newRemaining, startedAt: now)
    }
}
