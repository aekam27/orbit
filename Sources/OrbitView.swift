import SwiftUI
import AVKit

struct OrbitView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var vault: ThoughtVault
    @EnvironmentObject private var motion: HeadMotion
    @EnvironmentObject private var focus: FocusSession
    @EnvironmentObject private var music: MusicShelf
    @EnvironmentObject private var parallel: ParallelYou
    @EnvironmentObject private var venture: VentureLab
    @State private var page = 0
    @State private var showHelp = false
    @State private var showText = false
    @State private var draft = ""
    @State private var pendingDelete: Thought?
    @State private var editing: Thought?
    @State private var showKey = false
    @State private var showHeadSettings = false
    @State private var keyDraft = ""
    @State private var keyError: String?
    @State private var audioActionID = UUID()
    @State private var ventureDrafts: [String: VentureEvidence] = [:]

    var body: some View {
        TabView(selection: $page) {
            mobilePage { thoughtDesk }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    captureControls.padding(.horizontal, 22).padding(.vertical, 12)
                        .background(Studio.paper.opacity(0.97))
                        .overlay(alignment: .top) { Rectangle().fill(Studio.line).frame(height: 1) }
                }.tabItem { Label("Desk", systemImage: "circle.circle") }.tag(0)
            mobilePage { driftDesk }.tabItem { Label("Drift", systemImage: "waveform") }.tag(1)
            mobilePage { MusicDesk() }.tabItem { Label("Music", systemImage: "music.note") }.tag(2)
            mobilePage { ParallelDesk() }.tabItem { Label("Parallel", systemImage: "arrow.triangle.branch") }.tag(3)
            NavigationStack {
                VStack(spacing: 0) {
                    header.padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 18)
                    Rectangle().fill(Studio.line).frame(height: 1)
                    ventureDesk
                }.background(Studio.paper)
                    .toolbar(.hidden, for: .navigationBar)
            }
                .tabItem { Label("Lab", systemImage: "scope") }.tag(4)
        }
        .tint(Studio.blue).foregroundStyle(Studio.ink).preferredColorScheme(.light)
        .sheet(isPresented: $showHelp) { helpSheet }
        .sheet(item: $editing) { ThoughtEditor(thought: $0) }
        .sheet(isPresented: $showText) { textSheet }
        .sheet(isPresented: $showKey) { keySheet }
        .sheet(isPresented: $showHeadSettings) { HeadControlPanel() }
        .alert("Delete this thought?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Delete", role: .destructive) { if let note = pendingDelete { vault.delete(note) }; pendingDelete = nil }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { Text("This removes it from this device.") }
        .onAppear {
            motion.onPocketChange = { pocket in
                guard page == 0, motion.isEnabled, !vault.isRecording else { return }
                vault.selectedPocket = pocket
                focus.suspendForOtherAudio()
                afterPausingMusic {
                    guard scenePhase == .active, motion.isEnabled, motion.isCalibrated, vault.selectedPocket == pocket else { return }
                    vault.announcePocket()
                }
            }
            motion.onNod = {
                guard page == 0, motion.isEnabled, !vault.isRecording else { return }
                focus.suspendForOtherAudio()
                afterPausingMusic {
                    guard scenePhase == .active, motion.isEnabled, motion.isCalibrated else { return }
                    vault.playLatestFromHeadControl()
                }
            }
        }
        .onChange(of: page) { _, value in
            audioActionID = UUID()
            if value != 0 { motion.stop(); vault.stopPlayback(); vault.stopRecording() }
        }
        .onChange(of: scenePhase) { _, value in
            if value != .active { audioActionID = UUID() }
        }
        .onChange(of: motion.isCalibrated) { _, value in
            if !value { audioActionID = UUID() }
        }
    }

    private func mobilePage<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                content()
                footer.padding(.top, 12)
            }.padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 26)
                .frame(maxWidth: 680).frame(maxWidth: .infinity)
        }.background(Studio.paper).scrollDismissesKeyboard(.interactively)
    }

    private var ventureDesk: some View {
        VentureDesk(evidenceDrafts: $ventureDrafts, onManageKey: {
            keyDraft = ""; keyError = nil; showKey = true
        }, onRehearse: { script in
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
        }, onOpenDesk: { page = 0 }, onStopAudio: { audioActionID = UUID(); vault.stopPlayback() })
    }

    private func afterPausingMusic(_ action: @escaping @MainActor () async -> Void) {
        let token = UUID(); let expectedPage = page; audioActionID = token
        Task { @MainActor in
            await music.pause()
            guard audioActionID == token, page == expectedPage else { return }
            await action()
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 4) {
                    Text("orbit").font(.system(size: 38, weight: .black, design: .rounded)).tracking(-2)
                    Circle().fill(Studio.blue).frame(width: 7, height: 7).padding(.top, 9)
                }
                Text("PERSONAL AUDIO STUDIO").font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(1).foregroundStyle(Studio.mute)
            }
            Spacer()
            Button { showHelp = true } label: {
                Image(systemName: "questionmark").font(.system(size: 16, weight: .medium))
                    .frame(width: 44, height: 44).background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel("How Orbit works")
            .buttonStyle(.plain)
        }
    }

    private var thoughtDesk: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 7) {
                Text("THOUGHT DESK / 3 POCKETS").font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1).foregroundStyle(Studio.mute)
                Text("Give every thought\na place.").font(.system(size: 30, weight: .semibold)).tracking(-0.9)
                Text(motion.isEnabled ? "Turn to a pocket. Give a deliberate nod to listen." : "Catch an idea. Put it somewhere outside your head.")
                    .font(.subheadline).foregroundStyle(OrbitTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
            compass
            HStack(spacing: 8) {
                ForEach(ThoughtPocket.allCases) { pocket in
                    Button {
                        audioActionID = UUID(); motion.stop()
                        vault.selectedPocket = pocket
                    } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(pocket == .ideas ? "01" : pocket == .now ? "02" : "03").font(.system(size: 10, design: .monospaced))
                                Spacer()
                                Image(systemName: pocket == .ideas ? "arrow.left" : pocket == .later ? "arrow.right" : "arrow.up").font(.system(size: 11))
                            }.opacity(0.7)
                            Text(pocket.title).font(.system(size: 18, weight: .semibold))
                            Text("\(vault.thoughts(in: pocket).count) saved").font(.system(size: 11)).opacity(0.7)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(13)
                        .foregroundStyle(vault.selectedPocket == pocket ? .white : Studio.ink)
                        .background(vault.selectedPocket == pocket ? Studio.blue : Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .disabled(vault.isRecording)
                    .accessibilityIdentifier("pocket-\(pocket.rawValue)")
                    .accessibilityAddTraits(vault.selectedPocket == pocket ? .isSelected : [])
                }
            }
            motionControls
            if motion.isEnabled { HeadphoneConfirmation() }
            if let message = vault.statusMessage {
                messageBanner(message) { vault.dismissStatus() }
            }
            notesList
        }
    }

    private var captureControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    if vault.isRecording { audioActionID = UUID(); vault.stopRecording() }
                    else {
                        motion.stop()
                        focus.suspendForOtherAudio()
                        afterPausingMusic { await vault.record() }
                    }
                } label: {
                    Label(vault.isRecording ? "Save · \(vault.recordingSeconds)s" : "Record thought", systemImage: vault.isRecording ? "stop.fill" : "mic.fill")
                        .font(.headline).frame(maxWidth: .infinity).frame(height: 56)
                        .foregroundStyle(.white)
                        .background(vault.isRecording ? Studio.orange : OrbitTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).accessibilityIdentifier("recordThought")
                Button { audioActionID = UUID(); motion.stop(); draft = ""; vault.dismissStatus(); showText = true } label: {
                    Image(systemName: "square.and.pencil").font(.title3).frame(width: 56, height: 56)
                        .background(OrbitTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).accessibilityLabel("Type a thought").disabled(vault.isRecording)
            }
            if vault.isRecording {
                HStack {
                    Text("Recording into \(vault.selectedPocket.title) · up to 60 seconds").font(.caption).foregroundStyle(OrbitTheme.muted)
                    Spacer()
                    Button("Discard", role: .destructive) { vault.cancelRecording() }.font(.caption)
                }
            }
        }
    }

    private var compass: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().stroke(Studio.line, lineWidth: 1).frame(width: 280, height: 280)
                ForEach(0..<60) { index in
                    Rectangle().fill(index % 5 == 0 ? Studio.ink.opacity(0.4) : Studio.ink.opacity(0.18))
                        .frame(width: index % 5 == 0 ? 2 : 1, height: index % 5 == 0 ? 11 : 4)
                        .offset(y: -125).rotationEffect(.degrees(Double(index) * 6))
                }
                Circle().stroke(Studio.blue, lineWidth: 2).frame(width: 218, height: 218)
                Circle().fill(Studio.panel).frame(width: 197, height: 197)
                    .shadow(color: Studio.ink.opacity(0.05), radius: 12, y: 8)
                Button {
                    focus.suspendForOtherAudio()
                    let shouldStop = vault.isPlaying
                    afterPausingMusic { if shouldStop { vault.stopPlayback() } else { vault.playLatest() } }
                } label: {
                    VStack(spacing: 11) {
                        Text("POCKET \(vault.selectedPocket == .ideas ? "01" : vault.selectedPocket == .now ? "02" : "03")")
                            .font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(1).foregroundStyle(Studio.mute)
                        Text(vault.selectedPocket.title.uppercased()).font(.system(size: 39, weight: .black, design: .rounded)).tracking(-1.5)
                        Label(vault.isPlaying ? "STOP LISTENING" : "PLAY LATEST", systemImage: vault.isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(Studio.blue)
                    }.frame(width: 190, height: 190).contentShape(Circle())
                }.buttonStyle(.plain).disabled(vault.isRecording).accessibilityIdentifier("playLatestThought")
                Circle().fill(Studio.blue).frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Studio.paper, lineWidth: 3)).offset(y: -109)
                    .rotationEffect(.degrees(motion.isEnabled && motion.isCalibrated ? motion.yawDegrees : pocketAngle))
                    .animation(.easeOut(duration: 0.2), value: vault.selectedPocket)
            }
            .frame(maxWidth: .infinity).frame(height: 298)
            HStack(spacing: 7) {
                Image(systemName: motion.isEnabled ? "sensor.tag.radiowaves.forward.fill" : "hand.tap")
                Text(motion.status == "Head controls off" ? "Touch to explore · head controls optional" : motion.status)
            }
            .font(.caption).foregroundStyle(OrbitTheme.muted).multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .contain)
    }

    private var pocketAngle: Double { vault.selectedPocket == .ideas ? -55 : vault.selectedPocket == .later ? 55 : 0 }

    private var motionControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Look. Nod. Remember.").font(.subheadline.weight(.medium))
                Text(motion.isEnabled ? "Nod to replay the newest thought" : "Explore with your AirPods’ motion")
                    .font(.caption).foregroundStyle(OrbitTheme.muted)
            }
            HStack(spacing: 12) {
            Button { showHeadSettings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 40, height: 44) }
                .buttonStyle(.plain).accessibilityLabel("Head movement settings")
            if motion.isEnabled {
                Button { motion.recenter() } label: { Image(systemName: "scope").frame(width: 40, height: 44) }
                    .accessibilityLabel("Recenter head controls")
            }
            Button(motion.isEnabled ? "Turn off" : "Enable") {
                audioActionID = UUID()
                if motion.isEnabled { motion.stop() } else { motion.start() }
            }
            .font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 44)
            .background(Studio.panel, in: RoundedRectangle(cornerRadius: 8)).buttonStyle(.plain)
            .accessibilityIdentifier("toggleHeadControls")
            .disabled(vault.isRecording)
            Spacer(minLength: 0)
            }
        }
    }

    private var notesList: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("IN \(vault.selectedPocket.title.uppercased())").font(.caption.weight(.medium)).tracking(1.5).foregroundStyle(OrbitTheme.muted)
                Spacer()
                if vault.isPlaying { Button("Stop audio") { audioActionID = UUID(); vault.stopPlayback() }.font(.subheadline) }
            }
            let notes = vault.thoughts(in: vault.selectedPocket)
            if notes.isEmpty {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "square.and.pencil").foregroundStyle(Studio.blue).padding(.top, 3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Room for a \(vault.selectedPocket == .ideas ? "new idea" : vault.selectedPocket == .now ? "next step" : "future thought").").font(.subheadline.weight(.medium))
                        Text("Record your voice or type a note. Tap any thought to hear it.").font(.subheadline).foregroundStyle(OrbitTheme.muted)
                    }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    .background(OrbitTheme.surface, in: RoundedRectangle(cornerRadius: 8))
            } else {
                ForEach(notes) { note in
                    HStack(alignment: .center, spacing: 12) {
                        Button {
                            focus.suspendForOtherAudio()
                            let shouldStop = vault.playingID == note.id
                            afterPausingMusic { if shouldStop { vault.stopPlayback() } else { vault.play(note) } }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: vault.playingID == note.id ? "stop.fill" : "play.fill")
                                    .font(.subheadline).foregroundStyle(OrbitTheme.accent)
                                    .frame(width: 38, height: 38).background(OrbitTheme.accent.opacity(0.08), in: Circle())
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(note.title).font(.subheadline.weight(.medium)).lineLimit(3).multilineTextAlignment(.leading)
                                    Text(note.createdAt.formatted(date: .abbreviated, time: .shortened) + (note.audioFilename == nil ? " · text" : " · \(Int(note.duration))s"))
                                        .font(.caption).foregroundStyle(OrbitTheme.muted)
                                }
                                Spacer(minLength: 0)
                            }
                        }.buttonStyle(.plain).accessibilityLabel("Play \(note.title)")
                        Menu {
                            Button(note.audioFilename == nil ? "Edit thought" : "Edit recording") {
                                audioActionID = UUID()
                                motion.stop()
                                vault.stopPlayback()
                                vault.dismissStatus()
                                editing = note
                            }.disabled(vault.isRecording)
                            if note.audioFilename == nil {
                                Button("Explore with Parallel You") { parallel.input = note.title; page = 3 }
                            }
                            if let url = vault.fileURL(for: note) { ShareLink(item: url) { Label("Share recording", systemImage: "square.and.arrow.up") } }
                            else { ShareLink(item: note.title) { Label("Share thought", systemImage: "square.and.arrow.up") } }
                            Button("Delete thought", role: .destructive) { pendingDelete = note }
                        } label: { Image(systemName: "ellipsis").frame(width: 36, height: 44) }
                            .accessibilityLabel("Options for \(note.title)")
                    }
                    .padding(14).background(OrbitTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private var driftDesk: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 7) {
                Text("DRIFT / A LITTLE ROOM TO CONCENTRATE").font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(0.7).foregroundStyle(Studio.mute)
                Text("Make space for\none thing.").font(.system(size: 30, weight: .semibold)).tracking(-0.9)
                Text("Choose a sound. Set your time. Come back with a gentle cue.").font(.subheadline).foregroundStyle(Studio.mute)
            }
            ZStack {
                Circle().stroke(Studio.line, lineWidth: 3)
                Circle().trim(from: 0, to: focus.phase == .idle ? 1 : max(0.002, 1 - focus.progress))
                    .stroke(Studio.blue, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                VStack(spacing: 8) {
                    Text(focus.phase == .finished ? "NICE WORK" : focus.phase == .running ? "IN YOUR ELEMENT" : focus.phase == .paused ? "TAKE YOUR TIME" : "MAKE SOME SPACE")
                        .font(.system(size: 11, weight: .medium)).tracking(1.5).foregroundStyle(OrbitTheme.muted)
                    Text(focus.clockText).font(.system(size: 59, weight: .light, design: .rounded)).monospacedDigit().minimumScaleFactor(0.6).accessibilityIdentifier("focusClock")
                    Text(focus.selectedSound.title).font(.subheadline).foregroundStyle(OrbitTheme.accent)
                }.padding(12)
            }.frame(width: 252, height: 252).frame(maxWidth: .infinity).padding(.vertical, 8)
            HStack(spacing: 8) {
                ForEach([15,25,45,60], id: \.self) { minutes in
                    Button { focus.selectedMinutes = minutes } label: {
                        Text("\(minutes) min").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).frame(height: 44)
                            .foregroundStyle(focus.selectedMinutes == minutes ? Color.white : Studio.ink)
                            .background(focus.selectedMinutes == minutes ? OrbitTheme.accent : OrbitTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).disabled(focus.isActive).accessibilityIdentifier("duration-\(minutes)")
                }
            }
            TextField("What are you making space for?", text: $focus.intention)
                .font(.body).padding(17).background(OrbitTheme.surface, in: RoundedRectangle(cornerRadius: 8)).disabled(focus.isActive)
                .accessibilityIdentifier("focusIntention")
            HStack(spacing: 10) {
                ForEach(Soundscape.allCases) { sound in
                    Button { focus.selectedSound = sound } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: sound.symbol).font(.title3)
                            Text(sound.title).font(.subheadline.weight(.medium))
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(15)
                            .foregroundStyle(focus.selectedSound == sound ? Studio.blue : Studio.ink)
                            .background(OrbitTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(focus.selectedSound == sound ? OrbitTheme.accent.opacity(0.5) : .clear))
                    }.buttonStyle(.plain).disabled(focus.isActive)
                }
            }
            HStack {
                Image(systemName: "speaker.fill").foregroundStyle(OrbitTheme.muted)
                Slider(value: $focus.volume, in: 0...1).accessibilityLabel("Ambient sound level")
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(OrbitTheme.muted)
            }
            HeadphoneConfirmation()
            Button {
                if focus.isTestingSound { audioActionID = UUID(); focus.stopSoundCheck() }
                else {
                    vault.stopRecording(); vault.stopPlayback(); motion.stop()
                    afterPausingMusic { focus.testSound() }
                }
            } label: {
                Label(focus.isTestingSound ? "Stop sound check" : "Test headphone sound · 3 seconds", systemImage: focus.isTestingSound ? "stop.fill" : "speaker.wave.2.fill")
                    .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).frame(minHeight: 44)
            }.buttonStyle(.bordered).accessibilityIdentifier("testHeadphoneSound")
            if let message = focus.statusMessage { messageBanner(message) { focus.dismissStatus() }.accessibilityIdentifier("focusStatus") }
            VStack(spacing: 13) {
                Button {
                    vault.stopRecording(); vault.stopPlayback(); motion.stop()
                    afterPausingMusic {
                        if focus.phase == .running { focus.pause() }
                        else if focus.phase == .paused { focus.resume() }
                        else { focus.start() }
                    }
                } label: {
                    Label(focus.phase == .running ? "Pause" : focus.phase == .paused ? "Continue session" : "Start focus", systemImage: focus.phase == .running ? "pause.fill" : "play.fill")
                        .font(.headline).frame(maxWidth: .infinity).frame(height: 56)
                        .foregroundStyle(.white).background(OrbitTheme.accent, in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).accessibilityIdentifier("startFocus")
                if focus.isActive { Button("End session") { audioActionID = UUID(); focus.end() }.font(.subheadline).foregroundStyle(OrbitTheme.muted).frame(minHeight: 44) }
                Label(focus.headphonesConnected ? focus.routeName : (focus.headphoneRequest == nil ? "Connect your headphones to start" : "Confirm your headphones to start"), systemImage: "headphones")
                    .font(.caption).foregroundStyle(OrbitTheme.muted)
            }
            HStack {
                Label("\(focus.todayMinutes) min today", systemImage: "sun.max")
                Spacer()
                Text("\(focus.completedSessions) sessions")
            }.font(.subheadline).foregroundStyle(OrbitTheme.muted).padding(.top, 6)
        }
    }

    private var footer: some View {
        HStack(spacing: 5) {
            Image(systemName: "lock.fill").font(.system(size: 10))
            Text("On this device. In your own time.").font(.caption)
        }.foregroundStyle(OrbitTheme.muted.opacity(0.8)).frame(maxWidth: .infinity)
    }

    private func messageBanner(_ message: String, dismiss: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(message).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: dismiss) { Image(systemName: "xmark").frame(width: 28, height: 28) }.accessibilityLabel("Dismiss message")
        }.padding(15).background(OrbitTheme.surface, in: RoundedRectangle(cornerRadius: 8))
    }

    private var textSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Drop it into \(vault.selectedPocket.title).").font(.title2.weight(.medium))
                TextEditor(text: $draft).scrollContentBackground(.hidden).padding(12)
                    .background(OrbitTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel("Your thought").accessibilityIdentifier("thoughtEditor")
                Text("Saved locally. Tap the thought to hear it read aloud.").font(.subheadline).foregroundStyle(OrbitTheme.muted)
                if let message = vault.statusMessage { Text(message).font(.footnote).foregroundStyle(Studio.orange) }
            }.padding(24).background(OrbitTheme.background)
                .navigationTitle("Catch a thought").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showText = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { if vault.addText(draft) { draft = ""; showText = false } }
                            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("saveThought")
                    }
                }
        }.presentationDetents([.medium, .large]).preferredColorScheme(.light)
    }

    private var helpSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Your invisible thought desk.").font(.largeTitle.weight(.medium))
                    helpItem("01", "Give thoughts a home", "Ideas on your left. Now in front. Later on your right. Record up to a minute, or type a thought. Voice notes play with a little left or right stereo placement.")
                    helpItem("02", "Explore without tapping", "Wear your AirPods, face forward and enable head controls. Turn about 12° and hold briefly to switch pockets. Dip your chin and return to replay the newest thought. Open Head movement settings to adjust sensitivity and see live movement. Recenter whenever you change position.")
                    helpItem("03", "Recording is always deliberate", "Only the Record button starts your microphone. Press Save to finish. Recording also saves when you leave the app, receive an interruption, or reach 60 seconds.")
                    helpItem("04", "Make room with Drift", "Choose a sound and a time. Headphones are required. Audio continues with the screen locked and pauses if your headphones disconnect. Use the lock-screen controls to pause or continue.")
                    helpItem("05", "Your playlist sets the pace", "Song Sprint uses a playlist from your Apple Music library to queue 3, 5, or 8 songs. Playback ends at the last song. Apple Music authorization and an active subscription are required for streaming.")
                    helpItem("06", "Meet Parallel You", "AI turns a typed thought into a bold possibility, a small next step, and a skeptical check. Add your own OpenAI API key inside Orbit. Only text you explicitly submit is sent to OpenAI; voice recordings are not uploaded.")
                    helpItem("07", "Yours, on each device", "Notes stay on the Mac or iPhone where you create them. Use a thought’s menu to share it. Automatic syncing isn’t included. AI is optional and uses your API credits.")
                    helpItem("08", "Test an idea in Venture Lab", "Describe your skills and people you can reach. AI proposes three offers and a seven-day test. Rehearse against a simulated buyer, then record real observations and paid pilots. Save evidence before quitting. History keeps your previous experiments. Suggestions do not guarantee demand or income.")
                    Text("Head controls need compatible motion-capable AirPods and stay active only while Orbit is in the foreground. Touch and mouse controls always work. Orbit doesn’t change AirPods firmware, noise cancellation, or system volume.")
                        .font(.footnote).foregroundStyle(OrbitTheme.muted)
                }.padding(24)
            }.background(OrbitTheme.background)
                .navigationTitle("Welcome to Orbit").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showHelp = false } } }
        }.preferredColorScheme(.light)
    }

    private var keySheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Your key.\nYour control.").font(.system(size: 30, weight: .semibold)).tracking(-0.8)
                    Text("Stored in this device’s Keychain. Used to authenticate requests you start. API credits are billed separately from ChatGPT.")
                        .font(.subheadline).foregroundStyle(Studio.mute)
                    SecureField("OpenAI API key", text: $keyDraft)
                        .textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(16).background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityIdentifier("ventureKeyField")
                    if let keyError { Text(keyError).font(.footnote).foregroundStyle(Studio.orange) }
                    Button {
                        do { try parallel.saveAPIKey(keyDraft); keyDraft = ""; showKey = false }
                        catch { keyError = error.localizedDescription }
                    } label: { Text("Save key on this device").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(minHeight: 50) }
                        .buttonStyle(.borderedProminent).disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if parallel.hasAPIKey {
                        Button("Remove saved key", role: .destructive) {
                            parallel.deleteAPIKey(); keyDraft = ""
                            if parallel.hasAPIKey { keyError = parallel.errorMessage }
                            else { showKey = false }
                        }.frame(minHeight: 44)
                    }
                }.padding(24)
            }.background(Studio.paper).scrollDismissesKeyboard(.interactively)
                .navigationTitle("OpenAI connection").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { keyDraft = ""; showKey = false } } }
        }.preferredColorScheme(.light).onDisappear { keyDraft = "" }
    }

    private func helpItem(_ number: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(number).font(.caption.monospaced()).foregroundStyle(OrbitTheme.accent).padding(.top, 4)
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.headline)
                Text(text).font(.body).foregroundStyle(OrbitTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
