import CoreAudio
import Foundation

@main
enum MacAudioRouteChecks {
    static func main() {
        let headphone = UInt32(kAudioStreamTerminalTypeHeadphones)
        let speaker = UInt32(kAudioStreamTerminalTypeSpeaker)
        let bluetooth = UInt32(kAudioDeviceTransportTypeBluetooth)
        check(MacAudioRoute.classify(transport: bluetooth, terminals: [headphone], model: "", name: "My renamed pair", source: "") == .bluetooth, "Bluetooth headphone terminal still requires confirmation")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeBluetoothLE, terminals: [headphone], model: "", name: "Personal audio", source: "") == .bluetooth, "Bluetooth LE requires confirmation")
        check(MacAudioRoute.classify(transport: bluetooth, terminals: [], model: "AirPods Max", name: "My renamed pair", source: "") == .bluetooth, "Familiar model requires confirmation after rename")
        check(MacAudioRoute.classify(transport: bluetooth, terminals: [speaker], model: "", name: "AirPods speaker", source: "") == .blocked, "Explicit Bluetooth speaker metadata beats a misleading name")
        check(MacAudioRoute.classify(transport: bluetooth, terminals: [], model: "", name: "Living room", source: "") == .bluetooth, "Bluetooth alone does not establish headphones")
        check(MacAudioRoute.classify(transport: bluetooth, terminals: [], model: "Beats Pill", name: "Portable", source: "") == .bluetooth, "Speaker brands are not treated as headphone models")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeBuiltIn, terminals: [speaker], model: "", name: "MacBook Pro Speakers", source: "Internal Speakers") == .blocked, "Built-in speakers are rejected")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeBuiltIn, terminals: [speaker], model: "", name: "Built-in Audio", source: "Headphones") == .headphones, "A selected wired headphone jack overrides a generic built-in terminal")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeUSB, terminals: [headphone], model: "", name: "USB Audio", source: "") == .headphones, "A confirmed USB headphone terminal qualifies")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeVirtual, terminals: [headphone], model: "AirPods", name: "Virtual output", source: "") == .blocked, "Virtual devices cannot masquerade as headphones")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeAggregate, terminals: [headphone], model: "", name: "Headphones and speakers", source: "") == .blocked, "Aggregate output is rejected")

        check(MacAudioRoute.classify(transport: bluetooth, terminals: [headphone], model: "Wireless audio", name: "Living room", source: "") == .bluetooth, "Speaker reporting a headphone terminal cannot auto-approve")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeUSB, terminals: [headphone, speaker], model: "", name: "Headset", source: "") == .blocked, "Mixed USB output cannot auto-approve")

        print("MacAudioRoute: 13 classification checks passed.")
    }

    static func check(_ value: Bool, _ message: String) {
        precondition(value, message)
    }
}
