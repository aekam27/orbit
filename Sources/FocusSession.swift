import AVFoundation
import Combine
import Foundation
import MediaPlayer
import UIKit

enum Soundscape: String, CaseIterable, Identifiable {
    case brown, rain, ocean

    var id: String { rawValue }

    var title: String {
        switch self {
        case .brown: return "Deep noise"
        case .rain: return "Soft rain"
        case .ocean: return "Ocean tide"
        }
    }

    var subtitle: String {
        switch self {
        case .brown: return "Warm, steady, grounding"
        case .rain: return "A soft veil of rainfall"
        case .ocean: return "Slow waves, open space"
        }
    }

    var symbol: String {
        switch self {
        case .brown: return "waveform"
        case .rain: return "cloud.rain.fill"
        case .ocean: return "water.waves"
        }
    }
}

enum SessionPhase: String {
    case idle, running, paused, finished
}

/// All playback is local. iOS supplies the output route; no private AirPods APIs
/// or Bluetooth scanning are used.
@MainActor
final class FocusSession: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var selectedMinutes: Int = 25 {
        didSet {
            let bounded = min(120, max(1, selectedMinutes))
            if selectedMinutes != bounded { selectedMinutes = bounded }
            defaults.set(bounded, forKey: Keys.minutes)
            if selectedMinutes != oldValue { prepareNextSessionIfFinished() }
            if phase == .idle {
                clock.reset(duration: TimeInterval(bounded * 60))
                remainingSeconds = bounded * 60
            }
        }
    }
    @Published var selectedSound: Soundscape = .brown {
        didSet {
            defaults.set(selectedSound.rawValue, forKey: Keys.sound)
            if selectedSound != oldValue { prepareNextSessionIfFinished() }
        }
    }
    @Published var intention: String = "" {
        didSet {
            defaults.set(String(intention.prefix(200)), forKey: Keys.intention)
            if intention != oldValue { prepareNextSessionIfFinished() }
        }
    }
    @Published var volume: Double = 0.35 {
        didSet {
            let bounded = volume.isFinite ? min(1, max(0, volume)) : 0.35
            if volume != bounded { volume = bounded }
            defaults.set(bounded, forKey: Keys.volume)
            player?.volume = Float(bounded)
            chimePlayer?.volume = Float(bounded * (isTestingSound ? 1 : 0.65))
        }
    }

    @Published private(set) var phase: SessionPhase = .idle
    @Published private(set) var remainingSeconds: Int = 25 * 60
    @Published private(set) var routeName: String = "iPhone speaker"
    @Published private(set) var headphoneRequest: HeadphonePolicy.Request?
    @Published private(set) var headphonesConnected: Bool = false
    @Published private(set) var todayMinutes: Int = 0
    @Published private(set) var completedSessions: Int = 0
    @Published private(set) var statusMessage: String?
    @Published private(set) var isTestingSound = false

    /// Checks the actual installed bundle without opening an output device.
    /// Resource packaging failures must be visible before a session starts.
    var missingSoundNames: [String] {
        (Soundscape.allCases.map(\.rawValue) + ["chime"]).filter { soundURL(named: $0) == nil }
    }

    var progress: Double {
        guard phase != .idle else { return 0 }
        return clock.progress(at: uptime)
    }

    var clockText: String {
        String(format: "%02d:%02d", remainingSeconds / 60, remainingSeconds % 60)
    }

    var isActive: Bool { phase == .running || phase == .paused }
    var canStart: Bool { headphonesConnected && !isActive }
    var isSoundPlaying: Bool { player?.isPlaying == true || chimePlayer?.isPlaying == true }

    private enum Keys {
        static let minutes = "maxfocus.minutes"
        static let sound = "maxfocus.sound"
        static let intention = "maxfocus.intention"
        static let volume = "maxfocus.volume"
        static let history = "maxfocus.history.v1"
    }

    private struct Completion: Codable {
        let date: Date
        let minutes: Int
    }

    private let defaults: UserDefaults
    private let audioSession = AVAudioSession.sharedInstance()
    private var clock = SessionClock()
    private var player: AVAudioPlayer?
    private var chimePlayer: AVAudioPlayer?
    private var ticker: Timer?
    private var observations: [NSObjectProtocol] = []
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var previousRemoteAvailability: [(MPRemoteCommand, Bool)] = []
    private var sessionMinutes = 25
    private var sessionSound: Soundscape = .brown
    private var sessionIntention = ""
    private var history: [Completion] = []
    private var completionRecorded = false
    private var isInterrupted = false
    private var ownsAudioSession = false
    private var ownsNowPlaying = false
    #if targetEnvironment(macCatalyst)
    private var macRouteMonitor: MacAudioRouteMonitor?
    #endif
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    override convenience init() {
        self.init(defaults: .standard)
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        super.init()
        if defaults.object(forKey: Keys.minutes) != nil {
            selectedMinutes = min(120, max(1, defaults.integer(forKey: Keys.minutes)))
        }
        if let raw = defaults.string(forKey: Keys.sound), let sound = Soundscape(rawValue: raw) {
            selectedSound = sound
        }
        intention = String((defaults.string(forKey: Keys.intention) ?? "").prefix(200))
        if defaults.object(forKey: Keys.volume) != nil {
            let saved = defaults.double(forKey: Keys.volume)
            volume = saved.isFinite ? min(1, max(0, saved)) : 0.35
        }
        if let data = defaults.data(forKey: Keys.history),
           let saved = try? JSONDecoder().decode([Completion].self, from: data) {
            history = saved.filter { (1...120).contains($0.minutes) }
        }
        clock.reset(duration: TimeInterval(selectedMinutes * 60))
        remainingSeconds = selectedMinutes * 60
        refreshStats()
        refreshRoute()
        if !missingSoundNames.isEmpty {
            statusMessage = "Drift's audio files are missing from this installation. Install the updated Orbit app."
        }
        observeAudioSession()
        #if targetEnvironment(macCatalyst)
        macRouteMonitor = MacAudioRouteMonitor { [weak self] in
            guard let self else { return }
            self.refreshRoute(disconnected: true)
            let wasPlayingCue = self.chimePlayer != nil
            let wasTesting = self.isTestingSound
            self.stopChime()
            self.pause(message: "Mac audio output changed. Select your headphones, then tap Resume.")
            if wasPlayingCue { self.deactivateAudioSession() }
            if wasTesting { self.statusMessage = "Sound check stopped because the audio output changed." }
        }
        #endif
    }

    deinit {
        ticker?.invalidate()
        for observation in observations { NotificationCenter.default.removeObserver(observation) }
        for (command, target) in remoteTargets { command.removeTarget(target) }
    }

    func start() {
        guard !isActive else { return }
        guard soundURL(named: selectedSound.rawValue) != nil else {
            statusMessage = "This installation is missing the \(selectedSound.title) sound. Install the updated Orbit app."
            return
        }
        if chimePlayer != nil {
            stopChime()
            deactivateAudioSession()
        }
        refreshRoute()
        guard headphonesConnected else {
            statusMessage = confirmationHint ?? "Connect your AirPods or headphones and select them as the audio output."
            return
        }
        guard !isInterrupted else {
            statusMessage = "Wait for the call or audio interruption to end, then try again."
            return
        }
        do {
            try activateAudioSession()
            refreshRoute()
            guard headphonesConnected else {
                deactivateAudioSession()
                statusMessage = "Select your headphones as the audio output, then try again."
                return
            }
            guard let url = soundURL(named: selectedSound.rawValue) else {
                throw PlaybackError.missingSound
            }
            let nextPlayer = try AVAudioPlayer(contentsOf: url)
            // Every source is exactly one minute. This is the actual cutoff,
            // independent of foreground timers or app suspension.
            guard abs(nextPlayer.duration - 60) < 0.01 else {
                throw PlaybackError.invalidDuration
            }
            nextPlayer.numberOfLoops = selectedMinutes - 1
            nextPlayer.volume = Float(volume)
            nextPlayer.delegate = self
            guard nextPlayer.prepareToPlay() else { throw PlaybackError.cannotPlay }
            player = nextPlayer
            guard nextPlayer.play() else { throw PlaybackError.cannotPlay }
            sessionMinutes = selectedMinutes
            sessionSound = selectedSound
            sessionIntention = String(intention.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
            completionRecorded = false
            clock.start(duration: TimeInterval(sessionMinutes * 60), at: uptime)
            remainingSeconds = sessionMinutes * 60
            phase = .running
            statusMessage = volume == 0 ? "The soundscape is muted. Raise Drift's volume to hear it." : nil
            startTicker()
            updateNowPlaying()
        } catch {
            player?.stop()
            player = nil
            deactivateAudioSession()
            statusMessage = "Couldn't start the soundscape. \(error.localizedDescription)"
        }
    }

    func pause() {
        pause(message: nil)
    }

    /// An explicit, finite three-second check. This never changes the system
    /// volume or output route, and it doesn't add a completed focus session.
    func testSound() {
        guard !isInterrupted else {
            statusMessage = "Wait for the call or audio interruption to end, then try the sound check."
            return
        }
        refreshRoute()
        guard headphonesConnected else {
            statusMessage = confirmationHint ?? "Select your headphones as the audio output before testing the sound."
            return
        }
        guard volume > 0 else {
            statusMessage = "Drift's volume is zero. Raise it before testing the sound."
            return
        }
        guard let url = soundURL(named: "chime") else {
            statusMessage = "This installation is missing the sound check. Install the updated Orbit app."
            return
        }
        suspendForOtherAudio()
        do {
            try activateAudioSession()
            refreshRoute()
            guard headphonesConnected else {
                deactivateAudioSession()
                statusMessage = "Select your headphones as the audio output, then try the sound check again."
                return
            }
            let cue = try AVAudioPlayer(contentsOf: url)
            guard cue.duration > 0, cue.duration <= 3.1 else { throw PlaybackError.invalidDuration }
            cue.numberOfLoops = 0
            cue.volume = Float(volume)
            cue.delegate = self
            guard cue.prepareToPlay() else { throw PlaybackError.cannotPlay }
            chimePlayer = cue
            isTestingSound = true
            guard cue.play() else { throw PlaybackError.cannotPlay }
            statusMessage = "Playing a three-second sound check through \(routeName)."
        } catch {
            stopChime()
            deactivateAudioSession()
            statusMessage = "Couldn't play the sound check. \(error.localizedDescription)"
        }
    }

    func stopSoundCheck() {
        guard isTestingSound else { return }
        stopChime()
        deactivateAudioSession()
        statusMessage = "Sound check stopped."
    }

    /// A mode handoff preserves the timer but releases global playback controls.
    /// Call before voice capture, note playback, or MusicKit starts using audio.
    func suspendForOtherAudio() {
        pause(message: nil)
        stopChime()
        deactivateAudioSession()
        clearNowPlaying()
    }

    func resume() {
        guard phase == .paused else { return }
        if chimePlayer != nil {
            stopChime()
            deactivateAudioSession()
        }
        refreshRoute()
        guard headphonesConnected else {
            statusMessage = confirmationHint ?? "Reconnect your headphones before resuming."
            return
        }
        guard !isInterrupted else {
            statusMessage = "Wait for the call or audio interruption to end, then resume."
            return
        }
        guard let player else {
            end()
            statusMessage = "The audio system was reset. Start a new session when you're ready."
            return
        }
        do {
            try activateAudioSession()
            refreshRoute()
            guard headphonesConnected else {
                deactivateAudioSession()
                statusMessage = "Select your headphones as the audio output before resuming."
                return
            }
            guard player.play() else { throw PlaybackError.cannotPlay }
            clock.resume(at: uptime)
            phase = .running
            statusMessage = volume == 0 ? "The soundscape is muted. Raise Drift's volume to hear it." : nil
            startTicker()
            updateNowPlaying()
        } catch {
            deactivateAudioSession()
            statusMessage = "Couldn't resume playback. \(error.localizedDescription)"
        }
    }

    func end() {
        stopTicker()
        player?.stop()
        player = nil
        stopChime()
        clock.reset(duration: TimeInterval(selectedMinutes * 60))
        remainingSeconds = selectedMinutes * 60
        phase = .idle
        completionRecorded = false
        statusMessage = nil
        clearNowPlaying()
        updateRemoteAvailability()
        deactivateAudioSession()
        refreshStats()
    }

    func dismissStatus() {
        statusMessage = nil
    }

    private func prepareNextSessionIfFinished() {
        guard phase == .finished else { return }
        stopChime()
        deactivateAudioSession()
        clock.reset(duration: TimeInterval(selectedMinutes * 60))
        remainingSeconds = selectedMinutes * 60
        completionRecorded = false
        phase = .idle
    }

    private func pause(message: String?) {
        guard phase == .running else { return }
        player?.pause()
        clock.pause(at: uptime)
        remainingSeconds = clock.remaining(at: uptime)
        phase = .paused
        stopTicker()
        if let message { statusMessage = message }
        updateNowPlaying()
        deactivateAudioSession()
    }

    private func complete() {
        guard isActive, !completionRecorded else { return }
        completionRecorded = true
        player?.stop()
        player = nil
        stopTicker()
        clock.finish()
        remainingSeconds = 0
        phase = .finished
        history.append(Completion(date: Date(), minutes: sessionMinutes))
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: Keys.history)
        }
        refreshStats()
        clearNowPlaying()
        updateRemoteAvailability()
        refreshRoute()
        playFinishCueIfPossible()
    }

    private func startTicker() {
        stopTicker()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func tick() {
        guard phase == .running else { return }
        refreshRoute()
        guard headphonesConnected else {
            pause(message: "Headphones disconnected. Reconnect, then tap Resume when you're ready.")
            return
        }
        // A running UI must reflect real audio. Some route/engine failures can
        // stop the player before an interruption notification is delivered.
        guard player?.isPlaying == true else {
            pause(message: "Sound playback stopped. Tap Resume to restart the audio and timer.")
            return
        }
        let seconds = clock.remaining(at: uptime)
        if remainingSeconds != seconds {
            remainingSeconds = seconds
            updateNowPlaying()
        }
        // Completion comes from AVAudioPlayer's finite playback delegate, not a
        // UI timer that can be delayed while the phone is locked.
        refreshStats()
    }

    private func activateAudioSession() throws {
        try audioSession.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try audioSession.setActive(true)
        ownsAudioSession = true
    }

    private func deactivateAudioSession() {
        guard ownsAudioSession else { return }
        try? audioSession.setActive(false, options: [.notifyOthersOnDeactivation])
        ownsAudioSession = false
    }

    private var confirmationHint: String? {
        guard let request = headphoneRequest else { return nil }
        return "Confirm that \(request.name) is a pair of headphones before playing audio."
    }

    func confirmHeadphones(_ request: HeadphonePolicy.Request) {
        HeadphoneRoute.confirm(request)
        refreshRoute()
        statusMessage = headphonesConnected ? nil : "Audio output changed. Check your headphones again."
    }

    private func refreshRoute(disconnected: Bool = false) {
        let (displayName, access) = HeadphoneRoute.read(disconnected: disconnected)
        let eligible = access == .ready
        let request: HeadphonePolicy.Request?
        if case .ask(let pending) = access { request = pending } else { request = nil }
        if headphoneRequest != request { headphoneRequest = request }
        if headphonesConnected != eligible {
            headphonesConnected = eligible
            updateRemoteAvailability()
        }
        if routeName != displayName { routeName = displayName }
    }

    private func refreshStats() {
        let calendar = Calendar.current
        let minutes = history.filter { calendar.isDateInToday($0.date) }.reduce(0) { $0 + $1.minutes }
        if todayMinutes != minutes { todayMinutes = minutes }
        if completedSessions != history.count { completedSessions = history.count }
    }

    private func observeAudioSession() {
        let center = NotificationCenter.default
        observations.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            let rawReason = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
            Task { @MainActor [weak self] in
                guard let self else { return }
                let oldDeviceLeft = rawReason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
                    || rawReason == AVAudioSession.RouteChangeReason.noSuitableRouteForCategory.rawValue
                self.refreshRoute(disconnected: oldDeviceLeft)
                if oldDeviceLeft || !self.headphonesConnected {
                    let wasPlayingCue = self.chimePlayer != nil
                    let wasTesting = self.isTestingSound
                    self.stopChime()
                    self.pause(message: "Audio output changed. Reconnect your headphones, then tap Resume.")
                    if wasPlayingCue { self.deactivateAudioSession() }
                    if wasTesting { self.statusMessage = "Sound check stopped because the audio output changed." }
                }
            }
        })
        observations.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            let rawType = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
            Task { @MainActor [weak self] in
                guard let self, let rawType, let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
                self.isInterrupted = type == .began
                if type == .began {
                    let wasPlayingCue = self.chimePlayer != nil
                    let wasTesting = self.isTestingSound
                    self.stopChime()
                    self.pause(message: "Audio was interrupted. Tap Resume when you're ready.")
                    if wasPlayingCue { self.deactivateAudioSession() }
                    if wasTesting { self.statusMessage = "Sound check was interrupted. Try again when the interruption ends." }
                }
                self.updateRemoteAvailability()
                // Explicit user action is always required after an interruption.
            }
        })
        observations.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let hadSession = self.isActive
                self.end()
                self.isInterrupted = false
                self.refreshRoute(disconnected: true)
                if hadSession { self.statusMessage = "The audio system restarted. Start a new session when you're ready." }
            }
        })
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.significantTimeChangeNotification] {
            observations.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshRoute()
                    self?.refreshStats()
                    self?.tick()
                }
            })
        }
    }

    private func soundURL(named name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Audio")
            ?? Bundle.main.url(forResource: name, withExtension: "wav")
    }

    private func playFinishCueIfPossible() {
        guard ownsAudioSession, headphonesConnected, !isInterrupted, volume > 0, let url = soundURL(named: "chime") else {
            deactivateAudioSession()
            return
        }
        do {
            let cue = try AVAudioPlayer(contentsOf: url)
            cue.volume = Float(volume * 0.65)
            cue.delegate = self
            chimePlayer = cue
            if !cue.play() {
                chimePlayer = nil
                deactivateAudioSession()
            }
        } catch {
            chimePlayer = nil
            deactivateAudioSession()
        }
    }

    private func stopChime() {
        chimePlayer?.stop()
        chimePlayer = nil
        isTestingSound = false
    }

    private func configureRemoteCommands() {
        guard remoteTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        previousRemoteAvailability = [
            center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
            center.stopCommand, center.changePlaybackPositionCommand,
            center.skipForwardCommand, center.skipBackwardCommand,
            center.nextTrackCommand, center.previousTrackCommand
        ].map { ($0, $0.isEnabled) }
        remoteTargets.append((center.playCommand, center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.ownsNowPlaying else { return }
                self.resume()
            }
            return .success
        }))
        remoteTargets.append((center.pauseCommand, center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.ownsNowPlaying else { return }
                self.pause()
            }
            return .success
        }))
        remoteTargets.append((center.togglePlayPauseCommand, center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.ownsNowPlaying else { return }
                if self.phase == .running { self.pause() }
                else if self.phase == .paused { self.resume() }
            }
            return .success
        }))
        remoteTargets.append((center.stopCommand, center.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.ownsNowPlaying else { return }
                self.end()
            }
            return .success
        }))
        center.changePlaybackPositionCommand.isEnabled = false
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        updateRemoteAvailability()
    }

    private func updateRemoteAvailability() {
        guard ownsNowPlaying else { return }
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = phase == .paused && headphonesConnected && !isInterrupted
        center.pauseCommand.isEnabled = phase == .running
        center.togglePlayPauseCommand.isEnabled = isActive
        center.stopCommand.isEnabled = isActive
    }

    private func updateNowPlaying() {
        guard isActive else { return }
        let elapsed = clock.elapsed(at: uptime)
        ownsNowPlaying = true
        configureRemoteCommands()
        updateRemoteAvailability()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: sessionIntention.isEmpty ? "Focus session" : sessionIntention,
            MPMediaItemPropertyArtist: "Orbit · \(sessionSound.title)",
            MPMediaItemPropertyPlaybackDuration: TimeInterval(sessionMinutes * 60),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: phase == .running ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyIsLiveStream: false
        ]
    }

    private func clearNowPlaying() {
        guard ownsNowPlaying else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        ownsNowPlaying = false
        for (command, target) in remoteTargets { command.removeTarget(target) }
        remoteTargets.removeAll()
        for (command, enabled) in previousRemoteAvailability { command.isEnabled = enabled }
        previousRemoteAvailability.removeAll()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identifier = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let cue = self.chimePlayer, ObjectIdentifier(cue) == identifier {
                let wasTesting = self.isTestingSound
                self.chimePlayer = nil
                self.isTestingSound = false
                self.deactivateAudioSession()
                if wasTesting {
                    self.statusMessage = flag ? "Sound check finished." : "The sound check stopped before it finished."
                }
            } else if let active = self.player, ObjectIdentifier(active) == identifier {
                if flag { self.complete() }
                else {
                    self.end()
                    self.statusMessage = "Playback ended unexpectedly. Your session wasn't added to your total."
                }
            }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let identifier = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let cue = self.chimePlayer, ObjectIdentifier(cue) == identifier {
                let wasTesting = self.isTestingSound
                self.stopChime()
                self.deactivateAudioSession()
                if wasTesting { self.statusMessage = "The sound check couldn't be decoded. Install the updated Orbit app." }
            } else if let active = self.player, ObjectIdentifier(active) == identifier {
                self.end()
                self.statusMessage = "The soundscape couldn't be played. Please start a new session."
            }
        }
    }

    private enum PlaybackError: LocalizedError {
        case missingSound, invalidDuration, cannotPlay

        var errorDescription: String? {
            switch self {
            case .missingSound: return "The bundled audio file is missing."
            case .invalidDuration: return "The bundled audio has an unexpected duration."
            case .cannotPlay: return "The audio system couldn't begin playback."
            }
        }
    }
}
