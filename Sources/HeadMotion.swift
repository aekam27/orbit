import Foundation

/// Pure detector input uses degrees: right-positive yaw and down-positive pitch.
/// Calibration is local to each explicit session; it is not a world-space anchor.
struct HeadGestureState {
    struct Update {
        var pocket: ThoughtPocket?
        var didNod = false
    }

    private(set) var isCalibrated = false
    private(set) var calibrationProgress = 0.0
    private(set) var yawDegrees = 0.0
    private(set) var pitchDegrees = 0.0
    private(set) var selectedPocket: ThoughtPocket = .now
    let turnThresholdDegrees: Double

    private var previousRawYaw: Double?
    private var continuousYaw = 0.0
    private var previousTime: TimeInterval?
    private var previousPitch = 0.0
    private var previousRelativeYaw = 0.0
    private var baselineYaw = 0.0
    private var baselinePitch = 0.0
    private var smoothedYaw: Double?
    private var smoothedPitch: Double?
    private var calibrationSamples: [(time: TimeInterval, yaw: Double, pitch: Double)] = []
    private var candidate: ThoughtPocket?
    private var candidateSince = 0.0
    private var candidateYaw = 0.0
    private var yawQuietSince: TimeInterval?
    private var lastNeutralTime: TimeInterval?
    private var lastNodTime = -Double.infinity
    private var nod: Nod?

    private struct Nod {
        var started: TimeInterval
        var yaw: Double
        var reachedDepth = false
    }

    init(turnThresholdDegrees: Double = 12) {
        self.turnThresholdDegrees = Self.clampedThreshold(turnThresholdDegrees)
    }

    static func clampedThreshold(_ value: Double) -> Double {
        value.isFinite ? min(30, max(6, value)) : 12
    }

    /// Keeps a +/-180 degree sensor crossing continuous instead of jumping 360.
    static func wrappedDelta(_ degrees: Double) -> Double {
        var result = degrees.truncatingRemainder(dividingBy: 360)
        if result > 180 { result -= 360 }
        if result < -180 { result += 360 }
        return result
    }

    mutating func consume(yaw: Double, pitch: Double, at time: TimeInterval) -> Update {
        guard yaw.isFinite, pitch.isFinite, time.isFinite else { return Update() }
        if let previousTime, time <= previousTime { return Update() }
        if let previousTime, time - previousTime > 2 {
            self = HeadGestureState(turnThresholdDegrees: turnThresholdDegrees)
        } else if let previousTime, time - previousTime > 0.35 {
            // A short delivery stall must not continually erase the user's center,
            // but missing samples cannot complete a dwell or a nod.
            candidate = nil
            nod = nil
            lastNeutralTime = nil
            yawQuietSince = nil
        }
        let dt = previousTime.map { time - $0 } ?? 0
        if let previousRawYaw {
            continuousYaw += Self.wrappedDelta(yaw - previousRawYaw)
        } else {
            continuousYaw = yaw
        }
        previousRawYaw = yaw
        previousTime = time
        let alpha = dt > 0 ? 1 - exp(-dt / 0.05) : 1
        smoothedYaw = smoothedYaw.map { $0 + alpha * (continuousYaw - $0) } ?? continuousYaw
        smoothedPitch = smoothedPitch.map { $0 + alpha * (pitch - $0) } ?? pitch
        let filteredYaw = smoothedYaw ?? continuousYaw
        let filteredPitch = smoothedPitch ?? pitch

        guard isCalibrated else {
            calibrate(yaw: filteredYaw, pitch: filteredPitch, at: time)
            previousPitch = filteredPitch
            previousRelativeYaw = 0
            return Update()
        }

        yawDegrees = filteredYaw - baselineYaw
        pitchDegrees = filteredPitch - baselinePitch
        let yawSpeed = dt > 0 ? abs(yawDegrees - previousRelativeYaw) / dt : 0
        let pitchSpeed = dt > 0 ? (filteredPitch - previousPitch) / dt : 0
        previousRelativeYaw = yawDegrees
        previousPitch = filteredPitch
        if yawSpeed > 35 {
            yawQuietSince = nil
        } else if yawQuietSince == nil {
            yawQuietSince = time
        }

        let nodDepth = max(8, min(15, turnThresholdDegrees * 0.75))
        let neutralPitch = 3.5
        var result = Update()
        if var active = nod {
            let elapsed = time - active.started
            if elapsed > 1.6 || abs(yawDegrees - active.yaw) > max(6, turnThresholdDegrees * 0.6)
                || pitchDegrees > 40 {
                nod = nil
                lastNeutralTime = nil
            } else if pitchDegrees <= neutralPitch {
                if active.reachedDepth && elapsed >= 0.22 && time - lastNodTime >= 2 {
                    result.didNod = true
                    lastNodTime = time
                }
                nod = nil
                lastNeutralTime = nil
            } else {
                if pitchDegrees >= nodDepth && elapsed <= 0.9 { active.reachedDepth = true }
                nod = active
            }
        } else if pitchDegrees > neutralPitch + 1,
                  pitchSpeed >= 8,
                  let lastNeutralTime, time - lastNeutralTime <= 0.5,
                  let yawQuietSince, time - yawQuietSince >= 0.12,
                  time - lastNodTime >= 2,
                  candidate == nil {
            nod = Nod(started: time, yaw: yawDegrees, reachedDepth: pitchDegrees >= nodDepth)
            self.lastNeutralTime = nil
        }
        if abs(pitchDegrees) <= neutralPitch && nod == nil {
            lastNeutralTime = time
        }

        // Selection is based on a held position, not a minimum turn speed. A
        // relaxed 12 degree turn now works; brief glances still fail the dwell.
        guard abs(pitchDegrees) <= 30, nod == nil else {
            candidate = nil
            return result
        }
        let threshold = turnThresholdDegrees
        let returnThreshold = threshold * 0.55
        let desired: ThoughtPocket
        switch selectedPocket {
        case .now:
            desired = yawDegrees <= -threshold ? .ideas : (yawDegrees >= threshold ? .later : .now)
        case .ideas:
            desired = yawDegrees >= threshold ? .later : (yawDegrees > -returnThreshold ? .now : .ideas)
        case .later:
            desired = yawDegrees <= -threshold ? .ideas : (yawDegrees < returnThreshold ? .now : .later)
        }
        guard desired != selectedPocket else {
            candidate = nil
            return result
        }
        if candidate != desired || abs(yawDegrees - candidateYaw) > max(4, threshold * 0.45) {
            candidate = desired
            candidateSince = time
            candidateYaw = yawDegrees
        } else if time - candidateSince >= 0.4 {
            selectedPocket = desired
            result.pocket = desired
            candidate = nil
            nod = nil
            lastNeutralTime = nil
        }
        return result
    }

    private mutating func calibrate(yaw: Double, pitch: Double, at time: TimeInterval) {
        // Show actual movement even before calibration, instead of a frozen 0°.
        if let first = calibrationSamples.first {
            yawDegrees = yaw - first.yaw
            pitchDegrees = pitch - first.pitch
        }
        calibrationSamples.append((time, yaw, pitch))
        while calibrationSamples.count > 1, time - calibrationSamples[0].time > 0.85 {
            calibrationSamples.removeFirst()
        }
        guard let first = calibrationSamples.first else { return }
        let duration = time - first.time
        calibrationProgress = min(0.95, duration / 0.65)
        let yaws = calibrationSamples.map(\.yaw)
        let pitches = calibrationSamples.map(\.pitch)
        let stable = (yaws.max()! - yaws.min()! <= 4.5)
            && (pitches.max()! - pitches.min()! <= 4.5)
            && abs(yaw - first.yaw) <= 2.5 && abs(pitch - first.pitch) <= 2.5
        guard stable else { calibrationProgress = 0; return }
        guard duration >= 0.65, calibrationSamples.count >= 4 else { return }
        baselineYaw = yaws.reduce(0, +) / Double(yaws.count)
        baselinePitch = pitches.reduce(0, +) / Double(pitches.count)
        isCalibrated = true
        calibrationProgress = 1
        yawDegrees = yaw - baselineYaw
        pitchDegrees = pitch - baselinePitch
        calibrationSamples.removeAll()
        yawQuietSince = time
        lastNeutralTime = time
    }
}

/// Temporary inactivity (including the first permission alert) pauses actions,
/// while an actual background transition ends the explicit enable request.
struct HeadMotionActivityGate {
    private(set) var wantsUpdates = false
    private(set) var acceptsSamples = false

    mutating func start() { wantsUpdates = true; acceptsSamples = true }
    mutating func resignActive() { acceptsSamples = false }
    mutating func becomeActive() -> Bool {
        acceptsSamples = wantsUpdates
        return wantsUpdates
    }
    mutating func stop() { wantsUpdates = false; acceptsSamples = false }
}

#if !HEAD_GESTURE_TESTS
import Combine
@preconcurrency import CoreMotion
import UIKit

@MainActor
final class HeadMotion: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var isCalibrated = false
    @Published private(set) var calibrationProgress = 0.0
    @Published private(set) var yawDegrees = 0.0
    @Published private(set) var pitchDegrees = 0.0
    @Published private(set) var rawYawDegrees = 0.0
    @Published private(set) var rawPitchDegrees = 0.0
    @Published private(set) var rawRollDegrees = 0.0
    @Published private(set) var samplesPerSecond = 0.0
    @Published private(set) var status = "Head controls off"
    @Published private(set) var selectedPocket: ThoughtPocket = .now
    @Published var turnThresholdDegrees: Double = 12 {
        didSet {
            let clamped = HeadGestureState.clampedThreshold(turnThresholdDegrees)
            if clamped != turnThresholdDegrees { turnThresholdDegrees = clamped }
            UserDefaults.standard.set(clamped, forKey: "Orbit.headTurnThreshold")
            tuningChanged()
        }
    }
    @Published var reverseTurns = false {
        didSet {
            UserDefaults.standard.set(reverseTurns, forKey: "Orbit.headReverseTurns")
            tuningChanged()
        }
    }
    @Published var reverseNod = false {
        didSet {
            UserDefaults.standard.set(reverseNod, forKey: "Orbit.headReverseNod")
            tuningChanged()
        }
    }

    var onPocketChange: ((ThoughtPocket) -> Void)?
    /// Playback only. This callback must never start recording.
    var onNod: (() -> Void)?

    private var manager = CMHeadphoneMotionManager()
    private var detector = HeadGestureState()
    private var activityGate = HeadMotionActivityGate()
    private var runID = UUID()
    private var startedAt = 0.0
    private var lastSampleReceived: TimeInterval?
    private var lastPublishedAt = 0.0
    private var rateWindowStart: TimeInterval?
    private var rateWindowCount = 0
    private var awaitingAuthorization = false
    private var watchdog: Task<Void, Never>?
    private var lifecycleObservers: Set<AnyCancellable> = []

    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "Orbit.headTurnThreshold") != nil {
            turnThresholdDegrees = HeadGestureState.clampedThreshold(defaults.double(forKey: "Orbit.headTurnThreshold"))
        }
        reverseTurns = defaults.bool(forKey: "Orbit.headReverseTurns")
        reverseNod = defaults.bool(forKey: "Orbit.headReverseNod")
        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isEnabled else { return }
                    self.activityGate.resignActive()
                    self.status = "Head controls paused while the app is inactive."
                }
            }.store(in: &lifecycleObservers)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.activityGate.becomeActive() else { return }
                    self.resetCenter()
                    self.startedAt = ProcessInfo.processInfo.systemUptime
                    self.lastSampleReceived = nil
                    self.checkStream()
                    if self.isEnabled && !self.manager.isDeviceMotionActive { self.startStreaming() }
                }
            }.store(in: &lifecycleObservers)
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isEnabled else { return }
                    self.finish("Head controls paused. Enable again when you're ready.")
                }
            }.store(in: &lifecycleObservers)
    }

    deinit {
        watchdog?.cancel()
        manager.stopDeviceMotionUpdates()
    }

    /// Called only by an explicit Enable button. It never uses phone motion.
    func start() {
        guard !isEnabled else { return }
        guard UIApplication.shared.applicationState == .active else {
            status = "Open the app to enable head controls."
            return
        }
        guard checkAuthorization() else { return }
        manager = CMHeadphoneMotionManager()
        guard manager.isDeviceMotionAvailable else {
            status = "Headphone motion unavailable. Connect and wear compatible AirPods, then try again."
            return
        }
        resetCenter()
        isEnabled = true
        activityGate.start()
        awaitingAuthorization = CMHeadphoneMotionManager.authorizationStatus() == .notDetermined
        status = awaitingAuthorization ? "Allow Motion access when asked, then look straight ahead."
            : "Waiting for headphone motion…"
        startedAt = ProcessInfo.processInfo.systemUptime
        lastSampleReceived = nil
        startStreaming()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.isEnabled else { return }
                self.checkStream()
            }
        }
    }

    private func startStreaming() {
        runID = UUID()
        let currentRun = runID
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            let reading = motion.map { ($0.attitude.yaw, $0.attitude.pitch, $0.attitude.roll, $0.timestamp) }
            let errorMessage = error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, self.isEnabled, self.runID == currentRun else { return }
                if let errorMessage {
                    self.finish("Headphone motion stopped: \(errorMessage)")
                } else if let reading {
                    self.consume(yaw: reading.0, pitch: reading.1, roll: reading.2, timestamp: reading.3)
                }
            }
        }
    }

    func stop() { finish("Head controls off") }

    func recenter() {
        guard isEnabled else {
            status = "Enable head controls before setting your center."
            return
        }
        resetCenter()
    }

    private func tuningChanged() {
        if isEnabled { resetCenter() }
    }

    private func resetCenter() {
        detector = HeadGestureState(turnThresholdDegrees: turnThresholdDegrees)
        isCalibrated = false
        calibrationProgress = 0
        yawDegrees = 0
        pitchDegrees = 0
        rateWindowStart = nil
        rateWindowCount = 0
        samplesPerSecond = 0
        status = "Look straight ahead and hold still briefly to set your center."
        // No playback callback until valid, active samples earn calibration.
    }

    private func consume(yaw: Double, pitch: Double, roll: Double, timestamp: TimeInterval) {
        guard activityGate.acceptsSamples, UIApplication.shared.applicationState == .active else { return }
        guard yaw.isFinite, pitch.isFinite, roll.isFinite, timestamp.isFinite else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lastSampleReceived = now
        awaitingAuthorization = false
        if rateWindowStart == nil { rateWindowStart = timestamp; rateWindowCount = 0 }
        rateWindowCount += 1
        if let rateWindowStart, timestamp - rateWindowStart >= 1 {
            samplesPerSecond = Double(max(0, rateWindowCount - 1)) / (timestamp - rateWindowStart)
            self.rateWindowStart = timestamp
            rateWindowCount = 1
        }
        // CMAttitude reports radians in the headphone coordinate frame, not the
        // phone's UI orientation. The live raw axes and reversal settings allow
        // the wearer to verify direction; no hardware-specific sign is asserted.
        let update = detector.consume(yaw: yaw * 180 / .pi * (reverseTurns ? 1 : -1),
                                      pitch: pitch * 180 / .pi * (reverseNod ? 1 : -1), at: timestamp)
        let justCalibrated = !isCalibrated && detector.isCalibrated
        isCalibrated = detector.isCalibrated
        calibrationProgress = detector.calibrationProgress
        if justCalibrated {
            selectedPocket = .now
            onPocketChange?(.now)
        }
        let newStatus = isCalibrated ? "Ready · turn \(Int(turnThresholdDegrees.rounded()))° and hold briefly · nod to replay"
            : "Motion received · look straight ahead and hold still briefly."
        if status != newStatus { status = newStatus }
        if now - lastPublishedAt >= 0.08 {
            yawDegrees = detector.yawDegrees
            pitchDegrees = detector.pitchDegrees
            rawYawDegrees = yaw * 180 / .pi
            rawPitchDegrees = pitch * 180 / .pi
            rawRollDegrees = roll * 180 / .pi
            lastPublishedAt = now
        }
        if let pocket = update.pocket {
            selectedPocket = pocket
            onPocketChange?(pocket)
        }
        if update.didNod { onNod?() }
    }

    @discardableResult
    private func checkAuthorization() -> Bool {
        switch CMHeadphoneMotionManager.authorizationStatus() {
        case .denied:
            finish("Motion access denied. Allow Motion & Fitness access in Settings, then try again.")
            return false
        case .restricted:
            finish("Motion access is restricted on this device.")
            return false
        default: return true
        }
    }

    private func checkStream() {
        guard checkAuthorization(), isEnabled, activityGate.acceptsSamples,
              UIApplication.shared.applicationState == .active else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if CMHeadphoneMotionManager.authorizationStatus() == .notDetermined {
            // The user's permission decision has no arbitrary timeout.
            status = "Allow Motion access when asked, then look straight ahead."
            return
        }
        if awaitingAuthorization {
            awaitingAuthorization = false
            startedAt = now
        }
        if let lastSampleReceived, now - lastSampleReceived > 3 {
            finish("Headphone motion lost. Reconnect and wear your AirPods, then enable again.")
        } else if lastSampleReceived == nil, now - startedAt > 10 {
            finish("No headphone motion received. Wear your AirPods, check motion access, then try again.")
        }
    }

    private func finish(_ message: String) {
        activityGate.stop()
        runID = UUID()
        manager.stopDeviceMotionUpdates()
        watchdog?.cancel()
        watchdog = nil
        isEnabled = false
        isCalibrated = false
        calibrationProgress = 0
        yawDegrees = 0
        pitchDegrees = 0
        rawYawDegrees = 0
        rawPitchDegrees = 0
        rawRollDegrees = 0
        samplesPerSecond = 0
        status = message
        detector = HeadGestureState(turnThresholdDegrees: turnThresholdDegrees)
    }
}
#endif
