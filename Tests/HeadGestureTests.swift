import Foundation

enum ThoughtPocket { case ideas, now, later }

#if HEAD_GESTURE_TESTS
struct Feed {
    var state: HeadGestureState
    var time = 0.0
    var yaw = 0.0
    var pitch = 0.0
    var interval = 0.02
    var pockets: [ThoughtPocket] = []
    var nods = 0

    init(threshold: Double = 12, interval: Double = 0.02) {
        state = HeadGestureState(turnThresholdDegrees: threshold)
        self.interval = interval
    }

    mutating func sample(yaw: Double? = nil, pitch: Double? = nil) {
        if let yaw { self.yaw = yaw }
        if let pitch { self.pitch = pitch }
        time += interval
        let result = state.consume(yaw: self.yaw, pitch: self.pitch, at: time)
        if let pocket = result.pocket { pockets.append(pocket) }
        if result.didNod { nods += 1 }
    }

    mutating func hold(_ seconds: Double, yaw: Double? = nil, pitch: Double? = nil) {
        for _ in 0..<Int((seconds / interval).rounded()) { sample(yaw: yaw, pitch: pitch) }
    }

    mutating func ramp(_ seconds: Double, yaw: Double? = nil, pitch: Double? = nil) {
        let startYaw = self.yaw
        let startPitch = self.pitch
        let count = max(1, Int((seconds / interval).rounded()))
        for step in 1...count {
            let fraction = Double(step) / Double(count)
            sample(yaw: startYaw + ((yaw ?? startYaw) - startYaw) * fraction,
                   pitch: startPitch + ((pitch ?? startPitch) - startPitch) * fraction)
        }
    }

    mutating func nod(depth: Double = 14, duration: Double = 0.35) {
        ramp(duration, pitch: depth)
        hold(0.08)
        ramp(duration, pitch: 0)
        hold(0.15)
    }

    static func calibrated(yaw: Double = 0, pitch: Double = 0,
                           threshold: Double = 12, interval: Double = 0.02) -> Feed {
        var feed = Feed(threshold: threshold, interval: interval)
        feed.hold(1.2, yaw: yaw, pitch: pitch)
        precondition(feed.state.isCalibrated, "stable calibration")
        return feed
    }
}

@main struct HeadGestureTests {
    static func main() {
        var cases = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            guard condition() else { fatalError("FAIL: \(label)") }
            cases += 1
        }

        var wrap = Feed.calibrated(yaw: 179)
        wrap.hold(0.5, yaw: -179)
        check(abs(wrap.state.yawDegrees - 2) < 0.01, "positive wrap stays continuous")
        var negativeWrap = Feed.calibrated(yaw: -179)
        negativeWrap.hold(0.5, yaw: 179)
        check(abs(negativeWrap.state.yawDegrees + 2) < 0.01, "negative wrap stays continuous")

        var moving = Feed()
        moving.ramp(1.2, yaw: 25)
        check(!moving.state.isCalibrated, "moving head does not calibrate")
        check(abs(moving.state.yawDegrees) > 2, "pre-calibration readout shows real movement")
        moving.hold(1.1)
        check(moving.state.isCalibrated, "stable samples subsequently calibrate")
        var jitter = Feed()
        for i in 0..<60 { jitter.sample(yaw: sin(Double(i)) * 1.5, pitch: cos(Double(i)) * 1.2) }
        check(jitter.state.isCalibrated, "natural small movement can calibrate")
        check(jitter.state.calibrationProgress == 1, "calibration progress completes")

        var pockets = Feed.calibrated()
        pockets.ramp(0.3, yaw: -15)
        pockets.hold(0.12)
        check(pockets.pockets.isEmpty, "brief turn does not select")
        pockets.hold(0.5)
        check(pockets.pockets == [.ideas], "small left dwell selects ideas once")
        pockets.hold(1)
        check(pockets.pockets == [.ideas], "held left does not repeat selection")
        pockets.ramp(0.3, yaw: -9)
        pockets.hold(0.7)
        check(pockets.pockets == [.ideas], "return hysteresis retains left pocket")
        pockets.ramp(0.3, yaw: 0)
        pockets.hold(0.7)
        check(pockets.pockets == [.ideas, .now], "center dwell returns to now")
        pockets.ramp(0.3, yaw: 15)
        pockets.hold(0.7)
        check(pockets.pockets == [.ideas, .now, .later], "small right dwell selects later")

        var gentle = Feed.calibrated()
        gentle.ramp(2, yaw: -14)
        gentle.hold(0.7)
        check(gentle.pockets == [.ideas], "slow relaxed turn has no minimum speed")
        var lowerScreen = Feed.calibrated()
        lowerScreen.ramp(0.5, pitch: -20)
        lowerScreen.ramp(0.5, yaw: 15)
        lowerScreen.hold(0.7)
        check(lowerScreen.pockets == [.later], "looking at a lower or higher screen does not block turns")
        var minimum = Feed.calibrated(threshold: 6)
        minimum.ramp(0.4, yaw: -8)
        minimum.hold(0.7)
        check(minimum.pockets == [.ideas], "six-degree preference permits very small turn")
        var deliberate = Feed.calibrated(threshold: 25)
        deliberate.ramp(0.4, yaw: -15)
        deliberate.hold(1)
        check(deliberate.pockets.isEmpty, "larger threshold preference prevents small selection")
        check(HeadGestureState(turnThresholdDegrees: -2).turnThresholdDegrees == 6,
              "threshold clamps low input")
        check(HeadGestureState(turnThresholdDegrees: 90).turnThresholdDegrees == 30,
              "threshold clamps high input")
        check(HeadGestureState(turnThresholdDegrees: .nan).turnThresholdDegrees == 12,
              "threshold rejects non-finite input")
        var noisy = Feed.calibrated()
        noisy.ramp(0.4, yaw: -16)
        for i in 0..<50 { noisy.sample(yaw: -16 + (i % 2 == 0 ? 1.4 : -1.4)) }
        check(noisy.pockets == [.ideas], "small sensor noise does not continually reset dwell")

        var nod = Feed.calibrated()
        nod.nod()
        check(nod.nods == 1, "gentle down and return replays once")
        nod.nod()
        check(nod.nods == 1, "cooldown suppresses another nod")
        nod.hold(2.1)
        nod.nod(depth: 12, duration: 0.5)
        check(nod.nods == 2, "slower smaller deliberate nod works after cooldown")
        nod.hold(3)
        check(nod.nods == 2, "stationary head never retriggers")
        var quick = Feed.calibrated()
        quick.ramp(0.06, pitch: 20)
        quick.ramp(0.06, pitch: 0)
        quick.hold(0.2)
        check(quick.nods == 0, "brief bump is ignored")
        var slow = Feed.calibrated()
        slow.ramp(4, pitch: 20)
        slow.ramp(4, pitch: 0)
        check(slow.nods == 0, "slow pitch drift never becomes a nod")
        var held = Feed.calibrated()
        held.ramp(0.3, pitch: 20)
        held.hold(2)
        held.ramp(0.3, pitch: 0)
        held.hold(0.2)
        check(held.nods == 0, "looking down then returning is ignored")
        var yawing = Feed.calibrated()
        yawing.ramp(0.3, yaw: 15, pitch: 20)
        yawing.ramp(0.3, yaw: 30, pitch: 0)
        yawing.hold(0.2)
        check(yawing.nods == 0, "turning while nodding is ignored")
        var deep = Feed.calibrated()
        deep.ramp(0.3, pitch: 55)
        deep.ramp(0.3, pitch: 0)
        deep.hold(0.2)
        check(deep.nods == 0, "deep look down is ignored")
        var tiny = Feed.calibrated()
        tiny.nod(depth: 6)
        check(tiny.nods == 0, "tiny pitch adjustment is ignored")

        var stall = Feed.calibrated()
        stall.ramp(0.2, pitch: 14)
        stall.time += 0.5
        stall.sample(pitch: 0)
        stall.hold(0.5)
        check(stall.state.isCalibrated && stall.nods == 0,
              "short stream gap cancels nod while preserving center")
        var dwellStall = Feed.calibrated()
        dwellStall.ramp(0.2, yaw: -15)
        dwellStall.hold(0.1)
        dwellStall.time += 0.6
        dwellStall.sample()
        check(dwellStall.pockets.isEmpty, "missing samples cannot complete dwell")
        dwellStall.hold(0.6)
        check(dwellStall.pockets == [.ideas], "turn works after delivery resumes")
        var interrupted = Feed.calibrated(threshold: 8)
        interrupted.ramp(0.22, pitch: 20)
        interrupted.time += 2.1
        interrupted.sample(pitch: 0)
        check(interrupted.nods == 0 && !interrupted.state.isCalibrated,
              "long stream gap cancels gesture and requires calibration")
        check(interrupted.state.turnThresholdDegrees == 8, "gap retains sensitivity preference")
        let oldTime = interrupted.time
        let before = interrupted.state.yawDegrees
        _ = interrupted.state.consume(yaw: 50, pitch: 0, at: oldTime - 1)
        check(interrupted.state.yawDegrees == before, "out of order samples are ignored")
        _ = interrupted.state.consume(yaw: .nan, pitch: 0, at: oldTime + 1)
        check(interrupted.state.yawDegrees.isFinite, "invalid samples cannot poison state")
        for interval in [0.01, 0.1, 0.2] {
            var rate = Feed.calibrated(interval: interval)
            rate.ramp(0.4, yaw: -16)
            rate.hold(0.8)
            check(rate.pockets == [.ideas], "5–100 Hz streams calibrate and select")
        }
        var drift = Feed.calibrated()
        drift.ramp(3, yaw: 6, pitch: 3)
        drift.hold(2)
        check(drift.nods == 0 && drift.pockets.isEmpty, "sub-threshold drift leaves controls unchanged")

        var lifecycle = HeadMotionActivityGate()
        check(!lifecycle.acceptsSamples, "no automatic controls before Enable")
        lifecycle.start()
        lifecycle.resignActive()
        check(lifecycle.wantsUpdates && !lifecycle.acceptsSamples,
              "first permission alert preserves enable intent without triggering gestures")
        check(lifecycle.becomeActive() && lifecycle.acceptsSamples,
              "return from permission alert resumes explicit request")
        lifecycle.stop()
        check(!lifecycle.becomeActive() && !lifecycle.acceptsSamples,
              "background or explicit stop cannot auto-enable on foreground")
        print("PASS: \(cases) headphone gesture and lifecycle checks")
    }
}
#endif
