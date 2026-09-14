import SwiftUI

@main
struct OrbitApp: App {
    @StateObject private var vault = ThoughtVault()
    @StateObject private var motion = HeadMotion()
    @StateObject private var focus = FocusSession()
    @StateObject private var music = MusicShelf()
    @StateObject private var parallel = ParallelYou()
    @StateObject private var venture = VentureLab()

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
                .task {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--orbit-keychain-check") {
                        print("ORBIT_KEYCHAIN_CHECK: \(ParallelKeychain.selfCheck())")
                        fflush(stdout)
                        exit(0)
                    }
                    if ProcessInfo.processInfo.arguments.contains("--orbit-model-check") {
                        print("ORBIT_PERSISTENCE_CHECK: \(ThoughtVault.persistenceSelfCheck())")
                        fflush(stdout)
                        exit(0)
                    }
                    #endif
                }
        }
    }
}
