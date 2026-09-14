// Offline packaging regression check. It decodes samples with AVAudioFile but
// never activates an audio session, prepares a player, or starts an output.
// swift Tests/AudioAssetsChecks.swift Sources/Audio /path/to/Orbit.app [...]
import AVFoundation
import Foundation

var passed = 0
var failures: [String] = []
func check(_ condition: @autoclosure () -> Bool, _ description: String) {
    if condition() { passed += 1 }
    else { failures.append(description); print("FAIL: \(description)") }
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2 else {
    fputs("Usage: swift AudioAssetsChecks.swift <source Audio folder> <built .app> [more .app paths]\n", stderr)
    exit(2)
}
let source = URL(fileURLWithPath: arguments[0], isDirectory: true)
let names = ["brown", "rain", "ocean", "chime"]

func inspect(_ url: URL, description: String, isLoop: Bool) throws {
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    let format = file.processingFormat
    check(format.sampleRate == 22_050, "\(description): expected sample rate")
    check(format.channelCount == 1, "\(description): expected channel count")
    let duration = Double(file.length) / format.sampleRate
    check(abs(duration - (isLoop ? 60 : 3)) < 0.001, "\(description): finite expected duration")
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
        check(false, "\(description): PCM buffer allocation"); return
    }
    try file.read(into: buffer)
    check(Int64(buffer.frameLength) == file.length, "\(description): all frames decode")
    guard let samples = buffer.floatChannelData?.pointee, buffer.frameLength > 0 else {
        check(false, "\(description): decoded float samples"); return
    }
    let count = Int(buffer.frameLength)
    var peak: Float = 0
    var squares: Double = 0
    var allFinite = true
    var minimumSecondRMS = Double.infinity
    let framesPerSecond = Int(format.sampleRate)
    var secondSquares: Double = 0
    for index in 0..<count {
        let sample = samples[index]
        allFinite = allFinite && sample.isFinite
        peak = max(peak, abs(sample))
        squares += Double(sample) * Double(sample)
        secondSquares += Double(sample) * Double(sample)
        if (index + 1) % framesPerSecond == 0 {
            minimumSecondRMS = min(minimumSecondRMS, sqrt(secondSquares / Double(framesPerSecond)))
            secondSquares = 0
        }
    }
    let rms = sqrt(squares / Double(count))
    check(allFinite, "\(description): finite PCM samples")
    check(peak > 0.01 && rms > 0.001, "\(description): audible signal, not a silent file")
    check(peak < 0.98, "\(description): headroom without digital clipping")
    if isLoop {
        check(minimumSecondRMS > 0.001, "\(description): no silent one-second gaps")
        check(abs(samples[0] - samples[count - 1]) < 0.001, "\(description): smooth loop boundary")
    }
    print(String(format: "%@: %.3fs, peak %.2fdBFS, RMS %.2fdBFS", description, duration, 20 * log10(Double(peak)), 20 * log10(rms)))
}

for name in names {
    let url = source.appendingPathComponent("\(name).wav")
    do { try inspect(url, description: "Source/\(name)", isLoop: name != "chime") }
    catch { check(false, "Source/\(name): \(error.localizedDescription)") }
}

for path in arguments.dropFirst() {
    guard let bundle = Bundle(path: path) else {
        check(false, "\(path): readable application bundle"); continue
    }
    for name in names {
        // Match FocusSession's runtime lookup, including Mac Contents/Resources.
        guard let url = bundle.url(forResource: name, withExtension: "wav", subdirectory: "Audio")
            ?? bundle.url(forResource: name, withExtension: "wav") else {
            check(false, "\(path): packaged \(name).wav is discoverable via Bundle"); continue
        }
        check(true, "\(path): packaged \(name).wav")
        do {
            let original = try Data(contentsOf: source.appendingPathComponent("\(name).wav"))
            let packaged = try Data(contentsOf: url)
            check(original == packaged, "\(path): \(name).wav matches checked source")
            try inspect(url, description: "\(bundle.bundleURL.lastPathComponent)/\(name)", isLoop: name != "chime")
        } catch { check(false, "\(path)/\(name): \(error.localizedDescription)") }
    }
}
print("Audio checks: \(passed) passed, \(failures.count) failed. No audio was played.")
exit(failures.isEmpty ? 0 : 1)
