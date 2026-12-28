import Foundation

/// Pure queue rules shared by the device player and the offline regression checks.
enum MusicSprintRules {
    struct Candidate {
        let id: UInt64
        let isMusic: Bool
    }

    // Keep the index of the first eligible item, not the first occurrence
    // of the ID. A non-song can share an ID with a later music item.
    static func uniqueMusicIndices(_ candidates: [Candidate]) -> [Int] {
        var seen: Set<UInt64> = []
        return candidates.indices.filter { index in
            let item = candidates[index]
            return item.isMusic && seen.insert(item.id).inserted
        }
    }

    static func position(of id: UInt64, in queue: [UInt64]) -> String? {
        guard let index = queue.firstIndex(of: id) else { return nil }
        return "Song \(index + 1) of \(queue.count)"
    }

    static func validate(count: Int, available: Int) throws {
        guard [3, 5, 8].contains(count) else { throw MusicPlaybackFailure.invalidLength }
        guard available >= count else { throw MusicPlaybackFailure.tooFewSongs(available) }
    }
}

enum MusicPlaybackFailure: LocalizedError {
    case invalidLength, tooFewSongs(Int), preparationTimedOut, didNotStart
    var errorDescription: String? {
        switch self {
        case .invalidLength: return "Choose a 3, 5, or 8-song sprint."
        case .tooFewSongs(let count):
            return "This playlist has \(count) \(count == 1 ? "song" : "songs") available in this device's Music library. Choose a shorter sprint or another playlist."
        case .preparationTimedOut:
            return "Music took too long to prepare these songs. Open Music, check that a song from this playlist plays there, then retry."
        case .didNotStart:
            return "Music did not start playback. Open Music and check that these songs play there. Streaming songs need your Apple Music subscription and a connection."
        }
    }
}

/// Uses a monotonic deadline, so a slow cloud-song startup is not mistaken for failure after two seconds.
@MainActor
enum MusicPlaybackWait {
    static func untilPlaying(
        timeout: TimeInterval = 20,
        isPlaying: @MainActor () -> Bool,
        now: @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        sleep: @MainActor (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(for: .seconds(seconds))
        }
    ) async throws {
        let deadline = now() + timeout
        while true {
            try Task.checkCancellation()
            if isPlaying() { return }
            let remaining = deadline - now()
            guard remaining > 0 else { throw MusicPlaybackFailure.didNotStart }
            try await sleep(min(0.2, remaining))
        }
    }
}

/// Resumes a preparation exactly once, including cancellation, timeout, and late system callbacks.
@MainActor
final class MusicPreparationGate {
    private var continuation: CheckedContinuation<Void, Error>?
    private var timeout: Task<Void, Never>?
    private var completed = false

    func wait(timeout seconds: TimeInterval = 30, start: (@escaping @Sendable (Error?) -> Void) -> Void) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                self.continuation = continuation
                if Task.isCancelled {
                    finish(error: CancellationError())
                    return
                }
                timeout = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .seconds(seconds)) }
                    catch { return }
                    self?.finish(error: MusicPlaybackFailure.preparationTimedOut)
                }
                start { error in
                    Task { @MainActor in self.finish(error: error) }
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(error: CancellationError()) }
        }
    }

    func finish(error: Error?) {
        guard !completed, let continuation else { return }
        completed = true
        self.continuation = nil
        timeout?.cancel()
        timeout = nil
        if let error { continuation.resume(throwing: error) }
        else { continuation.resume() }
    }
}

#if !ORBIT_MUSIC_CHECKS
import SwiftUI
import MusicKit
import Combine
import AVFoundation
import MediaPlayer

/// MusicItemID and Artwork keep the display contract shared with the existing views.
/// Library access and playback use MediaPlayer; this path does not request MusicKit API tokens.
struct MusicShelfPlaylist: Identifiable {
    let id: MusicItemID
    let name: String
    let artwork: Artwork?
}

/// Plays a finite set of songs from the person's actual device Music library.
/// It never creates, edits, or deletes an Apple Music playlist.
@MainActor
final class MusicShelf: ObservableObject {
    @Published private(set) var playlists: [MusicShelfPlaylist] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isPlaying = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var currentTitle = ""
    @Published private(set) var currentArtist = ""
    @Published private(set) var songProgress = ""
    @Published private(set) var availableSongs = 0
    @Published var selectedPlaylistID: String? {
        didSet { refreshSongCount() }
    }
    @Published var trackCount = 3
    @Published private(set) var needsAuthorization = MPMediaLibrary.authorizationStatus() != .authorized
    @Published private(set) var usesLocalLibrary = true

    private var libraryPlaylists: [MusicItemID: MPMediaPlaylist] = [:]
    private var player: MPMusicPlayerApplicationController?
    private var playerObservations: Set<AnyCancellable> = []
    private var routeObservation: AnyCancellable?
    private var operationID = UUID()
    private var playbackWork: Task<Void, Error>?
    private var playbackWorkID: UUID?
    private var isPreparingPlayback = false
    private var sprintActive = false
    private var sprintHasPlayed = false
    private var queuedSongIDs: [MPMediaEntityPersistentID] = []
    private var canResumeSprint = false

    var canStart: Bool {
        !isLoading && !needsAuthorization && [3, 5, 8].contains(trackCount) && trackCount <= availableSongs
        && playlists.contains { $0.id.rawValue == selectedPlaylistID }
    }

    var lengthHint: String? {
        guard selectedPlaylistID != nil else { return nil }
        let summary = "\(availableSongs) unique \(availableSongs == 1 ? "song" : "songs")"
        if availableSongs < 3 { return "\(summary). Choose a playlist with at least 3 songs." }
        return trackCount > availableSongs ? "\(summary). Choose a shorter sprint." : summary
    }

    private func uniqueSongs(in playlist: MPMediaPlaylist) -> [MPMediaItem] {
        let items = playlist.items
        let indices = MusicSprintRules.uniqueMusicIndices(items.map {
            .init(id: $0.persistentID, isMusic: $0.mediaType.contains(.music))
        })
        return indices.map { items[$0] }
    }

    private func refreshSongCount() {
        guard let id = playlists.first(where: { $0.id.rawValue == selectedPlaylistID })?.id,
              let playlist = libraryPlaylists[id] else { availableSongs = 0; return }
        availableSongs = uniqueSongs(in: playlist).count
    }

    init() {
        // No player, library query, network request, or permission dialog is created here.
        #if targetEnvironment(macCatalyst)
        NotificationCenter.default.publisher(for: .orbitMacOutputChanged)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isPlaying || self.isPreparingPlayback else { return }
                    await self.pause()
                    self.statusMessage = "Song Sprint paused because the Mac audio output changed."
                }
            }.store(in: &playerObservations)
        #endif
        routeObservation = NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .compactMap { $0.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt }
            .sink { [weak self] raw in
                Task { @MainActor [weak self] in
                    guard let self, let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                          reason == .oldDeviceUnavailable || reason == .noSuitableRouteForCategory,
                          self.isPlaying || self.isPreparingPlayback else { return }
                    await self.pause()
                    self.statusMessage = "Song Sprint paused because your audio device disconnected."
                }
            }
    }

    /// Call only from the explicit Connect / Refresh button.
    func authorizeAndLoad() async {
        guard !isLoading else { return }
        let operation = beginOperation()
        defer { finishOperation(operation) }
        let authorization = await requestLibraryAuthorization()
        guard isCurrent(operation) else { return }
        needsAuthorization = authorization != .authorized
        guard authorization == .authorized else {
            libraryPlaylists = [:]
            playlists = []
            selectedPlaylistID = nil
            statusMessage = authorizationMessage(authorization)
            return
        }
        // MediaPlayer uses its own permission API on BOTH iPhone and Mac Catalyst.
        // An empty device library must not silently fall through to a token-gated API.
        let collections = MPMediaQuery.playlists().collections ?? []
        var mapped: [MusicItemID: MPMediaPlaylist] = [:]
        for case let playlist as MPMediaPlaylist in collections {
            mapped[MusicItemID("library:\(playlist.persistentID)")] = playlist
        }
        libraryPlaylists = mapped
        playlists = mapped.map { id, source in
            MusicShelfPlaylist(id: id, name: source.name ?? "Untitled playlist", artwork: nil)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if !playlists.contains(where: { $0.id.rawValue == selectedPlaylistID }) {
            selectedPlaylistID = playlists.first?.id.rawValue
        } else { refreshSongCount() }
        statusMessage = playlists.isEmpty
            ? "No playlists are available in this device's Music library. Open Music, add or sync a playlist to your library, then return and refresh."
            : "Connected to the Music library on this device. Choose a playlist to start."
    }

    /// The containing view pauses Drift and stops ThoughtVault before calling this.
    func startSprint() async {
        guard !isLoading else { return }
        needsAuthorization = MPMediaLibrary.authorizationStatus() != .authorized
        guard !needsAuthorization else {
            statusMessage = "Connect Apple Music to choose a playlist."
            return
        }
        guard let row = playlists.first(where: { $0.id.rawValue == selectedPlaylistID }),
              let playlist = libraryPlaylists[row.id] else {
            statusMessage = "Choose a playlist and a 3, 5, or 8-song sprint."
            return
        }
        let requestedCount = trackCount
        let operation = beginOperation()
        defer { finishOperation(operation) }
        await cancelPendingPlayback()
        guard isCurrent(operation) else { return }
        endCurrentSprint()
        do {
            let songs = uniqueSongs(in: playlist)
            availableSongs = songs.count
            try MusicSprintRules.validate(count: requestedCount, available: songs.count)
            let selected = Array(songs.shuffled().prefix(requestedCount))
            let musicPlayer = getPlayer()
            isPreparingPlayback = true
            musicPlayer.setQueue(with: MPMediaItemCollection(items: selected))
            currentTitle = selected.first?.title ?? "Song Sprint"
            currentArtist = selected.first?.artist ?? ""
            musicPlayer.repeatMode = .none
            musicPlayer.shuffleMode = .off
            queuedSongIDs = selected.map(\.persistentID)
            songProgress = "Song 1 of \(queuedSongIDs.count)"
            sprintActive = true
            sprintHasPlayed = false
            canResumeSprint = true
            try await beginPlayback(musicPlayer, operation: operation, prepare: true)
            guard isCurrent(operation) else { return }
            isPreparingPlayback = false
            synchronizePlayer()
        } catch {
            guard isCurrent(operation) else { return }
            endCurrentSprint()
            statusMessage = playbackError(error, action: "start this Song Sprint")
        }
    }

    /// Await before starting another sound source in the app.
    func pause() async {
        let operation = beginOperation()
        defer { finishOperation(operation) }
        await cancelPendingPlayback()
        guard isCurrent(operation) else { return }
        player?.pause()
        isPreparingPlayback = false
        isPlaying = false
        if sprintActive { statusMessage = "Song Sprint paused." }
    }

    /// Resume never requests permission or silently creates a fresh queue.
    func resume() async {
        guard !isLoading, sprintActive, canResumeSprint, let player else {
            statusMessage = "Choose a playlist and start a new Song Sprint."
            return
        }
        needsAuthorization = MPMediaLibrary.authorizationStatus() != .authorized
        guard !needsAuthorization else {
            statusMessage = "Apple Music access has changed. Connect again to continue."
            return
        }
        let operation = beginOperation()
        defer { finishOperation(operation) }
        do {
            isPreparingPlayback = true
            try await beginPlayback(player, operation: operation, prepare: !player.isPreparedToPlay)
            guard isCurrent(operation) else { return }
            isPreparingPlayback = false
            synchronizePlayer()
        } catch {
            guard isCurrent(operation) else { return }
            player.pause()
            isPreparingPlayback = false
            isPlaying = false
            statusMessage = playbackError(error, action: "resume your music")
        }
    }

    func stop() async {
        let operation = beginOperation()
        defer { finishOperation(operation) }
        await cancelPendingPlayback()
        guard isCurrent(operation) else { return }
        endCurrentSprint()
        statusMessage = nil
    }

    private func requestLibraryAuthorization() async -> MPMediaLibraryAuthorizationStatus {
        let current = MPMediaLibrary.authorizationStatus()
        guard current == .notDetermined else { return current }
        return await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    private func beginOperation() -> UUID {
        let id = UUID()
        operationID = id
        isLoading = true
        statusMessage = nil
        return id
    }

    private func isCurrent(_ id: UUID) -> Bool { operationID == id && !Task.isCancelled }

    private func finishOperation(_ id: UUID) {
        if operationID == id { isLoading = false }
    }

    private func getPlayer() -> MPMusicPlayerApplicationController {
        if let player { return player }
        let newPlayer = MPMusicPlayerController.applicationQueuePlayer
        player = newPlayer
        newPlayer.beginGeneratingPlaybackNotifications()
        for name in [Notification.Name.MPMusicPlayerControllerPlaybackStateDidChange,
                     Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange] {
            NotificationCenter.default.publisher(for: name, object: newPlayer).sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.synchronizePlayer() }
            }.store(in: &playerObservations)
        }
        return newPlayer
    }

    private func beginPlayback(_ musicPlayer: MPMusicPlayerApplicationController, operation: UUID, prepare: Bool) async throws {
        let work = Task { @MainActor in
            do {
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(.playback, mode: .default)
                try audio.setActive(true)
                if prepare {
                    let gate = MusicPreparationGate()
                    try await gate.wait { completion in musicPlayer.prepareToPlay(completionHandler: completion) }
                }
                try Task.checkCancellation()
                guard self.isCurrent(operation) else { throw CancellationError() }
                musicPlayer.repeatMode = .none
                musicPlayer.shuffleMode = .off
                musicPlayer.play()
                try await MusicPlaybackWait.untilPlaying(isPlaying: { musicPlayer.playbackState == .playing })
            } catch {
                // In particular, cancel a play that has started while its caller is leaving the page.
                musicPlayer.pause()
                throw error
            }
        }
        playbackWork = work
        playbackWorkID = operation
        defer {
            if playbackWorkID == operation {
                playbackWork = nil
                playbackWorkID = nil
            }
        }
        try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
    }

    private func cancelPendingPlayback() async {
        guard let work = playbackWork else { return }
        let id = playbackWorkID
        work.cancel()
        _ = try? await work.value
        if playbackWorkID == id {
            playbackWork = nil
            playbackWorkID = nil
        }
    }

    private func synchronizePlayer() {
        guard sprintActive, let player else { return }
        if let item = player.nowPlayingItem {
            guard let position = MusicSprintRules.position(of: item.persistentID, in: queuedSongIDs) else {
                // Queue replacement can emit the previous song while the new queue prepares.
                guard !isPreparingPlayback else { return }
                endCurrentSprint()
                statusMessage = "Song Sprint ended."
                return
            }
            songProgress = position
            currentTitle = item.title ?? "Untitled song"
            currentArtist = item.artist ?? ""
        }
        switch player.playbackState {
        case .playing, .seekingForward, .seekingBackward:
            isPlaying = true
            sprintHasPlayed = true
            statusMessage = nil
        case .paused:
            isPlaying = false
        case .interrupted:
            isPlaying = false
            statusMessage = "Song Sprint was interrupted. Resume when you're ready."
        case .stopped:
            isPlaying = false
            if sprintHasPlayed && !isPreparingPlayback {
                endCurrentSprint()
                statusMessage = "Song Sprint ended. Take a breath before the next one."
            }
        @unknown default: isPlaying = false
        }
    }

    private func endCurrentSprint() {
        sprintActive = false
        sprintHasPlayed = false
        canResumeSprint = false
        isPreparingPlayback = false
        queuedSongIDs = []
        songProgress = ""
        player?.stop()
        player?.setQueue(with: MPMediaItemCollection(items: []))
        isPlaying = false
        currentTitle = ""
        currentArtist = ""
    }

    private func authorizationMessage(_ status: MPMediaLibraryAuthorizationStatus) -> String {
        switch status {
        case .denied: return "Apple Music access is off. Allow Orbit in your device's privacy settings, then connect again."
        case .restricted: return "Apple Music access is restricted on this device. Check its content and privacy settings."
        case .notDetermined: return "Apple Music was not connected. Tap Connect to try again."
        case .authorized: return ""
        @unknown default: return "Apple Music authorization is unavailable on this device."
        }
    }

    private func playbackError(_ error: Error, action: String) -> String {
        if let failure = error as? MusicPlaybackFailure { return failure.localizedDescription }
        if (error as? URLError) != nil { return "Music could not \(action). Check your internet connection and retry." }
        return "Music could not \(action). Check that a song from this playlist plays in Music, then retry. \(error.localizedDescription)"
    }
}
#endif
