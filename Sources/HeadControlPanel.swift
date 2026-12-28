import SwiftUI

struct HeadControlPanel: View {
    @EnvironmentObject private var motion: HeadMotion
    @EnvironmentObject private var vault: ThoughtVault
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 23) {
                    Text("A small turn.\nA clear response.")
                        .font(.system(size: 29, weight: .semibold)).tracking(-0.8)
                    Text("Face forward, enable motion, and pause for a moment. Then turn left or right and hold briefly.")
                        .font(.subheadline).foregroundStyle(Studio.mute)
                    HeadphoneConfirmation()
                    movementMeter
                    Text(motion.status).font(.subheadline).foregroundStyle(Studio.blue)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("headMotionStatus")
                    if motion.isEnabled && !motion.isCalibrated {
                        ProgressView(value: motion.calibrationProgress).accessibilityLabel("Setting your center")
                    }
                    HStack(spacing: 12) {
                        Button(motion.isEnabled ? "Disable motion" : "Enable motion") {
                            if motion.isEnabled { motion.stop() } else { motion.start() }
                        }.buttonStyle(.borderedProminent).foregroundStyle(.white).frame(minHeight: 44)
                            .disabled(vault.isRecording && !motion.isEnabled)
                        Button("Recenter") { motion.recenter() }.buttonStyle(.bordered)
                            .frame(minHeight: 44).disabled(!motion.isEnabled)
                    }
                    Divider()
                    HStack(alignment: .firstTextBaseline) {
                        Text("TURN TO SWITCH").font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1)
                        Spacer()
                        Text("\(Int(motion.turnThresholdDegrees))°").font(.system(size: 33, weight: .light, design: .rounded)).monospacedDigit()
                    }
                    Slider(value: $motion.turnThresholdDegrees, in: 6...30, step: 1)
                        .accessibilityLabel("Turn angle to switch pockets").accessibilityIdentifier("headTurnThreshold")
                    HStack {
                        Button("Small · 6°") { motion.turnThresholdDegrees = 6 }
                            .accessibilityIdentifier("gentleAngle")
                        Spacer()
                        Button("Default · 12°") { motion.turnThresholdDegrees = 12 }
                            .accessibilityIdentifier("defaultAngle")
                        Spacer()
                        Button("Wide · 30°") { motion.turnThresholdDegrees = 30 }
                            .accessibilityIdentifier("wideAngle")
                    }.font(.caption.weight(.medium)).buttonStyle(.bordered)
                    Text("Lower the angle if you stay in Now. A nod replays the latest thought in the selected pocket.")
                        .font(.footnote).foregroundStyle(Studio.mute)
                    Toggle("Reverse left and right", isOn: $motion.reverseTurns).accessibilityIdentifier("reverseHeadTurns")
                    Toggle("Reverse nod direction", isOn: $motion.reverseNod).accessibilityIdentifier("reverseHeadNod")
                    Text("Use these only if the dot moves the wrong way or looking up triggers a nod.")
                        .font(.footnote).foregroundStyle(Studio.mute)
                    DisclosureGroup("Motion diagnostics") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(Int(motion.samplesPerSecond)) samples / second")
                            Text(String(format: "Sensor yaw %+.1f° · pitch %+.1f° · roll %+.1f°", motion.rawYawDegrees, motion.rawPitchDegrees, motion.rawRollDegrees))
                            Text("No samples means the headphones are not sending motion to this device. Connect and wear them, then enable motion again.")
                        }.font(.caption).foregroundStyle(Studio.mute).padding(.top, 10)
                    }
                }.padding(24)
            }.background(Studio.paper)
                .navigationTitle("Head movement").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.foregroundStyle(Studio.ink).tint(Studio.blue).preferredColorScheme(.light)
        #if targetEnvironment(macCatalyst)
        .frame(minWidth: 480, minHeight: 610)
        #endif
    }

    private var movementMeter: some View {
        VStack(spacing: 18) {
            HStack {
                Text("LEFT / IDEAS")
                Spacer()
                Text("RIGHT / LATER")
            }.font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(Studio.mute)
            GeometryReader { geometry in
                let center = geometry.size.width / 2
                let travel = max(0, center - 10)
                let position = max(-1, min(1, motion.yawDegrees / (motion.turnThresholdDegrees * 2)))
                ZStack {
                    Capsule().fill(Studio.line).frame(height: 2)
                    ForEach([-0.5, 0.0, 0.5], id: \.self) { point in
                        Rectangle().fill(point == 0 ? Studio.mute : Studio.blue.opacity(0.5))
                            .frame(width: 1, height: point == 0 ? 12 : 22).offset(x: point * travel)
                    }
                    Circle().fill(Studio.blue).frame(width: 16, height: 16).offset(x: position * travel)
                }.frame(width: geometry.size.width, height: 28)
            }.frame(height: 28).accessibilityHidden(true)
            HStack {
                Text(String(format: "Turn %+.1f°", motion.yawDegrees))
                Spacer()
                Text(String(format: "Nod %+.1f°", motion.pitchDegrees))
            }.font(.system(size: 15, weight: .medium, design: .monospaced)).monospacedDigit()
                .accessibilityIdentifier("headLiveAngles")
        }.padding(20).background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct HeadphoneConfirmation: View {
    @EnvironmentObject private var focus: FocusSession

    var body: some View {
        if let request = focus.headphoneRequest {
            VStack(alignment: .leading, spacing: 10) {
                Label(request.name, systemImage: "headphones").font(.headline)
                Text("Only confirm if you’re wearing these headphones. Drift and hands-free playback will use this output until it disconnects or changes.")
                    .font(.subheadline).foregroundStyle(Studio.mute).fixedSize(horizontal: false, vertical: true)
                Button("These are my headphones") { focus.confirmHeadphones(request) }
                    .buttonStyle(.bordered).accessibilityIdentifier("confirmBluetoothHeadphones")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background(Studio.panel, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
