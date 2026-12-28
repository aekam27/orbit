import Foundation

/// A Bluetooth transport describes the link, not what is at the other end.
/// Confirmation belongs only to this uninterrupted route and is never saved.
struct HeadphonePolicy {
    enum Output: Equatable {
        case headphones, bluetooth(id: String, name: String), other
    }

    struct Request: Equatable {
        let name: String
        fileprivate let token = UUID()
    }

    enum Access: Equatable {
        case blocked, ask(Request), ready
    }

    private var route: [Output] = []
    private(set) var access: Access = .blocked

    @discardableResult
    mutating func inspect(_ outputs: [Output], disconnected: Bool = false) -> Access {
        guard disconnected || outputs != route else { return access }
        route = outputs
        if !outputs.isEmpty && outputs.allSatisfy({ $0 == .headphones }) {
            access = .ready
        } else if outputs.count == 1, case let .bluetooth(id, name) = outputs[0],
                  !id.isEmpty, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            access = .ask(Request(name: name))
        } else {
            access = .blocked
        }
        return access
    }

    mutating func confirm(_ request: Request, current: [Output]) {
        // Reject a tap from a stale sheet, even on a same-name reconnection.
        if inspect(current) == .ask(request) { access = .ready }
    }
}

#if os(iOS)
import AVFoundation

@MainActor
enum HeadphoneRoute {
    private static var policy = HeadphonePolicy()

    static func read(disconnected: Bool = false) -> (name: String, access: HeadphonePolicy.Access) {
        let (name, outputs) = current()
        return (name, policy.inspect(outputs, disconnected: disconnected))
    }

    static func confirm(_ request: HeadphonePolicy.Request) {
        policy.confirm(request, current: current().outputs)
    }

    private static func current() -> (name: String, outputs: [HeadphonePolicy.Output]) {
        #if targetEnvironment(macCatalyst)
        guard let device = MacAudioRoute.current() else { return ("No Mac audio output", []) }
        switch device.kind {
        case .headphones: return (device.name, [.headphones])
        case .bluetooth: return (device.name, [.bluetooth(id: String(device.deviceID), name: device.name)])
        case .blocked: return (device.name, [.other])
        }
        #else
        let ports = AVAudioSession.sharedInstance().currentRoute.outputs
        let name = ports.map(\.portName).joined(separator: ", ")
        return (name.isEmpty ? "No audio output" : name, ports.map(output))
        #endif
    }

    private static func output(_ port: AVAudioSessionPortDescription) -> HeadphonePolicy.Output {
        switch port.portType {
        case .headphones: return .headphones
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
            return .bluetooth(id: port.uid, name: port.portName)
        default: return .other
        }
    }
}
#endif
