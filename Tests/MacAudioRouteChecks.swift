import CoreAudio
import Foundation

@main
enum MacAudioRouteChecks {
    static func main() {
        let headphone = UInt32(kAudioStreamTerminalTypeHeadphones)
        let speaker = UInt32(kAudioStreamTerminalTypeSpeaker)
        let bluetooth = UInt32(kAudioDeviceTransportTypeBluetooth)
        check(MacAudioRoute.classify(transport: bluetooth, terminals: [headphone], model: "", name: "My renamed pair", source: ""), "Renamed Bluetooth headphones use hardware terminal metadata")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeBluetoothLE, terminals: [headphone], model: "", name: "Personal audio", source: ""), "Bluetooth LE headphones qualify")
        check(MacAudioRoute.classify(transport: bluetooth, terminals: [], model: "AirPods Max", name: "My renamed pair", source: ""), "Stable headphone model survives display-name changes")
        check(!MacAudioRoute.classify(transport: bluetooth, terminals: [speaker], model: "", name: "AirPods speaker", source: ""), "Explicit Bluetooth speaker metadata beats a misleading name")
        check(!MacAudioRoute.classify(transport: bluetooth, terminals: [], model: "", name: "Living room", source: ""), "Bluetooth alone does not establish headphones")
        check(!MacAudioRoute.classify(transport: bluetooth, terminals: [], model: "Beats Pill", name: "Portable", source: ""), "Speaker brands are not treated as headphone models")
        check(!MacAudioRoute.classify(transport: kAudioDeviceTransportTypeBuiltIn, terminals: [speaker], model: "", name: "MacBook Pro Speakers", source: "Internal Speakers"), "Built-in speakers are rejected")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeBuiltIn, terminals: [speaker], model: "", name: "Built-in Audio", source: "Headphones"), "A selected wired headphone jack overrides a generic built-in terminal")
        check(MacAudioRoute.classify(transport: kAudioDeviceTransportTypeUSB, terminals: [headphone], model: "", name: "USB Audio", source: ""), "A confirmed USB headphone terminal qualifies")
        check(!MacAudioRoute.classify(transport: kAudioDeviceTransportTypeVirtual, terminals: [headphone], model: "AirPods", name: "Virtual output", source: ""), "Virtual devices cannot masquerade as headphones")
        check(!MacAudioRoute.classify(transport: kAudioDeviceTransportTypeAggregate, terminals: [headphone], model: "", name: "Headphones and speakers", source: ""), "Aggregate output is rejected")

        print("MacAudioRoute: 11 classification checks passed.")
    }

    static func check(_ value: Bool, _ message: String) {
        precondition(value, message)
    }
}
