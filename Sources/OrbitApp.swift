import SwiftUI
import AVFoundation

@main
struct OrbitApp: App {
    @StateObject private var vault = ThoughtVault()
    @StateObject private var motion = HeadMotion()
    @StateObject private var focus = FocusSession()
    @StateObject private var music = MusicShelf()
    @StateObject private var parallel = ParallelYou()
    @StateObject private var venture = VentureLab()

    init() {
        // Run diagnostics before SwiftUI creates any live models or reads the user's library.
        let arguments = CommandLine.arguments
        if arguments.contains("--self-test") {
            let checks = [ThoughtVault.persistenceSelfCheck(), ParallelKeychain.selfCheck()]
                + ["brown", "rain", "ocean", "chime"].map(Self.checkAudio)
            checks.forEach { print($0) }
            fflush(stdout)
            exit(checks.allSatisfy { $0.hasPrefix("PASS") } ? 0 : 1)
        }
        #if DEBUG
        if arguments.contains("--orbit-keychain-check") || arguments.contains("--orbit-model-check") {
            let key = arguments.contains("--orbit-keychain-check")
            let result = key ? ParallelKeychain.selfCheck() : ThoughtVault.persistenceSelfCheck()
            print(key ? "ORBIT_KEYCHAIN_CHECK: \(result)" : "ORBIT_PERSISTENCE_CHECK: \(result)")
            fflush(stdout)
            exit(result.hasPrefix("PASS") ? 0 : 1)
        }
        #endif
    }

    private static func checkAudio(_ name: String) -> String {
        let failure = "FAIL bundled \(name).wav"
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Audio"),
              let file = try? AVAudioFile(forReading: url),
              file.processingFormat.sampleRate == 22_050, file.processingFormat.channelCount == 1,
              file.length == 22_050 * (name == "chime" ? 3 : 60),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { return failure }
        do { try file.read(into: buffer) } catch { return failure }
        return buffer.frameLength == file.length ? "PASS bundled \(name).wav" : failure
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if targetEnvironment(macCatalyst)
                OrbitMacView()
                #else
                OrbitView()
                #endif
            }
                .environmentObject(vault)
                .environmentObject(motion)
                .environmentObject(focus)
                .environmentObject(music)
                .environmentObject(parallel)
                .environmentObject(venture)
                .preferredColorScheme(.light)
                .tint(OrbitTheme.accent)
        }
    }
}
