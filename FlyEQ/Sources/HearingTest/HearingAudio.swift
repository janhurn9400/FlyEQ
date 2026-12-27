import AVFoundation
#if os(macOS)
import CoreAudio
#endif

enum HearingEar: Int, CaseIterable, Sendable {
    case right, left

    var title: String {
        switch self {
        case .right: String(localized: "Right ear")
        case .left: String(localized: "Left ear")
        }
    }
}

/// Test tones: three short pulses of a sine on one ear, with soft edges (no clicks). The level is digital
/// (dBFS), the system volume stays fixed during the test.
@MainActor
final class HearingTonePlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var format: AVAudioFormat?

    static let pulse = 0.225, gap = 0.15, ramp = 0.025, pulses = 3

    func start() throws {
        #if os(iOS)
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try AVAudioSession.sharedInstance().setActive(true)
        #endif
        guard format == nil else { return }
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let f = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48000, channels: 2)!
        if player.engine == nil { engine.attach(player) }
        engine.connect(player, to: engine.mainMixerNode, format: f)
        engine.prepare()
        try engine.start()
        player.play()
        format = f
    }

    func stop() {
        format = nil
        guard player.engine != nil else { return }  // never started
        player.stop()
        engine.stop()
        engine.detach(player)
    }

    /// The system stops the engine on an interruption or a change of the output: start it again.
    private func resume() -> Bool {
        if engine.isRunning { return true }
        player.stop()  // drops what was still waiting
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        do { try engine.start() } catch { return false }
        player.play()
        return engine.isRunning
    }

    /// Plays one step and returns when it has been played; false when nothing could be heard. `level` nil = silence of
    /// the same length.
    func play(frequency: Double, level: Double?, ear: HearingEar) async -> Bool {
        guard let format, resume(),
              let buffer = Self.buffer(format: format, frequency: frequency, level: level, ear: ear) else {
            try? await Task.sleep(for: .seconds(Self.duration))
            return false
        }
        let end = End()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            end.continuation = c
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in
                Task { @MainActor in end.reached() }
            }
            // An engine stopped by the system may never report the end.
            Task {
                try? await Task.sleep(for: .seconds(Self.duration + 3))
                end.reached()
            }
        }
        return engine.isRunning
    }

    /// The end of a step, reported once.
    @MainActor private final class End {
        var continuation: CheckedContinuation<Void, Never>?
        func reached() {
            continuation?.resume()
            continuation = nil
        }
    }

    static var duration: Double { Double(pulses) * pulse + Double(pulses - 1) * gap }

    private static func buffer(format: AVAudioFormat, frequency: Double, level: Double?, ear: HearingEar) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let frames = AVAudioFrameCount(duration * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = frames
        for c in 0..<2 { channels[c].update(repeating: 0, count: Int(frames)) }
        guard let level else { return buffer }
        let amplitude = pow(10, level / 20)
        let out = channels[ear == .left ? 0 : 1]
        let period = pulse + gap
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            let inPulse = t.truncatingRemainder(dividingBy: period)
            guard inPulse < pulse else { continue }
            // Raised-cosine edges.
            let edge = min(inPulse, pulse - inPulse)
            let env = edge < ramp ? 0.5 - 0.5 * cos(Double.pi * edge / ramp) : 1
            out[i] = Float(amplitude * env * sin(2 * Double.pi * frequency * t))
        }
        return buffer
    }
}

/// The system volume and output during the test: it must stay at `target`, and the sound must go to the earbuds.
/// The Mac sets it itself (and restores it afterwards); iOS only lets apps read it.
@MainActor
enum SystemVolume {
    static let target: Float = 0.5
    static let tolerance: Float = 0.04

    static var canSet: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    static var isOnTarget: Bool { current.map { abs($0 - target) <= tolerance } ?? false }

    /// 0…1, nil when unknown.
    static var current: Float? {
        #if os(iOS)
        AVAudioSession.sharedInstance().outputVolume
        #else
        guard let id = defaultOutput() else { return nil }
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = volumeAddress
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &v) == noErr ? v : nil
        #endif
    }

    static func set(_ value: Float) {
        #if os(macOS)
        guard let id = defaultOutput() else { return }
        var v = Float32(value)
        var addr = volumeAddress
        AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        #endif
    }

    /// The sound goes to Bluetooth headphones (the demo mode has none).
    static var isBluetoothOutput: Bool {
        #if DEBUG
        if DemoBuds.isRequested { return true }
        #endif
        #if os(iOS)
        let bt: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { bt.contains($0.portType) }
        #else
        guard let id = defaultOutput() else { return false }
        var transport = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &transport) == noErr else { return false }
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        #endif
    }

    #if os(macOS)
    private static var volumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultOutput() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }
    #endif
}
