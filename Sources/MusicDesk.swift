import SwiftUI
import MusicKit

struct MusicDesk: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var music: MusicShelf
    @EnvironmentObject private var vault: ThoughtVault
    @EnvironmentObject private var focus: FocusSession
    @EnvironmentObject private var motion: HeadMotion
    @State private var playbackTask: Task<Void, Never>?
    @State private var playbackRequestID = UUID()
    @State private var isOnScreen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                caption("03 / SONG SPRINT")
                Text("Your playlist.\nA little purpose.")
                    .font(.system(size: 34, weight: .semibold)).tracking(-1.2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Choose a few songs. Give yourself one thing to finish before they end.")
                    .font(.subheadline).foregroundStyle(Studio.mute)
            }
            listeningPanel
            if let message = music.statusMessage {
                Label(message, systemImage: "info.circle")
                    .font(.subheadline).foregroundStyle(Studio.mute)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
            }
            if music.needsAuthorization {
                VStack(alignment: .leading, spacing: 12) {
                    Button { Task { await music.authorizeAndLoad() } } label: {
                        HStack {
                            if music.isLoading { ProgressView().tint(.white) }
                            else { Image(systemName: "music.note.list") }
                            Text(music.isLoading ? "Connecting…" : "Connect Apple Music")
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right")
                        }.font(.subheadline.weight(.semibold)).padding(.horizontal, 18)
                            .frame(maxWidth: .infinity).frame(minHeight: 54)
                            .foregroundStyle(.white).background(Studio.blue, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).disabled(music.isLoading).accessibilityIdentifier("connectAppleMusic")
                    Text("Your own library, just as you left it. Orbit doesn’t edit your playlists.")
                        .font(.footnote).foregroundStyle(Studio.mute)
                }
            } else {
                playlistPicker
                VStack(alignment: .leading, spacing: 12) {
                    caption("SET THE LENGTH")
                    if let hint = music.lengthHint { Text(hint).font(.footnote).foregroundStyle(Studio.mute) }
                    HStack(spacing: 8) {
                        ForEach([3, 5, 8], id: \.self) { count in
                            Button { music.trackCount = count } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text("\(count)").font(.system(size: 23, weight: .medium)).monospacedDigit()
                                    Text("songs").font(.caption)
                                }.frame(maxWidth: .infinity).frame(minHeight: 54)
                                    .foregroundStyle(music.trackCount == count ? .white : Studio.ink)
                                    .background(music.trackCount == count ? Studio.blue : Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                            }.buttonStyle(.plain).accessibilityLabel("\(count) songs")
                                .disabled(count > music.availableSongs)
                                .opacity(count > music.availableSongs ? 0.45 : 1)
                                .accessibilityAddTraits(music.trackCount == count ? .isSelected : [])
                        }
                    }
                    Button { beginPlayback { await music.startSprint() } } label: {
                        HStack(spacing: 10) {
                            if music.isLoading { ProgressView().tint(.white) }
                            else { Image(systemName: "play.fill") }
                            Text(music.isLoading ? "Preparing…" : "Start Song Sprint")
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.right")
                        }.font(.subheadline.weight(.semibold)).padding(.horizontal, 18)
                            .frame(maxWidth: .infinity).frame(minHeight: 54)
                            .foregroundStyle(.white).background(Studio.blue.opacity(music.canStart ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).disabled(!music.canStart).accessibilityIdentifier("startSongSprint")
                }
            }
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "headphones").padding(.top, 1)
                Text("Using playlists in your Music library on this device. Streaming may require your Apple Music subscription. Keep Orbit open during your sprint.")
                    .fixedSize(horizontal: false, vertical: true)
            }.font(.footnote).foregroundStyle(Studio.mute)
        }
        .foregroundStyle(Studio.ink).tint(Studio.blue)
        .onAppear { isOnScreen = true }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, playbackTask != nil {
                cancelPlaybackRequest()
                Task { await music.pause() }
            }
        }
        .onDisappear {
            isOnScreen = false
            // A completed sprint may keep playing. A delayed start must not begin on another page.
            if playbackTask != nil {
                cancelPlaybackRequest()
                Task { await music.pause() }
            }
        }
    }

    private var listeningPanel: some View {
        VStack(spacing: 0) {
            HStack {
                caption(music.isPlaying ? "ON THE RECORD" : "THE LISTENING ROOM")
                Spacer()
                Circle().fill(music.isPlaying ? Studio.blue : Studio.line).frame(width: 6, height: 6)
            }.padding(18)
            ZStack {
                Circle().stroke(Studio.line, lineWidth: 1).frame(width: 198, height: 198)
                Circle().stroke(Studio.line, lineWidth: 1).frame(width: 178, height: 178)
                Circle().fill(Studio.ink).frame(width: 156, height: 156)
                ForEach(0..<7, id: \.self) { ring in
                    Circle().stroke(Color.white.opacity(0.075), lineWidth: 1)
                        .frame(width: CGFloat(72 + ring * 11), height: CGFloat(72 + ring * 11))
                }
                Circle().fill(Studio.blue).frame(width: 66, height: 66)
                Image(systemName: music.isPlaying ? "waveform" : "music.note")
                    .font(.system(size: 24, weight: .medium)).foregroundStyle(.white)
                Circle().fill(Studio.orange).frame(width: 7, height: 7).offset(x: 97)
            }.frame(maxWidth: .infinity).padding(.vertical, 4).accessibilityHidden(true)
            if !music.currentTitle.isEmpty {
                VStack(spacing: 6) {
                    caption(music.songProgress.uppercased())
                    Text(music.currentTitle).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                    if !music.currentArtist.isEmpty {
                        Text(music.currentArtist).font(.subheadline).foregroundStyle(Studio.mute).multilineTextAlignment(.center)
                    }
                    HStack(spacing: 10) {
                        Button {
                            if music.isPlaying {
                                cancelPlaybackRequest()
                                Task { await music.pause() }
                            } else {
                                beginPlayback { await music.resume() }
                            }
                        } label: {
                            Label(music.isPlaying ? "Pause" : "Resume", systemImage: music.isPlaying ? "pause.fill" : "play.fill")
                                .frame(maxWidth: .infinity).frame(minHeight: 46)
                                .foregroundStyle(.white).background(Studio.blue, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain).disabled(music.isLoading)
                        Button {
                            cancelPlaybackRequest()
                            Task { await music.stop() }
                        } label: {
                            Text("End sprint").frame(maxWidth: .infinity).frame(minHeight: 46)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Studio.line))
                        }.buttonStyle(.plain)
                    }.font(.subheadline.weight(.semibold)).padding(.top, 12)
                }.padding(18)
            } else {
                HStack {
                    Text("A finite queue.")
                    Spacer()
                    Text("A clear finish.")
                }.font(.caption).foregroundStyle(Studio.mute).padding(18)
            }
        }.background(Studio.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Studio.line))
    }

    private var playlistPicker: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                caption("YOUR PLAYLISTS")
                Spacer()
                Button { Task { await music.authorizeAndLoad() } } label: {
                    Label("Refresh", systemImage: "arrow.clockwise").font(.subheadline).frame(minHeight: 44)
                }.disabled(music.isLoading).accessibilityIdentifier("refreshPlaylists")
            }
            if music.isLoading { ProgressView("Loading playlists…").frame(maxWidth: .infinity).padding(.vertical, 24) }
            if music.playlists.isEmpty && !music.isLoading {
                Text("Add a playlist to your Apple Music library, then refresh to find it here.")
                    .font(.subheadline).foregroundStyle(Studio.mute)
                    .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
            }
            VStack(spacing: 8) {
                ForEach(music.playlists, id: \.id) { playlist in
                    let selected = playlist.id.rawValue == music.selectedPlaylistID
                    Button { music.selectedPlaylistID = playlist.id.rawValue } label: {
                        HStack(spacing: 12) {
                            if let artwork = playlist.artwork {
                                ArtworkImage(artwork, width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: 5))
                            } else {
                                Image(systemName: "music.note.list").font(.title3).foregroundStyle(Studio.blue)
                                    .frame(width: 50, height: 50).background(Studio.paper, in: RoundedRectangle(cornerRadius: 5))
                            }
                            Text(playlist.name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? Studio.blue : Studio.line)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Studio.blue.opacity(0.55) : Studio.line))
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1.3).foregroundStyle(Studio.mute)
    }

    private func beginPlayback(_ action: @escaping @MainActor () async -> Void) {
        cancelPlaybackRequest()
        let request = UUID()
        playbackRequestID = request
        playbackTask = Task { @MainActor in
            guard isOnScreen, !Task.isCancelled else { return }
            vault.stopRecording(); vault.stopPlayback(); motion.stop(); focus.suspendForOtherAudio()
            await action()
            guard playbackRequestID == request else { return }
            playbackTask = nil
        }
    }

    private func cancelPlaybackRequest() {
        playbackRequestID = UUID()
        playbackTask?.cancel()
        playbackTask = nil
    }
}
