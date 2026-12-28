#if targetEnvironment(macCatalyst)
import SwiftUI
import MusicKit

private enum StudioPage: Int, CaseIterable {
    case desk, drift, music, parallel, venture
    var title: String { ["Thought desk", "Drift", "Song Sprint", "Parallel You", "Venture Lab"][rawValue] }
    var subtitle: String { ["Give every thought a place.", "A little room to concentrate.", "Measure your focus in songs.", "Find an angle you haven’t considered.", "Turn an advantage into a paid experiment."][rawValue] }
    var icon: String { ["circle.circle", "waveform", "music.note", "arrow.triangle.branch", "scope"][rawValue] }
}

struct OrbitMacView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var vault: ThoughtVault
    @EnvironmentObject private var motion: HeadMotion
    @EnvironmentObject private var focus: FocusSession
    @EnvironmentObject private var music: MusicShelf
    @EnvironmentObject private var parallel: ParallelYou
    @EnvironmentObject private var venture: VentureLab
    @State private var page: StudioPage = ProcessInfo.processInfo.arguments.contains("--venture-lab") ? .venture : .desk
    @State private var showText = false
    @State private var showKey = false
    @State private var showHelp = false
    @State private var showHeadSettings = false
    @State private var showOutput = false
    @State private var draft = ""
    @State private var keyDraft = ""
    @State private var keyError: String?
    @State private var pendingDelete: Thought?
    @State private var editing: Thought?
    @State private var savedPerspectives = false
    @State private var audioActionID = UUID()
    @State private var musicPlaybackTask: Task<Void, Never>?
    @State private var musicPlaybackID = UUID()
    @State private var ventureDrafts: [String: VentureEvidence] = [:]

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                topbar
                Rectangle().fill(Studio.line).frame(height: 1)
                Group {
                    switch page {
                    case .desk: desk
                    case .drift: drift
                    case .music: songSprint
                    case .parallel: parallelDesk
                    case .venture:
                        VentureDesk(evidenceDrafts: $ventureDrafts, onManageKey: { keyDraft = ""; keyError = nil; showKey = true }, onRehearse: { script in
                            focus.suspendForOtherAudio()
                            afterPausingMusic {
                                vault.stopRecording()
                                vault.play(Thought(id: UUID(), pocket: .now, title: script, createdAt: Date(), duration: 0, audioFilename: nil))
                            }
                        }, onSaveRehearsal: { idea in
                            let original = vault.selectedPocket
                            vault.selectedPocket = .ideas
                            let a = vault.addText("Founder rehearsal — \(idea.title). \(idea.founderPitch)")
                            vault.selectedPocket = .now
                            let b = vault.addText("Simulated buyer — \(idea.title). \(idea.buyerObjection)")
                            vault.selectedPocket = .later
                            let c = vault.addText("Demand test — \(idea.title). \(idea.testPlan) Stop or revise if: \(idea.stopSignal)")
                            vault.selectedPocket = original
                            return a && b && c
                        }, onOpenDesk: { page = .desk }, onStopAudio: { audioActionID = UUID(); vault.stopPlayback() })
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.background(Studio.paper)
        }
        .frame(minWidth: 980, minHeight: 720)
        .foregroundStyle(Studio.ink)
        .tint(Studio.blue)
        .preferredColorScheme(.light)
        .sheet(item: $editing) { ThoughtEditor(thought: $0).environmentObject(vault) }
        .sheet(isPresented: $showText) { textSheet }
        .sheet(isPresented: $showKey) { keySheet }
        .sheet(isPresented: $showHelp) { helpSheet }
        .sheet(isPresented: $showHeadSettings) {
            HeadControlPanel().environmentObject(motion).environmentObject(vault).environmentObject(focus)
        }
        .alert("Delete this thought?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Delete", role: .destructive) { if let note = pendingDelete { vault.delete(note) }; pendingDelete = nil }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { Text("This removes it from this Mac.") }
        .onAppear {
            motion.onPocketChange = { pocket in
                guard page == .desk, motion.isEnabled, !vault.isRecording else { return }
                vault.selectedPocket = pocket
                focus.suspendForOtherAudio()
                afterPausingMusic {
                    guard scenePhase == .active, motion.isEnabled, motion.isCalibrated, vault.selectedPocket == pocket else { return }
                    vault.announcePocket()
                }
            }
            motion.onNod = {
                guard page == .desk, motion.isEnabled, !vault.isRecording else { return }
                focus.suspendForOtherAudio()
                afterPausingMusic {
                    guard scenePhase == .active, motion.isEnabled, motion.isCalibrated else { return }
                    vault.playLatestFromHeadControl()
                }
            }
        }
        .onChange(of: page) { _, value in
            audioActionID = UUID()
            if value != .desk { motion.stop(); vault.stopRecording(); vault.stopPlayback() }
            if value != .music { cancelPendingMusic() }
        }
        .onChange(of: parallel.result) { _, _ in savedPerspectives = false }
        .onChange(of: scenePhase) { _, value in
            if value != .active { audioActionID = UUID(); cancelPendingMusic() }
        }
        .onDisappear { audioActionID = UUID(); cancelPendingMusic() }
        .onChange(of: motion.isCalibrated) { _, value in
            if !value { audioActionID = UUID() }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 5) {
                Text("orbit").font(.system(size: 43, weight: .black, design: .rounded)).tracking(-2.8)
                Circle().fill(Studio.blue).frame(width: 9, height: 9).padding(.top, 9)
            }.padding(.top, 38).padding(.bottom, 4)
            mono("PERSONAL AUDIO STUDIO", color: Studio.mute).padding(.bottom, 47)
            ForEach(StudioPage.allCases, id: \.rawValue) { destination in
                Button { page = destination } label: {
                    HStack(spacing: 12) {
                        Image(systemName: destination.icon).font(.system(size: 18, weight: .medium)).frame(width: 23)
                        Text(destination.title).font(.system(size: 15, weight: page == destination ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.9)
                        Spacer(minLength: 0)
                        if page == destination { Rectangle().fill(Studio.blue).frame(width: 3, height: 17) }
                    }.padding(.horizontal, 12).frame(height: 48)
                        .foregroundStyle(page == destination ? Studio.blue : Studio.mute)
                        .background(page == destination ? Studio.blue.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).padding(.bottom, 7)
                    .keyboardShortcut(KeyEquivalent(Character(String(destination.rawValue + 1))), modifiers: .command)
                    .accessibilityIdentifier("mac-page-\(destination.rawValue)")
            }
            Spacer(minLength: 40)
            VStack(alignment: .leading, spacing: 13) {
                Rectangle().fill(Studio.line).frame(height: 1)
                mono("TODAY", color: Studio.mute)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(focus.todayMinutes)").font(.system(size: 36, weight: .light, design: .rounded)).monospacedDigit()
                    Text("focused minutes").font(.system(size: 12)).foregroundStyle(Studio.mute)
                }
                Text("\(vault.thoughts.count) \(vault.thoughts.count == 1 ? "thought" : "thoughts") collected").font(.system(size: 13)).foregroundStyle(Studio.mute)
                Button { showHelp = true } label: {
                    HStack { Text("A field guide to Orbit"); Spacer(); Image(systemName: "arrow.up.right") }.font(.system(size: 12, weight: .medium))
                }.buttonStyle(.plain).padding(.top, 17).accessibilityLabel("How Orbit works")
            }.padding(.bottom, 28)
        }
        .padding(.horizontal, 22).frame(width: 222)
        .background(Studio.panel)
        .overlay(alignment: .trailing) { Rectangle().fill(Studio.line).frame(width: 1) }
    }

    private var topbar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 7) {
                Text(page.title).font(.system(size: 27, weight: .semibold)).tracking(-0.7)
                Text(page.subtitle).font(.system(size: 13)).foregroundStyle(Studio.mute)
            }
            Spacer()
            HStack(spacing: 8) {
                if focus.headphoneRequest != nil {
                    Button { showOutput = true } label: {
                        Label("Check Bluetooth output", systemImage: "headphones").font(.system(size: 12, weight: .semibold))
                    }.buttonStyle(.plain).foregroundStyle(Studio.blue)
                        .accessibilityIdentifier("checkBluetoothOutput")
                        .popover(isPresented: $showOutput) {
                            // Catalyst can host a popover outside the window's SwiftUI environment.
                            HeadphoneConfirmation().environmentObject(focus).frame(width: 320)
                        }
                } else {
                    Image(systemName: "headphones").font(.system(size: 15))
                    Text(focus.headphonesConnected ? focus.routeName : "Ready for your headphones").font(.system(size: 12, weight: .medium)).lineLimit(1)
                }
            }.foregroundStyle(Studio.mute).padding(.horizontal, 12).padding(.vertical, 9)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Studio.line))
        }.padding(.horizontal, 30).frame(height: 106)
            .onChange(of: focus.headphoneRequest) { _, _ in showOutput = false }
    }

    private var desk: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    mono("SPATIAL DESK / 3 POCKETS", color: Studio.mute)
                    Spacer()
                    mono(motion.isEnabled && motion.isCalibrated ? String(format: "%+.0f°", motion.yawDegrees) : "MANUAL", color: Studio.blue)
                }.padding(.horizontal, 27).padding(.top, 26)
                Spacer(minLength: 16)
                orbitDial
                Spacer(minLength: 16)
                HStack(spacing: 8) {
                    ForEach(Array(ThoughtPocket.allCases.enumerated()), id: \.element.id) { index, pocket in
                        Button {
                            audioActionID = UUID(); motion.stop(); vault.selectedPocket = pocket
                        } label: {
                            VStack(alignment: .leading, spacing: 13) {
                                HStack {
                                    mono("0\(index + 1)", color: vault.selectedPocket == pocket ? .white.opacity(0.7) : Studio.mute)
                                    Spacer()
                                    Image(systemName: pocket == .ideas ? "arrow.left" : pocket == .later ? "arrow.right" : "arrow.up")
                                }
                                Text(pocket.title).font(.system(size: 18, weight: .semibold))
                            }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(vault.selectedPocket == pocket ? .white : Studio.ink)
                                .background(vault.selectedPocket == pocket ? Studio.blue : Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain).disabled(vault.isRecording).accessibilityIdentifier("pocket-\(pocket.rawValue)")
                    }
                }.padding(.horizontal, 25)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(motion.isEnabled ? "Head controls are on" : "Explore with a turn and a nod").font(.system(size: 13, weight: .semibold))
                        Text(motion.status).font(.system(size: 12)).foregroundStyle(Studio.mute).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button { showHeadSettings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 30, height: 34) }
                        .buttonStyle(.plain).accessibilityLabel("Head movement settings")
                    if motion.isEnabled {
                        Button { motion.recenter() } label: { Image(systemName: "scope").frame(width: 28, height: 34) }.buttonStyle(.plain).accessibilityLabel("Recenter")
                    }
                    Button(motion.isEnabled ? "Disable" : "Enable") {
                        audioActionID = UUID()
                        if motion.isEnabled { motion.stop() } else { motion.start() }
                    }.buttonStyle(.bordered).controlSize(.regular).disabled(vault.isRecording)
                }.padding(25)
            }.frame(maxWidth: .infinity)
                .background {
                    Canvas { context, size in
                        var path = Path()
                        for x in stride(from: 0.0, through: size.width, by: 26) {
                            for y in stride(from: 0.0, through: size.height, by: 26) { path.addEllipse(in: CGRect(x: x, y: y, width: 1, height: 1)) }
                        }
                        context.fill(path, with: .color(Studio.ink.opacity(0.075)))
                    }
                }
            Rectangle().fill(Studio.line).frame(width: 1)
            library.frame(width: 340)
        }
    }

    private var orbitDial: some View {
        ZStack {
            Circle().stroke(Studio.ink.opacity(0.08), lineWidth: 1).frame(width: 320, height: 320)
            ForEach(0..<60) { index in
                Rectangle().fill(index % 5 == 0 ? Studio.ink.opacity(0.4) : Studio.ink.opacity(0.18))
                    .frame(width: index % 5 == 0 ? 2 : 1, height: index % 5 == 0 ? 13 : 5)
                    .offset(y: -143).rotationEffect(.degrees(Double(index) * 6))
            }
            Circle().stroke(Studio.blue, lineWidth: 2).frame(width: 255, height: 255)
            Circle().fill(Studio.panel).frame(width: 230, height: 230)
                .shadow(color: Studio.ink.opacity(0.06), radius: 18, y: 10)
            Button {
                focus.suspendForOtherAudio()
                let shouldStop = vault.isPlaying
                afterPausingMusic { if shouldStop { vault.stopPlayback() } else { vault.playLatest() } }
            } label: {
                VStack(spacing: 12) {
                    mono("POCKET 0\(vault.selectedPocket == .ideas ? 1 : vault.selectedPocket == .now ? 2 : 3)", color: Studio.mute)
                    Text(vault.selectedPocket.title.uppercased()).font(.system(size: 45, weight: .black, design: .rounded)).tracking(-1.8)
                    HStack(spacing: 6) {
                        Image(systemName: vault.isPlaying ? "stop.fill" : "play.fill").font(.system(size: 9))
                        Text(vault.isPlaying ? "STOP LISTENING" : "PLAY LATEST").font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1)
                    }.foregroundStyle(Studio.blue)
                }.frame(width: 217, height: 217).contentShape(Circle())
            }.buttonStyle(.plain).disabled(vault.isRecording)
            Circle().fill(Studio.blue).frame(width: 13, height: 13)
                .overlay(Circle().stroke(Studio.paper, lineWidth: 3)).offset(y: -128)
                .rotationEffect(.degrees(motion.isEnabled && motion.isCalibrated ? motion.yawDegrees : vault.selectedPocket == .ideas ? -55 : vault.selectedPocket == .later ? 55 : 0))
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: vault.selectedPocket)
        }.frame(width: 340, height: 340)
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                mono("LIBRARY", color: Studio.mute)
                Spacer()
                mono(String(format: "%02d", vault.thoughts(in: vault.selectedPocket).count), color: Studio.mute)
            }.padding(.bottom, 17)
            HStack {
                Text(vault.selectedPocket.title).font(.system(size: 29, weight: .semibold)).tracking(-0.7)
                Spacer()
                Button { openTextEditor() } label: { Image(systemName: "plus").font(.system(size: 18, weight: .medium)).frame(width: 35, height: 35) }
                    .buttonStyle(.plain).accessibilityLabel("Type a thought").disabled(vault.isRecording)
            }.padding(.bottom, 21)
            Rectangle().fill(Studio.line).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    let notes = vault.thoughts(in: vault.selectedPocket)
                    if notes.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            Image(systemName: "text.alignleft").font(.system(size: 28, weight: .ultraLight)).foregroundStyle(Studio.mute.opacity(0.6))
                            Text(vault.selectedPocket == .ideas ? "Leave a spark here." : vault.selectedPocket == .now ? "Keep your next step close." : "Give later a place.")
                                .font(.system(size: 21, weight: .medium)).tracking(-0.4)
                            Text("Record a thought or add a text note. It’ll be here when you turn back.").font(.system(size: 14)).lineSpacing(4).foregroundStyle(Studio.mute)
                            Button("Write your first thought") { openTextEditor() }.font(.system(size: 13, weight: .semibold)).buttonStyle(.plain).foregroundStyle(Studio.blue)
                        }.padding(.vertical, 36)
                    }
                    ForEach(notes) { note in
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .top, spacing: 10) {
                                Button {
                                    focus.suspendForOtherAudio()
                                    let shouldStop = vault.playingID == note.id
                                    afterPausingMusic { if shouldStop { vault.stopPlayback() } else { vault.play(note) } }
                                } label: {
                                    HStack(alignment: .top, spacing: 11) {
                                        Image(systemName: vault.playingID == note.id ? "stop.fill" : note.audioFilename == nil ? "text.alignleft" : "waveform")
                                            .font(.system(size: 14)).foregroundStyle(Studio.blue).padding(.top, 3)
                                        Text(note.title).font(.system(size: 14, weight: .medium)).lineSpacing(3).multilineTextAlignment(.leading).lineLimit(5)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.buttonStyle(.plain).accessibilityLabel("Play \(note.title)")
                            }
                            thoughtActions(note)
                        }.padding(.vertical, 21)
                        Rectangle().fill(Studio.line).frame(height: 1)
                    }
                }
            }
            if let status = vault.statusMessage { statusText(status).padding(.bottom, 13) }
            Button {
                if vault.isRecording { audioActionID = UUID(); vault.stopRecording() }
                else { motion.stop(); focus.suspendForOtherAudio(); afterPausingMusic { await vault.record() } }
            } label: {
                HStack {
                    Circle().fill(.white).frame(width: 8, height: 8)
                    Text(vault.isRecording ? "Save recording · \(vault.recordingSeconds)s" : "Record thought").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Image(systemName: vault.isRecording ? "stop.fill" : "mic")
                }.padding(16).foregroundStyle(.white).background(Studio.orange, in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).accessibilityIdentifier("recordThought")
            HStack {
                Text(vault.isRecording ? "MICROPHONE ON" : "UP TO 60 SECONDS").font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(1)
                Spacer()
                if vault.isRecording { Button("Discard") { vault.cancelRecording() }.font(.system(size: 11)).foregroundStyle(Studio.orange) }
                else { Image(systemName: "lock").font(.system(size: 10)) }
            }.foregroundStyle(Studio.mute).padding(.top, 10)
        }.padding(25).background(Studio.panel)
    }

    private func thoughtActions(_ note: Thought) -> some View {
        HStack(spacing: 6) {
            Text(note.createdAt.formatted(date: .abbreviated, time: .shortened) + (note.audioFilename == nil ? "" : " · \(Int(note.duration))s"))
                .font(.system(size: 10, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                audioActionID = UUID()
                motion.stop()
                vault.stopPlayback()
                vault.dismissStatus()
                editing = note
            } label: { Image(systemName: "pencil").frame(width: 26, height: 28) }
            .disabled(vault.isRecording).help("Edit or move").accessibilityLabel("Edit \(note.title)")
            if note.audioFilename == nil {
                Button { parallel.input = note.title; page = .parallel } label: {
                    Image(systemName: "arrow.triangle.branch").frame(width: 26, height: 28)
                }.help("Explore with Parallel You").accessibilityLabel("Explore \(note.title) with Parallel You")
                ShareLink(item: note.title) { Image(systemName: "square.and.arrow.up").frame(width: 26, height: 28) }
                    .help("Share thought").accessibilityLabel("Share \(note.title)")
            } else if let url = vault.fileURL(for: note) {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up").frame(width: 26, height: 28) }
                    .help("Share recording").accessibilityLabel("Share \(note.title)")
            }
            Button(role: .destructive) { pendingDelete = note } label: {
                Image(systemName: "trash").frame(width: 26, height: 28)
            }.help("Delete thought").accessibilityLabel("Delete \(note.title)")
        }
        .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Studio.mute)
    }

    private var drift: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 25) {
                mono("SOUND / TIME / ONE THING", color: Studio.mute)
                VStack(alignment: .leading, spacing: 8) {
                    Text(focus.clockText).font(.system(size: 100, weight: .ultraLight, design: .rounded)).tracking(-5).monospacedDigit().minimumScaleFactor(0.5).accessibilityIdentifier("focusClock")
                    mono(focus.phase == .running ? "SESSION IN PROGRESS" : focus.phase == .paused ? "PAUSED" : focus.phase == .finished ? "SESSION COMPLETE" : "READY WHEN YOU ARE", color: Studio.blue)
                }.padding(.vertical, 15)
                HStack(spacing: 8) {
                    ForEach([15,25,45,60], id: \.self) { minutes in
                        Button { focus.selectedMinutes = minutes } label: {
                            Text("\(minutes) min").font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 42)
                                .foregroundStyle(focus.selectedMinutes == minutes ? .white : Studio.ink)
                                .background(focus.selectedMinutes == minutes ? Studio.ink : Studio.panel, in: RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.plain).disabled(focus.isActive).accessibilityIdentifier("duration-\(minutes)")
                    }
                }
                TextField("One thing I want to do…", text: $focus.intention).font(.system(size: 18)).textFieldStyle(.plain)
                    .padding(.vertical, 13).overlay(alignment: .bottom) { Rectangle().fill(Studio.line).frame(height: 1) }.disabled(focus.isActive)
                Spacer(minLength: 20)
                if let message = focus.statusMessage { statusText(message).accessibilityIdentifier("focusStatus") }
                Button {
                    vault.stopRecording(); vault.stopPlayback(); motion.stop()
                    let requestedPhase = focus.phase
                    afterPausingMusic {
                        if requestedPhase == .running { focus.pause() }
                        else if requestedPhase == .paused { focus.resume() }
                        else { focus.start() }
                    }
                } label: {
                    primaryLabel(focus.phase == .running ? "Pause session" : focus.phase == .paused ? "Continue session" : "Start focus", symbol: focus.phase == .running ? "pause.fill" : "play.fill")
                }.buttonStyle(.plain).accessibilityIdentifier("startFocus")
                if focus.isActive { Button("End session") { focus.end() }.font(.system(size: 13)).buttonStyle(.plain).foregroundStyle(Studio.mute) }
            }.padding(34).frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 23) {
                mono("CHOOSE YOUR ATMOSPHERE", color: Studio.mute)
                ForEach(Soundscape.allCases) { sound in
                    Button { focus.selectedSound = sound } label: {
                        HStack(spacing: 17) {
                            Image(systemName: sound.symbol).font(.system(size: 25, weight: .light)).frame(width: 36)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(sound.title).font(.system(size: 17, weight: .semibold))
                                Text(sound.subtitle).font(.system(size: 12)).foregroundStyle(Studio.mute)
                            }
                            Spacer()
                            if focus.selectedSound == sound { Image(systemName: "checkmark").foregroundStyle(Studio.blue) }
                        }.padding(.vertical, 22)
                            .overlay(alignment: .bottom) { Rectangle().fill(Studio.line).frame(height: 1) }
                    }.buttonStyle(.plain).disabled(focus.isActive)
                }
                HStack { mono("SOUND LEVEL", color: Studio.mute); Spacer(); mono("\(Int(focus.volume * 100))%", color: Studio.ink) }.padding(.top, 18)
                Slider(value: $focus.volume, in: 0...1).accessibilityLabel("Ambient sound level")
                Button {
                    if focus.isTestingSound { audioActionID = UUID(); focus.stopSoundCheck() }
                    else {
                        vault.stopRecording(); vault.stopPlayback(); motion.stop()
                        afterPausingMusic { focus.testSound() }
                    }
                } label: {
                    Label(focus.isTestingSound ? "Stop sound check" : "Test headphone sound · 3 seconds", systemImage: focus.isTestingSound ? "stop.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 12, weight: .medium)).frame(minHeight: 34)
                }.buttonStyle(.bordered).accessibilityIdentifier("testHeadphoneSound")
                Spacer()
                if focus.headphoneRequest != nil {
                    Text("Use Check Bluetooth output to confirm your headphones before starting Drift.")
                        .font(.system(size: 13)).lineSpacing(4).foregroundStyle(Studio.mute)
                } else {
                    Text(focus.headphonesConnected ? "Sound continues while your screen is locked and pauses if your headphones disconnect." : "Connect your headphones and select them as your Mac’s audio output.")
                        .font(.system(size: 13)).lineSpacing(4).foregroundStyle(Studio.mute)
                }
            }.padding(30).frame(width: 355).background(Studio.panel)
        }
    }

    private var songSprint: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 20) {
                HStack { mono("YOUR PLAYLISTS", color: Studio.mute); Spacer(); if !music.needsAuthorization { Button { Task { await music.authorizeAndLoad() } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain).disabled(music.isLoading) } }
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(music.playlists, id: \.id) { playlist in
                            Button { music.selectedPlaylistID = playlist.id.rawValue } label: {
                                HStack(spacing: 13) {
                                    if let art = playlist.artwork { ArtworkImage(art, width: 45, height: 45).clipShape(RoundedRectangle(cornerRadius: 5)) }
                                    else { Image(systemName: "music.note.list").frame(width: 45, height: 45).background(Studio.paper, in: RoundedRectangle(cornerRadius: 5)) }
                                    Text(playlist.name).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }.padding(10).background(music.selectedPlaylistID == playlist.id.rawValue ? Studio.blue.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            }.buttonStyle(.plain)
                        }
                        if music.playlists.isEmpty {
                            Text("Your music belongs here.").font(.system(size: 23, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 25)
                            Text("Connect Apple Music to choose a playlist from your library.").font(.system(size: 14)).foregroundStyle(Studio.mute).frame(maxWidth: .infinity, alignment: .leading).lineSpacing(4)
                        }
                    }
                }
                if music.isLoading { ProgressView("Loading your library…").font(.system(size: 12)) }
                if music.needsAuthorization || music.playlists.isEmpty {
                    Button { Task { await music.authorizeAndLoad() } } label: { primaryLabel("Connect Apple Music", symbol: "music.note") }.buttonStyle(.plain).disabled(music.isLoading)
                }
                Text("Your playlists stay as they are. Keep Orbit open during your sprint.").font(.system(size: 11)).foregroundStyle(Studio.mute)
            }.padding(27).frame(width: 310).background(Studio.panel)
            VStack(alignment: .leading, spacing: 23) {
                mono("A DIFFERENT KIND OF FOCUS SESSION", color: Studio.mute)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(music.trackCount)").font(.system(size: 139, weight: .ultraLight, design: .rounded)).tracking(-5)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("songs.").font(.system(size: 35, weight: .semibold)).tracking(-1)
                        Text("One uninterrupted stretch.").font(.system(size: 13)).foregroundStyle(Studio.mute)
                    }
                }
                HStack(spacing: 10) {
                    ForEach([3,5,8], id: \.self) { count in
                        Button { music.trackCount = count } label: {
                            Text("\(count) songs").font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 44)
                                .foregroundStyle(music.trackCount == count ? .white : Studio.ink)
                                .background(music.trackCount == count ? Studio.ink : Studio.panel, in: RoundedRectangle(cornerRadius: 6))
                        }.buttonStyle(.plain)
                            .disabled(count > music.availableSongs && music.selectedPlaylistID != nil)
                            .opacity(count > music.availableSongs && music.selectedPlaylistID != nil ? 0.45 : 1)
                    }
                }
                if let hint = music.lengthHint { Text(hint).font(.system(size: 13)).foregroundStyle(Studio.mute) }
                if !music.currentTitle.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        mono((music.isPlaying ? "NOW PLAYING" : "PAUSED") + " · " + music.songProgress.uppercased(), color: Studio.blue)
                        Text(music.currentTitle).font(.system(size: 24, weight: .semibold)).tracking(-0.5)
                        Text(music.currentArtist).font(.system(size: 14)).foregroundStyle(Studio.mute)
                        HStack(spacing: 25) {
                            Button(music.isPlaying ? "Pause" : "Resume") {
                                if music.isPlaying {
                                    cancelMusicRequest()
                                    Task { await music.pause() }
                                } else {
                                    beginMusicPlayback { await music.resume() }
                                }
                            }.disabled(music.isLoading)
                            Button("End sprint") {
                                cancelMusicRequest()
                                Task { await music.stop() }
                            }
                        }.font(.system(size: 13, weight: .semibold)).padding(.top, 7)
                    }.padding(.top, 12)
                }
                Spacer(minLength: 10)
                if let status = music.statusMessage { statusText(status) }
                Button { beginMusicPlayback { await music.startSprint() } } label: { primaryLabel("Start Song Sprint", symbol: "play.fill") }
                    .buttonStyle(.plain).disabled(!music.canStart).opacity(music.canStart ? 1 : 0.45)
                Text("A fresh selection from your playlist. Playback ends after the last song. Streaming requires your Apple Music subscription.")
                    .font(.system(size: 12)).lineSpacing(3).foregroundStyle(Studio.mute)
            }.padding(34).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var parallelDesk: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 21) {
                mono("START WITH WHAT’S ON YOUR MIND", color: Studio.mute)
                TextEditor(text: $parallel.input).font(.system(size: 19)).lineSpacing(6).scrollContentBackground(.hidden)
                    .frame(minHeight: 180).accessibilityLabel("Thought for AI").accessibilityIdentifier("aiInput").disabled(parallel.isGenerating)
                    .overlay(alignment: .topLeading) {
                        if parallel.input.isEmpty { Text("An idea. A decision.\nSomething you’re stuck on.").font(.system(size: 26, weight: .medium)).lineSpacing(6).foregroundStyle(Studio.mute.opacity(0.65)).padding(.top, 8).allowsHitTesting(false) }
                    }
                Rectangle().fill(Studio.line).frame(height: 1)
                if let error = parallel.errorMessage { statusText(error) }
                if !parallel.hasAPIKey {
                    Text("Add your OpenAI API key to use Parallel You.").font(.system(size: 13)).foregroundStyle(Studio.mute).accessibilityIdentifier("aiNoKeyState")
                }
                Button { savedPerspectives = false; Task { await parallel.generate() } } label: { primaryLabel(parallel.isGenerating ? "Thinking through it…" : "Explore three perspectives", symbol: "arrow.up.right") }
                    .buttonStyle(.plain).disabled(parallel.isGenerating || !parallel.hasAPIKey || parallel.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(parallel.hasAPIKey ? 1 : 0.45)
                HStack {
                    Button(parallel.hasAPIKey ? "Manage API key" : "Add API key privately") { keyDraft = ""; keyError = nil; showKey = true }.font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if parallel.isGenerating { Button("Cancel") { parallel.cancel() }.font(.system(size: 12)) }
                }
                Text("Sends this text to OpenAI. Uses your API credits.").font(.system(size: 11)).foregroundStyle(Studio.mute)
            }.padding(31).frame(maxWidth: .infinity, alignment: .leading).background(Studio.panel)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    perspective("01", "Spark", "What if you tried a bolder angle?", parallel.result?.spark, .ideas)
                    perspective("02", "Step", "What could you do in ten minutes?", parallel.result?.step, .now)
                    perspective("03", "Check", "Which assumption deserves a closer look?", parallel.result?.check, .later)
                    if let result = parallel.result {
                        Button {
                            let pocket = vault.selectedPocket
                            vault.selectedPocket = .ideas; let a = vault.addText("Spark: " + result.spark)
                            vault.selectedPocket = .now; let b = vault.addText("Step: " + result.step)
                            vault.selectedPocket = .later; let c = vault.addText("Check: " + result.check)
                            vault.selectedPocket = pocket
                            savedPerspectives = a && b && c
                        } label: { Label(savedPerspectives ? "Added to your thought pockets" : "Add all three to your pockets", systemImage: savedPerspectives ? "checkmark" : "plus") }
                            .font(.system(size: 13, weight: .semibold)).buttonStyle(.plain).disabled(savedPerspectives).padding(.top, 25)
                        Text("Hear each perspective from the thought desk. AI can be mistaken; use your judgment.").font(.system(size: 12)).foregroundStyle(Studio.mute).padding(.top, 14)
                    }
                }.padding(31)
            }.frame(maxWidth: .infinity)
        }
    }

    private func perspective(_ number: String, _ title: String, _ empty: String, _ answer: String?, _ pocket: ThoughtPocket) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                mono(number, color: Studio.blue).frame(width: 27, alignment: .leading)
                Text(title).font(.system(size: 29, weight: .semibold)).tracking(-0.8)
                Spacer()
                mono(pocket.title.uppercased(), color: Studio.mute)
            }
            Text(answer ?? empty).font(.system(size: 14)).lineSpacing(5).foregroundStyle(answer == nil ? Studio.mute : Studio.ink).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 25)
            .overlay(alignment: .bottom) { Rectangle().fill(Studio.line).frame(height: 1) }
    }

    private var textSheet: some View {
        VStack(alignment: .leading, spacing: 23) {
            HStack { Text("A thought for \(vault.selectedPocket.title)").font(.system(size: 25, weight: .semibold)); Spacer(); Button("Cancel") { showText = false } }
            TextEditor(text: $draft).font(.system(size: 18)).scrollContentBackground(.hidden).padding(15)
                .background(Studio.paper, in: RoundedRectangle(cornerRadius: 8)).accessibilityIdentifier("thoughtEditor")
            HStack { Text("Saved on this Mac.").font(.system(size: 12)).foregroundStyle(Studio.mute); Spacer(); Button("Save thought") { if vault.addText(draft) { showText = false } }.buttonStyle(.borderedProminent).disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("saveThought") }
        }.padding(30).frame(minWidth: 500, minHeight: 370).background(Studio.panel).preferredColorScheme(.light)
    }

    private var keySheet: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack { Text("OpenAI connection").font(.system(size: 26, weight: .semibold)); Spacer(); Button("Done") { keyDraft = ""; showKey = false } }
            Text(ParallelKeychain.storageDescription + " Only a request you start sends your selected text to OpenAI. API billing is separate from your ChatGPT subscription.").font(.system(size: 14)).lineSpacing(4).foregroundStyle(Studio.mute)
            SecureField("Paste your OpenAI API key", text: $keyDraft).textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled()
                .font(.system(size: 16)).padding(16).background(Studio.paper, in: RoundedRectangle(cornerRadius: 8)).accessibilityIdentifier("apiKeyField")
            if let keyError { Text(keyError).font(.system(size: 13)).foregroundStyle(Studio.orange) }
            HStack {
                if parallel.hasAPIKey { Button("Remove key", role: .destructive) { parallel.deleteAPIKey(); showKey = false; keyDraft = "" } }
                Spacer()
                Button(ParallelKeychain.saveTitle) {
                    do { try parallel.saveAPIKey(keyDraft); keyDraft = ""; showKey = false }
                    catch { keyError = error.localizedDescription }
                }.buttonStyle(.borderedProminent).disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(31).frame(minWidth: 520, minHeight: 330).background(Studio.panel).preferredColorScheme(.light).onDisappear { keyDraft = "" }
    }

    private var helpSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack { Text("A field guide to Orbit").font(.system(size: 29, weight: .semibold)); Spacer(); Button("Done") { showHelp = false } }
                guide("01 / Thought desk", "Ideas on your left. Now in front. Later on your right. Type or record a thought, then play it from its pocket. Voice notes have light stereo placement.")
                guide("02 / Head controls", "Wear motion-capable AirPods, face forward, and enable. Turn about 12° and hold briefly to select a pocket; dip your chin and return to replay the newest thought. Head movement settings offers sensitivity, direction, and live readings. Recenter when you move. Head controls work while Orbit is in front. They never start recording.")
                guide("03 / Drift", "Choose one of the three offline sounds and a session length. Connect headphones and press Start focus. It pauses on headphone loss and plays a gentle cue at the end.")
                guide("04 / Song Sprint", "Connect Apple Music, select a playlist, and choose 3, 5, or 8 songs. Orbit queues a fresh selection and ends after the last song. It doesn’t edit the playlist.")
                guide("05 / Parallel You", "Add an OpenAI API key privately. Submit a typed thought to receive a bold possibility, a ten-minute action, and a skeptical check. Save these to the three pockets and listen from your thought desk.")
                guide("06 / Venture Lab", "Describe your skills, who you can reach, and your time and budget. AI suggests three untested business offers, a small price experiment, and a seven-day demand test. Rehearse the founder pitch and simulated buyer objection, then record real conversations and paid pilots. Suggestions do not establish demand or guarantee income. No outreach is sent automatically.")
                Text("Notes stay on the device where you make them. Voice recordings are never uploaded by Orbit. Automatic device sync is not included. The iPhone version follows your Mac testing.").font(.system(size: 13)).foregroundStyle(Studio.mute)
            }.padding(32)
        }.frame(minWidth: 630, minHeight: 590).background(Studio.panel).preferredColorScheme(.light)
    }

    private func guide(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.system(size: 17, weight: .semibold)); Text(text).font(.system(size: 14)).lineSpacing(4).foregroundStyle(Studio.mute) }
    }
    private func primaryLabel(_ title: String, symbol: String) -> some View {
        HStack { Text(title); Spacer(); Image(systemName: symbol) }.font(.system(size: 14, weight: .semibold)).padding(17).foregroundStyle(.white).background(Studio.blue, in: RoundedRectangle(cornerRadius: 8))
    }
    private func mono(_ text: String, color: Color) -> some View {
        Text(text).font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1.1).foregroundStyle(color)
    }
    private func statusText(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).lineSpacing(3).foregroundStyle(Studio.mute).fixedSize(horizontal: false, vertical: true)
    }
    private func openTextEditor() {
        audioActionID = UUID()
        motion.stop()
        draft = ""
        showText = true
    }

    private func prepareMusic() { audioActionID = UUID(); vault.stopRecording(); vault.stopPlayback(); motion.stop(); focus.suspendForOtherAudio() }

    private func beginMusicPlayback(_ action: @escaping @MainActor () async -> Void) {
        cancelMusicRequest()
        let request = UUID()
        musicPlaybackID = request
        musicPlaybackTask = Task { @MainActor in
            defer {
                if musicPlaybackID == request { musicPlaybackTask = nil }
            }
            guard page == .music, scenePhase == .active, !Task.isCancelled else { return }
            prepareMusic()
            await action()
        }
    }

    private func cancelMusicRequest() {
        musicPlaybackID = UUID()
        musicPlaybackTask?.cancel()
        musicPlaybackTask = nil
    }

    private func cancelPendingMusic() {
        // Finished starts are allowed to keep playing while the person navigates.
        guard musicPlaybackTask != nil else { return }
        cancelMusicRequest()
        Task { await music.pause() }
    }

    private func afterPausingMusic(_ action: @escaping @MainActor () async -> Void) {
        let token = UUID()
        let expectedPage = page
        audioActionID = token
        cancelMusicRequest()
        Task { @MainActor in
            await music.pause()
            guard audioActionID == token, page == expectedPage, scenePhase == .active else { return }
            await action()
        }
    }
}
#endif
