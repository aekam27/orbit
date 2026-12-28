import Foundation

@main
@MainActor
struct MusicShelfChecks {
    static var checks = 0
    static func expect(_ value: @autoclosure () -> Bool, _ label: String) {
        checks += 1
        if !value() { fatalError("FAIL: \(label)") }
    }

    static func main() async throws {
        let all = (0..<20).map { MusicSprintRules.Candidate(id: UInt64($0), isMusic: true) }
        expect(MusicSprintRules.uniqueMusicIndices(all).count == 20, "all eligible songs survive")
        let mixed = [MusicSprintRules.Candidate(id: 1, isMusic: false), .init(id: 1, isMusic: true), .init(id: 1, isMusic: true), .init(id: 2, isMusic: true), .init(id: 3, isMusic: false)]
        expect(MusicSprintRules.uniqueMusicIndices(mixed) == [1, 3], "deduplicate music without excluding a song after nonmusic identity")
        expect(MusicSprintRules.uniqueMusicIndices([]).isEmpty, "empty library")
        expect(MusicSprintRules.position(of: 9, in: [9, 2, 5]) == "Song 1 of 3", "queue order")
        expect(MusicSprintRules.position(of: 5, in: [9, 2, 5]) == "Song 3 of 3", "last song")
        expect(MusicSprintRules.position(of: 4, in: [9, 2, 5]) == nil, "outside sprint")
        expect(MusicSprintRules.position(of: 3, in: []) == nil, "empty sprint")
        for length in [3, 5, 8] {
            try MusicSprintRules.validate(count: length, available: length)
            expect(true, "exact queue count \(length)")
            try MusicSprintRules.validate(count: length, available: 100)
            expect(true, "large library \(length)")
            do {
                try MusicSprintRules.validate(count: length, available: length - 1)
                fatalError("accepted insufficient songs")
            } catch MusicPlaybackFailure.tooFewSongs(let actual) {
                expect(actual == length - 1, "reports insufficient count")
            }
        }
        for length in [-1, 0, 1, 2, 4, 6, 7, 9, 10_000] {
            do {
                try MusicSprintRules.validate(count: length, available: 10_000)
                fatalError("accepted non-sprint length")
            } catch MusicPlaybackFailure.invalidLength { expect(true, "reject invalid length") }
        }

        var instantSleepCount = 0
        try await MusicPlaybackWait.untilPlaying(isPlaying: { true }, now: { 0 }, sleep: { _ in instantSleepCount += 1 })
        expect(instantSleepCount == 0, "already playing has no wait")
        var clock: TimeInterval = 0
        try await MusicPlaybackWait.untilPlaying(isPlaying: { clock >= 3.4 }, now: { clock }, sleep: { clock += $0 })
        expect(clock >= 3.4 && clock < 4, "startup slower than old two-second limit succeeds")
        clock = 0
        do {
            try await MusicPlaybackWait.untilPlaying(timeout: 20, isPlaying: { false }, now: { clock }, sleep: { clock += $0 })
            fatalError("accepted never-playing state")
        } catch MusicPlaybackFailure.didNotStart {
            expect(abs(clock - 20) < 0.001, "deadline bounded at twenty seconds")
        }
        clock = 0
        do {
            try await MusicPlaybackWait.untilPlaying(isPlaying: { false }, now: { clock }, sleep: { _ in throw CancellationError() })
            fatalError("ignored cancellation")
        } catch is CancellationError { expect(true, "sleep cancellation propagates") }

        let successGate = MusicPreparationGate()
        var lateCompletion: ((Error?) -> Void)?
        try await successGate.wait(timeout: 1) { callback in
            lateCompletion = callback
            callback(nil)
            callback(MusicPlaybackFailure.didNotStart)
        }
        lateCompletion?(nil)
        expect(true, "double and late preparation callbacks resume only once")
        let failureGate = MusicPreparationGate()
        do {
            try await failureGate.wait(timeout: 1) { $0(MusicPlaybackFailure.didNotStart) }
            fatalError("ignored preparation error")
        } catch MusicPlaybackFailure.didNotStart { expect(true, "preparation error preserved") }
        let timeoutGate = MusicPreparationGate()
        do {
            try await timeoutGate.wait(timeout: 0.005) { _ in }
            fatalError("hung preparation did not time out")
        } catch MusicPlaybackFailure.preparationTimedOut { expect(true, "hung preparation deadline") }

        let cancelGate = MusicPreparationGate()
        var cancelCallback: ((Error?) -> Void)?
        let cancelledPreparation = Task { @MainActor in
            try await cancelGate.wait(timeout: 2) { cancelCallback = $0 }
        }
        while cancelCallback == nil { await Task.yield() }
        let cancelStarted = ProcessInfo.processInfo.systemUptime
        cancelledPreparation.cancel()
        do {
            try await cancelledPreparation.value
            fatalError("cancelled preparation succeeded")
        } catch is CancellationError {
            expect(ProcessInfo.processInfo.systemUptime - cancelStarted < 1, "cancel does not wait for preparation timeout")
        }
        cancelCallback?(nil)
        await Task.yield()
        expect(true, "late success after cancel cannot resume playback")
        print("PASS: \(checks) MusicShelf offline regression checks")
    }
}
