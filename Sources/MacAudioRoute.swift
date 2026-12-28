#if targetEnvironment(macCatalyst) || os(macOS)
import CoreAudio
import Foundation

/// Reads the Mac's actual default output without activating audio or changing it.
/// Catalyst's AVAudioSession route can omit the physical Mac output's details.
enum MacAudioRoute {
    struct Snapshot: Equatable, Sendable {
        let deviceID: UInt32
        let name: String
        let kind: Kind
    }

    enum Kind: Equatable, Sendable { case headphones, bluetooth, blocked }

    static func current() -> Snapshot? {
        guard let device = uint32(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice),
              device != kAudioObjectUnknown,
              uint32(device, kAudioDevicePropertyDeviceIsAlive) != 0 else { return nil }
        let name = string(device, kAudioObjectPropertyName) ?? "Mac audio output"
        let model = string(device, kAudioObjectPropertyModelName) ?? ""
        let transport = uint32(device, kAudioDevicePropertyTransportType) ?? kAudioDeviceTransportTypeUnknown
        let streams = uint32Array(device, kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
        let terminals = streams.compactMap { uint32($0, kAudioStreamPropertyTerminalType) }
        let source = dataSourceName(device) ?? ""
        return Snapshot(deviceID: device, name: name, kind: classify(
            transport: transport, terminals: terminals, model: model,
            name: name, source: source
        ))
    }

    /// Bluetooth speakers can report a headphone terminal on macOS. Never
    /// grant access on Bluetooth metadata alone, even for a familiar name.
    static func classify(transport: UInt32, terminals: [UInt32], model: String, name: String, source: String) -> Kind {
        let physical: Set<UInt32> = [kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeBluetooth,
                                    kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeUSB]
        guard physical.contains(transport) else { return .blocked }
        // A wired jack can share a built-in speaker terminal.
        if transport == kAudioDeviceTransportTypeBuiltIn && source.localizedCaseInsensitiveContains("headphone") { return .headphones }
        let speakers: Set<UInt32> = [kAudioStreamTerminalTypeSpeaker, kAudioStreamTerminalTypeLFESpeaker,
                                    kAudioStreamTerminalTypeReceiverSpeaker]
        guard !terminals.contains(where: speakers.contains) else { return .blocked }
        if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE {
            return .bluetooth
        }
        if !terminals.isEmpty && terminals.allSatisfy({ $0 == kAudioStreamTerminalTypeHeadphones }) { return .headphones }
        let clues = [model, source, name].joined(separator: " ").lowercased()
        return ["headphone", "headset", "earbuds"].contains { clues.contains($0) } ? .headphones : .blocked
    }

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func uint32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var property = address(selector, scope)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(object, &property),
              AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr,
              size == MemoryLayout<UInt32>.size else { return nil }
        return value
    }

    private static func uint32Array(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                    scope: AudioObjectPropertyScope) -> [UInt32] {
        var property = address(selector, scope)
        var size: UInt32 = 0
        guard AudioObjectHasProperty(object, &property),
              AudioObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr,
              size > 0, size <= 65_536, size % 4 == 0 else { return [] }
        var values = [UInt32](repeating: 0, count: Int(size) / MemoryLayout<UInt32>.size)
        let status = values.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(object, &property, 0, nil, &size, bytes.baseAddress!)
        }
        return status == noErr ? Array(values.prefix(Int(size) / MemoryLayout<UInt32>.size)) : []
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var property = address(selector, kAudioObjectPropertyScopeGlobal)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectHasProperty(object, &property),
              AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func dataSourceName(_ device: AudioObjectID) -> String? {
        guard var source = uint32(device, kAudioDevicePropertyDataSource, scope: kAudioDevicePropertyScopeOutput) else { return nil }
        var property = address(kAudioDevicePropertyDataSourceNameForIDCFString, kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(device, &property) else { return nil }
        var name: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &source) { sourcePointer in
            withUnsafeMutablePointer(to: &name) { namePointer in
                var translation = AudioValueTranslation(mInputData: sourcePointer,
                    mInputDataSize: UInt32(MemoryLayout<UInt32>.size), mOutputData: namePointer,
                    mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size))
                var size = UInt32(MemoryLayout<AudioValueTranslation>.size)
                return AudioObjectGetPropertyData(device, &property, 0, nil, &size, &translation)
            }
        }
        guard status == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
}

extension Notification.Name {
    static let orbitMacOutputChanged = Notification.Name("OrbitMacOutputChanged")
}

/// Immediate default-output notifications plus a one-second fallback for a
/// device whose jack/data source changes without changing its device ID.
@MainActor
final class MacAudioRouteMonitor {
    private var lastRoute: MacAudioRoute.Snapshot?
    private let onChange: @MainActor () -> Void
    // Registration is confined to the main actor. Nonisolated teardown only
    // invalidates/removes these tokens; callbacks always hop to the main actor.
    nonisolated(unsafe) private var timer: Timer?
    nonisolated(unsafe) private var listener: AudioObjectPropertyListenerBlock?

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        lastRoute = MacAudioRoute.current()
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.check() }
        }
        var property = Self.defaultOutputProperty
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &property, .main, block) == noErr {
            listener = block
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.check() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    deinit {
        timer?.invalidate()
        if let listener {
            var property = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &property, .main, listener)
        }
    }

    private static var defaultOutputProperty: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private func check() {
        let route = MacAudioRoute.current()
        guard route != lastRoute else { return }
        lastRoute = route
        NotificationCenter.default.post(name: .orbitMacOutputChanged, object: nil)
        onChange()
    }
}
#endif
