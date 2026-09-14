import Foundation

/// A monotonic timeline. Pauses never consume focus time, and delayed UI ticks
/// do not accumulate drift. Audio playback has its own finite duration.
struct SessionClock {
    private(set) var duration: TimeInterval = 25 * 60
    private var accumulated: TimeInterval = 0
    private var startedAt: TimeInterval?

    mutating func start(duration: TimeInterval, at now: TimeInterval) {
        self.duration = max(0, duration)
        accumulated = 0
        startedAt = now
    }

    mutating func pause(at now: TimeInterval) {
        accumulated = elapsed(at: now)
        startedAt = nil
    }

    mutating func resume(at now: TimeInterval) {
        guard startedAt == nil, accumulated < duration else { return }
        startedAt = now
    }

    mutating func finish() {
        accumulated = duration
        startedAt = nil
    }

    mutating func reset(duration: TimeInterval) {
        self.duration = max(0, duration)
        accumulated = 0
        startedAt = nil
    }

    func elapsed(at now: TimeInterval) -> TimeInterval {
        let live = startedAt.map { max(0, now - $0) } ?? 0
        return min(duration, max(0, accumulated + live))
    }

    func remaining(at now: TimeInterval) -> Int {
        Int(ceil(max(0, duration - elapsed(at: now))))
    }

    func progress(at now: TimeInterval) -> Double {
        guard duration > 0 else { return 0 }
        return elapsed(at: now) / duration
    }
}
