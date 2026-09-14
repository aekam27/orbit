import Foundation

@main
enum SessionClockChecks {
    static func main() {
        var clock = SessionClock()
        clock.start(duration: 1_500, at: 100)
        expect(clock.remaining(at: 100) == 1_500, "Starts with the complete duration")
        expect(clock.remaining(at: 100.2) == 1_500, "Rounds partial seconds up")
        expect(clock.remaining(at: 101) == 1_499, "Counts exact elapsed seconds")
        expect(clock.remaining(at: 1_000) == 600, "A suspended UI catches up without drift")

        clock.pause(at: 1_000)
        expect(clock.remaining(at: 90_000) == 600, "A long pause consumes no focus time")
        clock.pause(at: 100_000)
        expect(clock.remaining(at: 100_000) == 600, "Repeated pause is harmless")
        clock.resume(at: 100_000)
        clock.resume(at: 100_100)
        expect(clock.remaining(at: 100_200) == 400, "Repeated resume does not reset the anchor")
        expect(abs(clock.progress(at: 100_200) - 1_100.0 / 1_500.0) < 0.0001, "Progress includes time before and after pause")
        expect(clock.remaining(at: 110_000) == 0, "Elapsed time never produces a negative countdown")
        expect(clock.progress(at: 110_000) == 1, "Progress never exceeds one")

        clock.finish()
        expect(clock.remaining(at: 0) == 0, "Playback completion settles the timer")
        expect(clock.progress(at: 0) == 1, "Completion settles progress")
        clock.reset(duration: 600)
        expect(clock.remaining(at: 1_000_000) == 600, "Reset does not start the timeline")
        expect(clock.progress(at: 1_000_000) == 0, "Reset clears previous progress")
        clock.start(duration: 60, at: 500)
        expect(clock.remaining(at: 490) == 60, "Unexpected backwards timestamps cannot add time")
        clock.reset(duration: 0)
        expect(clock.remaining(at: 0) == 0 && clock.progress(at: 0) == 0, "Zero duration is well defined")

        print("SessionClock: 16 timing, suspension, pause/resume, and reset checks passed.")
    }

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
    }
}
