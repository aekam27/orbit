import SwiftUI
import AVFoundation
import UIKit

enum ThoughtPocket: String, Codable, CaseIterable, Identifiable {
    case ideas, now, later

    var id: String { rawValue }
    var title: String {
        switch self {
        case .ideas: return "Ideas"
        case .now: return "Now"
        case .later: return "Later"
        }
    }
    var subtitle: String {
        switch self {
        case .ideas: return "Catch a spark"
        case .now: return "Keep it close"
        case .later: return "Free your mind"
        }
    }
    var symbol: String {
        switch self {
        case .ideas: return "sparkles"
        case .now: return "circle.inset.filled"
        case .later: return "moon.stars"
        }
    }
    /// Simple stereo placement, relative to the listener's headphones.
    var pan: Float {
        switch self {
        case .ideas: return -0.75
        case .now: return 0
        case .later: return 0.75
        }
    }
}

struct Thought: Identifiable, Codable {
    var id: UUID
    var pocket: ThoughtPocket
    var title: String
    var createdAt: Date
    var duration: TimeInterval
    /// A nil filename denotes a text note. Text remains in `title`.
    var audioFilename: String?
}

/// Explicit, short voice capture and a private, local collection of thoughts.
/// The owner must stop other app audio before starting capture or playback.
@MainActor
final class ThoughtVault: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    @Published var selectedPocket: ThoughtPocket = .now
    @Published private(set) var thoughts: [Thought] = []
    @Published private(set) var isRecording = false
    @Published private(set) var isPlaying = false
    @Published private(set) var recordingSeconds = 0
    @Published private(set) var playingID: UUID?
    @Published private(set) var statusMessage: String?

    private let fileManager = FileManager.default
    private lazy var speech: AVSpeechSynthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
        return synthesizer
    }()
    private var currentUtterance: AVSpeechUtterance?
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var recordingTimer: Timer?
    private var draft: Thought?
    private var recordingUptime: TimeInterval?
    private var permissionRequest: UUID?
    private var storageDirectory: URL?
    private let storageOverride: URL?
    private var indexURL: URL? { storageDirectory?.appendingPathComponent("thoughts.json") }
    private var storageReady = false
    private var ownsAudioSession = false
    private var isHeadphoneAnnouncement = false

    init(storageOverride: URL? = nil) {
        self.storageOverride = storageOverride
        super.init()
        prepareStorage()
        let center = NotificationCenter.default
        #if targetEnvironment(macCatalyst)
        center.addObserver(self, selector: #selector(macOutputChanged), name: .orbitMacOutputChanged, object: nil)
        #endif
        center.addObserver(self, selector: #selector(audioInterrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(audioRouteChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(mediaServicesReset), name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        center.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        recordingTimer?.invalidate()
    }

    func thoughts(in pocket: ThoughtPocket) -> [Thought] {
        thoughts.filter { $0.pocket == pocket }.sorted { $0.createdAt > $1.createdAt }
    }

    func fileURL(for thought: Thought) -> URL? {
        guard let filename = thought.audioFilename, isSafeAudioFilename(filename),
              let url = storageDirectory?.appendingPathComponent(filename),
              fileManager.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// This is the only entry point that asks for microphone access or starts recording.
    func record() async {
        guard !isRecording, permissionRequest == nil else { return }
        guard storageReady, let directory = storageDirectory else {
            statusMessage = "The thought library is unavailable. Your existing files have been kept."
            return
        }
        stopPlayback()
        let requestID = UUID()
        permissionRequest = requestID
        let granted = await AVAudioApplication.requestRecordPermission()
        guard permissionRequest == requestID else { return }
        // A permission alert may still be dismissing when its completion arrives.
        for _ in 0..<5 where UIApplication.shared.applicationState != .active {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard permissionRequest == requestID else { return }
        permissionRequest = nil
        guard granted else {
            statusMessage = "Microphone access is off. You can still type a thought, or allow the microphone in Settings."
            return
        }
        guard UIApplication.shared.applicationState == .active, !Task.isCancelled else {
            statusMessage = "Tap Record again while Orbit is open to capture a thought."
            return
        }

        let id = UUID()
        let createdAt = Date()
        let filename = id.uuidString + ".m4a"
        let url = directory.appendingPathComponent(filename)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
            ownsAudioSession = true
            // A preference keeps connected AirPods usable without forcing output to the speaker.
            // Catalyst uses the user's chosen system input device.
            #if !targetEnvironment(macCatalyst)
            if let bluetooth = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
                try session.setPreferredInput(bluetooth)
            }
            #endif
            let nextRecorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                AVEncoderBitRateKey: 96_000
            ])
            nextRecorder.delegate = self
            guard nextRecorder.prepareToRecord() else { throw VaultError.recordingUnavailable }
            try protectFile(at: url)
            guard nextRecorder.record(forDuration: 60) else { throw VaultError.recordingUnavailable }
            recorder = nextRecorder
            draft = Thought(id: id, pocket: selectedPocket, title: recordingTitle(pocket: selectedPocket, date: createdAt), createdAt: createdAt, duration: 0, audioFilename: filename)
            recordingUptime = ProcessInfo.processInfo.systemUptime
            recordingSeconds = 0
            isRecording = true
            statusMessage = nil
            recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.updateRecordingTime() }
            }
        } catch {
            recorder = nil
            draft = nil
            recordingUptime = nil
            releaseAudioSession()
            statusMessage = "Recording could not start: \(error.localizedDescription)"
        }
    }

    func stopRecording() {
        permissionRequest = nil
        finishRecording()
    }

    func cancelRecording() {
        permissionRequest = nil
        guard let current = recorder else { return }
        recorder = nil
        draft = nil
        recordingUptime = nil
        isRecording = false
        recordingSeconds = 0
        recordingTimer?.invalidate()
        recordingTimer = nil
        current.delegate = nil
        current.stop()
        let url = current.url
        releaseAudioSession()
        do {
            if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
            statusMessage = "Recording discarded."
        } catch {
            statusMessage = "Recording stopped, but its file could not be removed: \(error.localizedDescription)"
        }
    }

    func play(_ thought: Thought) {
        playThought(thought, requiresHeadphones: false)
    }

    private func playThought(_ thought: Thought, requiresHeadphones: Bool) {
        guard !isRecording else {
            statusMessage = "Save or discard the recording before playing a thought."
            return
        }
        permissionRequest = nil
        stopPlayback()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            ownsAudioSession = true
            if requiresHeadphones && !headphonesAreConnected { throw VaultError.headphonesUnavailable }
            if thought.audioFilename != nil {
                guard let url = fileURL(for: thought) else { throw VaultError.recordingMissing }
                let nextPlayer = try AVAudioPlayer(contentsOf: url)
                nextPlayer.delegate = self
                nextPlayer.pan = thought.pocket.pan
                nextPlayer.volume = 0.85
                guard nextPlayer.prepareToPlay(), nextPlayer.play() else { throw VaultError.playbackUnavailable }
                player = nextPlayer
            } else {
                let utterance = AVSpeechUtterance(string: thought.title)
                utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.93
                currentUtterance = utterance
                speech.speak(utterance)
            }
            playingID = thought.id
            isPlaying = true
            isHeadphoneAnnouncement = requiresHeadphones
            statusMessage = nil
        } catch {
            stopPlayback()
            statusMessage = "This thought could not play: \(error.localizedDescription)"
        }
    }

    func playLatest() {
        permissionRequest = nil
        guard let latest = thoughts(in: selectedPocket).first else {
            statusMessage = "Add a thought to \(selectedPocket.title) first."
            return
        }
        play(latest)
    }

    /// Call only from an explicitly enabled head-control callback.
    /// Spoken feedback is kept in headphones; touch playback remains available on speakers.
    func announcePocket() {
        let count = thoughts(in: selectedPocket).count
        announceInHeadphones("\(selectedPocket.title), \(count) \(count == 1 ? "thought" : "thoughts")")
    }

    func playLatestFromHeadControl() {
        permissionRequest = nil
        guard headphonesAreConnected else {
            statusMessage = "Connect or confirm your headphones to hear thoughts with head controls."
            return
        }
        guard let latest = thoughts(in: selectedPocket).first else {
            announceInHeadphones("No thoughts in \(selectedPocket.title)")
            return
        }
        playThought(latest, requiresHeadphones: true)
    }

    private var headphonesAreConnected: Bool {
        HeadphoneRoute.read().access == .ready
    }

    #if targetEnvironment(macCatalyst)
    @objc private func macOutputChanged() {
        guard isPlaying || isHeadphoneAnnouncement else { return }
        stopPlayback()
        statusMessage = "Playback stopped because the Mac audio output changed."
    }
    #endif

    private func announceInHeadphones(_ message: String) {
        guard !isRecording else { return }
        permissionRequest = nil
        guard headphonesAreConnected else {
            statusMessage = "Connect or confirm your headphones to hear pocket announcements."
            return
        }
        stopPlayback()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            ownsAudioSession = true
            // Recheck after activation: the route can change while another player releases it.
            guard headphonesAreConnected else {
                releaseAudioSession()
                statusMessage = "Headphones disconnected. Announcement stopped."
                return
            }
            let utterance = AVSpeechUtterance(string: message)
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.93
            utterance.volume = 0.7
            currentUtterance = utterance
            isHeadphoneAnnouncement = true
            isPlaying = true
            playingID = nil
            statusMessage = nil
            speech.speak(utterance)
        } catch {
            stopPlayback()
            statusMessage = "The pocket announcement could not play: \(error.localizedDescription)"
        }
    }

    func stopPlayback() {
        player?.delegate = nil
        player?.stop()
        player = nil
        currentUtterance = nil
        speech.stopSpeaking(at: .immediate)
        playingID = nil
        isPlaying = false
        isHeadphoneAnnouncement = false
        if !isRecording { releaseAudioSession() }
    }

    @discardableResult
    func addText(_ text: String) -> Bool {
        guard storageReady else {
            statusMessage = "The thought library is unavailable. Your existing files have been kept."
            return false
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let thought = Thought(id: UUID(), pocket: selectedPocket, title: trimmed, createdAt: Date(), duration: 0, audioFilename: nil)
        let updated = [thought] + thoughts
        guard saveIndex(updated) else { return false }
        thoughts = updated
        statusMessage = "Saved to \(thought.pocket.title)."
        return true
    }

    /// Update the index atomically. A move never renames or rewrites an audio file.
    func revise(_ original: Thought, title: String, pocket: ThoughtPocket) -> Bool {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { statusMessage = "Enter a thought or recording title."; return false }
        guard storageReady, let index = thoughts.firstIndex(where: { $0.id == original.id }),
              thoughts[index].title == original.title, thoughts[index].pocket == original.pocket else {
            statusMessage = "This thought has changed or was removed. Close the editor and reopen it."
            return false
        }
        var updated = thoughts
        updated[index].pocket = pocket
        updated[index].title = cleaned
        guard saveIndex(updated) else { return false }
        if playingID == original.id { stopPlayback() }
        thoughts = updated
        selectedPocket = pocket
        statusMessage = "Saved to \(pocket.title)."
        return true
    }

    func delete(_ thought: Thought) {
        guard storageReady else {
            statusMessage = "The thought library is unavailable. Your existing files have been kept."
            return
        }
        guard thoughts.contains(where: { $0.id == thought.id }) else { return }
        if playingID == thought.id { stopPlayback() }
        let updated = thoughts.filter { $0.id != thought.id }
        // Commit the new index before removing audio, so a write failure never loses a recording.
        guard saveIndex(updated) else { return }
        thoughts = updated
        if let url = fileURL(for: thought) {
            do { try fileManager.removeItem(at: url) }
            catch {
                statusMessage = "The thought was removed from the list, but its audio file could not be deleted: \(error.localizedDescription)"
                return
            }
        }
        statusMessage = nil
    }

    func dismissStatus() { statusMessage = nil }

    private func updateRecordingTime() {
        guard isRecording else { return }
        recordingSeconds = Int(min(60, currentRecordingDuration))
        if currentRecordingDuration >= 60 { finishRecording(message: "Saved your 60-second thought.") }
    }

    private var currentRecordingDuration: TimeInterval {
        let elapsed = recordingUptime.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0
        return min(60, max(recorder?.currentTime ?? 0, elapsed))
    }

    private func finishRecording(message: String? = nil) {
        guard let current = recorder, var completed = draft else { return }
        let duration = currentRecordingDuration
        recorder = nil
        draft = nil
        recordingUptime = nil
        isRecording = false
        recordingTimer?.invalidate()
        recordingTimer = nil
        current.delegate = nil
        current.stop()
        recordingSeconds = Int(duration)
        releaseAudioSession()
        do {
            // Also validates that the encoder produced an independently playable audio file.
            let validationPlayer = try AVAudioPlayer(contentsOf: current.url)
            guard validationPlayer.duration > 0 else { throw VaultError.recordingEmpty }
            completed.duration = min(60, validationPlayer.duration)
            try protectFile(at: current.url)
            let updated = [completed] + thoughts
            guard saveIndex(updated) else {
                statusMessage = "The recording file was kept on this device, but its library entry could not be saved. Your existing library is unchanged."
                return
            }
            thoughts = updated
            statusMessage = message ?? "Saved to \(completed.pocket.title)."
        } catch {
            statusMessage = "The recording could not be saved to your library. Its file has been kept: \(error.localizedDescription)"
        }
    }

    private func prepareStorage() {
        do {
            let directory: URL
            if let storageOverride {
                directory = storageOverride
            } else {
                let support = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                directory = support.appendingPathComponent("Orbit", isDirectory: true)
            }
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try protectFile(at: directory)
            storageDirectory = directory
            let index = directory.appendingPathComponent("thoughts.json")
            if fileManager.fileExists(atPath: index.path) {
                let decoded = try JSONDecoder().decode([Thought].self, from: Data(contentsOf: index))
                guard Set(decoded.map(\.id)).count == decoded.count,
                      decoded.allSatisfy({ $0.duration.isFinite && $0.duration >= 0 && !$0.title.isEmpty && ($0.audioFilename.map(isSafeAudioFilename) ?? true) }) else {
                    throw VaultError.invalidLibrary
                }
                thoughts = decoded.sorted { $0.createdAt > $1.createdAt }
                if decoded.contains(where: { $0.audioFilename != nil && fileURL(for: $0) == nil }) {
                    statusMessage = "Some recordings are missing from this device. Their library entries have been kept."
                }
            }
            storageReady = true
        } catch {
            storageReady = false
            statusMessage = "Your thought library could not be opened. No existing files were changed: \(error.localizedDescription)"
        }
    }

    @discardableResult
    private func saveIndex(_ entries: [Thought]) -> Bool {
        guard storageReady, let indexURL else { return false }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(entries)
            #if targetEnvironment(macCatalyst)
            try data.write(to: indexURL, options: .atomic)
            #else
            try data.write(to: indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #endif
            return true
        } catch {
            statusMessage = "The change was not saved. Your existing library and audio files have been kept. \(error.localizedDescription)"
            return false
        }
    }

    private func protectFile(at url: URL) throws {
        #if !targetEnvironment(macCatalyst)
        // Permits deliberate playback while locked, after the first device unlock.
        try fileManager.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        #endif
    }

    /// Exercises only a new temporary library. It does not access the user's notes or audio APIs.
    static func persistenceSelfCheck() -> String {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent("OrbitPersistenceCheck-" + UUID().uuidString, isDirectory: true)
        var result: String
        do {
            let first = ThoughtVault(storageOverride: directory)
            guard first.storageReady else { throw PersistenceCheckFailure.failed("temporary library creation") }
            first.selectedPocket = .ideas
            let content = "A small idea, kept on this device."
            guard first.addText(content), first.thoughts.count == 1, let original = first.thoughts.first else {
                throw PersistenceCheckFailure.failed("text save")
            }
            let second = ThoughtVault(storageOverride: directory)
            guard second.storageReady, second.thoughts.count == 1, let restored = second.thoughts.first,
                  restored.id == original.id, restored.title == content, restored.pocket == .ideas,
                  abs(restored.createdAt.timeIntervalSince(original.createdAt)) < 0.001,
                  restored.audioFilename == nil, restored.duration == 0 else {
                throw PersistenceCheckFailure.failed("saved text, pocket, and date reload")
            }
            guard !second.revise(restored, title: "  ", pocket: .now),
                  second.revise(restored, title: "  A revised idea  ", pocket: .later),
                  !second.revise(restored, title: "Stale edit", pocket: .ideas) else {
                throw PersistenceCheckFailure.failed("edit validation")
            }
            let revised = ThoughtVault(storageOverride: directory)
            guard let moved = revised.thoughts.first, moved.id == restored.id, moved.pocket == .later,
                  moved.createdAt == restored.createdAt, moved.title == "A revised idea",
                  revised.thoughts(in: .ideas).isEmpty else {
                throw PersistenceCheckFailure.failed("edit and move reload")
            }
            revised.delete(moved)
            guard revised.thoughts.isEmpty, revised.statusMessage == nil else {
                throw PersistenceCheckFailure.failed("delete")
            }
            let third = ThoughtVault(storageOverride: directory)
            guard third.storageReady, third.thoughts.isEmpty else {
                throw PersistenceCheckFailure.failed("empty library reload")
            }
            // A synthetic file tests index operations without using the microphone.
            let recording = Thought(id: UUID(), pocket: .now, title: "Voice", createdAt: Date(),
                                    duration: 3, audioFilename: "fixture.m4a")
            let audio = directory.appendingPathComponent("fixture.m4a")
            let marker = Data("Orbit marker".utf8)
            try marker.write(to: audio)
            guard third.saveIndex([recording]) else { throw PersistenceCheckFailure.failed("recording setup") }
            let voice = ThoughtVault(storageOverride: directory)
            guard voice.revise(recording, title: "Interview", pocket: .ideas) else {
                throw PersistenceCheckFailure.failed("recording rename")
            }
            let check = ThoughtVault(storageOverride: directory)
            guard let saved = check.thoughts.first, saved.id == recording.id, saved.title == "Interview",
                  saved.pocket == .ideas, saved.duration == 3, check.fileURL(for: saved) == audio,
                  try Data(contentsOf: audio) == marker else { throw PersistenceCheckFailure.failed("recording preservation") }
            check.delete(saved)
            guard !manager.fileExists(atPath: audio.path), check.thoughts.isEmpty else {
                throw PersistenceCheckFailure.failed("recording deletion")
            }
            let corrupt = Data("malformed index".utf8)
            let index = directory.appendingPathComponent("thoughts.json")
            try corrupt.write(to: index, options: .atomic)
            let damaged = ThoughtVault(storageOverride: directory)
            guard !damaged.storageReady, !damaged.addText("Do not overwrite"), try Data(contentsOf: index) == corrupt else {
                throw PersistenceCheckFailure.failed("damaged index protection")
            }
            result = "PASS ThoughtVault save, edit, move, reload, recording preservation, deletion and damaged index protection"
        } catch let PersistenceCheckFailure.failed(step) {
            result = "FAIL ThoughtVault persistence: \(step)."
        } catch {
            result = "FAIL ThoughtVault persistence: temporary storage operation."
        }
        do {
            if manager.fileExists(atPath: directory.path) { try manager.removeItem(at: directory) }
        } catch {
            return "FAIL ThoughtVault persistence: temporary library cleanup."
        }
        return result
    }

    private enum PersistenceCheckFailure: Error { case failed(String) }

    private func isSafeAudioFilename(_ filename: String) -> Bool {
        !filename.isEmpty && filename == (filename as NSString).lastPathComponent && filename.hasSuffix(".m4a") && !filename.contains("\\")
    }

    private func recordingTitle(pocket: ThoughtPocket, date: Date) -> String {
        let name = pocket == .ideas ? "Idea" : pocket.title
        return "\(name) · \(date.formatted(date: .omitted, time: .shortened))"
    }

    private func releaseAudioSession() {
        guard ownsAudioSession else { return }
        ownsAudioSession = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    @objc private func willResignActive() {
        if isRecording { finishRecording(message: "Saved your thought when Orbit became inactive.") }
    }

    @objc nonisolated private func audioInterrupted(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
        Task { @MainActor [weak self] in self?.handleInterruption(raw) }
    }

    private func handleInterruption(_ raw: UInt) {
        guard AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
        let wasActive = isRecording || isPlaying
        if isRecording { finishRecording(message: "Recording saved before the interruption.") }
        stopPlayback()
        if wasActive && statusMessage == nil { statusMessage = "Playback stopped for an audio interruption." }
    }

    @objc nonisolated private func audioRouteChanged(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt else { return }
        Task { @MainActor [weak self] in self?.handleRouteChange(raw) }
    }

    private func handleRouteChange(_ raw: UInt) {
        guard let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if isHeadphoneAnnouncement && (!headphonesAreConnected || reason == .oldDeviceUnavailable || reason == .noSuitableRouteForCategory) {
            stopPlayback()
            statusMessage = "Headphones disconnected. Playback stopped."
        }
        let physicalChange = reason == .oldDeviceUnavailable || reason == .newDeviceAvailable || reason == .noSuitableRouteForCategory
        let recordingCategoryLost = reason == .categoryChange && AVAudioSession.sharedInstance().category != .playAndRecord
        if isRecording && (physicalChange || recordingCategoryLost) {
            finishRecording(message: "Recording saved because the audio device changed.")
        }
        if isPlaying && physicalChange {
            stopPlayback()
            statusMessage = "Playback stopped because the audio device changed."
        }
    }

    @objc nonisolated private func mediaServicesReset() {
        Task { @MainActor [weak self] in self?.handleMediaServicesReset() }
    }

    private func handleMediaServicesReset() {
        if isRecording { finishRecording(message: "Recording stopped because audio services restarted.") }
        stopPlayback()
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        Task { @MainActor [weak self] in
            guard let self, self.recorder?.url == url else { return }
            if flag { self.finishRecording(message: "Saved your thought.") }
            else { self.finishRecording(message: "Recording stopped early; the captured audio was saved.") }
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        let url = recorder.url
        Task { @MainActor [weak self] in
            guard let self, self.recorder?.url == url else { return }
            self.finishRecording(message: "Recording stopped early; the captured audio was saved.")
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == identity else { return }
            self.stopPlayback()
            if !flag { self.statusMessage = "Playback ended unexpectedly. Your recording has been kept." }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == identity else { return }
            self.stopPlayback()
            self.statusMessage = "This recording could not be decoded. Its file has been kept."
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.currentUtterance === utterance else { return }
            self.stopPlayback()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.currentUtterance === utterance else { return }
            self.stopPlayback()
        }
    }

    private enum VaultError: LocalizedError {
        case recordingUnavailable, recordingMissing, playbackUnavailable, recordingEmpty, invalidLibrary, headphonesUnavailable
        var errorDescription: String? {
            switch self {
            case .recordingUnavailable: return "The microphone is not available. Check your audio input and try again."
            case .recordingMissing: return "The audio file is missing from this device."
            case .playbackUnavailable: return "An audio output is not available."
            case .recordingEmpty: return "The recording contains no playable audio."
            case .invalidLibrary: return "The saved library contains invalid data."
            case .headphonesUnavailable: return "Headphones disconnected. Connect them before using head controls."
            }
        }
    }
}
