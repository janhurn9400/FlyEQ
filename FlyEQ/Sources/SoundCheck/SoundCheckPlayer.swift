import AVFoundation
import Observation
import RaceKit

/// Plays the sound check's test signals (RaceKit `SoundCheck`). Nothing is sent to the earbuds: this only plays
/// audio, so whatever EQ and noise control are active on the buds are what you hear.
@MainActor
@Observable
final class SoundCheckPlayer {
    enum Playing: Equatable {
        case chime(SoundCheck.Channel)
        case balanceSequence(SoundCheck.Channel)
        case noise(SoundCheck.Noise)
        case sweep
        case tone(Double)
    }

    private(set) var playing: Playing?
    /// While sweeping: the frequency playing now.
    private(set) var sweepHz: Double?
    var volume = SoundCheck.defaultVolume {
        didSet { engine.mainMixerNode.outputVolume = Float(SoundCheck.safeGain(volume: volume)) }
    }

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private var format: AVAudioFormat?
    @ObservationIgnored private var noiseCache: [SoundCheck.Noise: AVAudioPCMBuffer] = [:]
    @ObservationIgnored private var sweepBuffer: AVAudioPCMBuffer?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Bumped on every start/stop, so a finished buffer's callback never ends a newer sound.
    @ObservationIgnored private var generation = 0

    private func prepare() throws -> AVAudioFormat {
        if let format, engine.isRunning { return format }
        #if os(iOS)
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try AVAudioSession.sharedInstance().setActive(true)
        #endif
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let f = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48_000, channels: 2)!
        if format == nil || format?.sampleRate != f.sampleRate {
            noiseCache.removeAll()
            sweepBuffer = nil
            if engine.attachedNodes.contains(player) { engine.detach(player) }
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: f)
        }
        engine.mainMixerNode.outputVolume = Float(SoundCheck.safeGain(volume: volume))
        engine.prepare()
        try engine.start()
        format = f
        return f
    }

    /// Stops whatever plays, with a short fade so it never clicks.
    func stop() {
        generation += 1
        task?.cancel()
        task = nil
        if player.isPlaying {
            let target = engine.mainMixerNode.outputVolume
            Task {
                for step in stride(from: 1.0, through: 0, by: -0.25) {
                    engine.mainMixerNode.outputVolume = target * Float(step)
                    try? await Task.sleep(for: .milliseconds(8))
                }
                player.stop()
                engine.mainMixerNode.outputVolume = Float(SoundCheck.safeGain(volume: volume))
            }
        }
        playing = nil
        sweepHz = nil
    }

    /// Ends the session: stops and releases the audio hardware.
    func shutDown() {
        stop()
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            engine.stop()
        }
    }

    func toggle(_ what: Playing) {
        if playing == what { stop() } else { play(what) }
    }

    private func play(_ what: Playing) {
        stop()
        player.stop()
        guard let f = try? prepare() else { return }
        generation += 1
        let gen = generation
        playing = what
        switch what {
        case .chime(let channel):
            schedule(stereo(SoundCheck.chime(sampleRate: f.sampleRate), channel, f), loops: false, gen: gen)
        case .balanceSequence:
            let mono = SoundCheck.chime(sampleRate: f.sampleRate)
            task = Task {
                for channel in SoundCheck.Channel.allCases {
                    guard !Task.isCancelled, gen == generation else { return }
                    playing = .balanceSequence(channel)
                    enqueue(stereo(mono, channel, f))
                    try? await Task.sleep(for: .milliseconds(860))
                }
                if gen == generation { playing = nil }
            }
        case .noise(let noise):
            let buffer = noiseCache[noise] ?? {
                let loop = SoundCheck.noiseLoop(noise, sampleRate: f.sampleRate)
                let b = Self.buffer(left: loop.left, right: loop.right, format: f)
                noiseCache[noise] = b
                return b
            }()
            schedule(buffer, loops: true, gen: gen)
        case .tone(let hz):
            let mono = SoundCheck.toneLoop(hz: hz, sampleRate: f.sampleRate)
            schedule(Self.buffer(left: mono, right: mono, format: f), loops: true, gen: gen)
        case .sweep:
            let buffer = sweepBuffer ?? {
                let mono = SoundCheck.sweep(sampleRate: f.sampleRate)
                let b = Self.buffer(left: mono, right: mono, format: f)
                sweepBuffer = b
                return b
            }()
            schedule(buffer, loops: false, gen: gen)
            task = Task {
                let start = Date()
                while !Task.isCancelled, gen == generation {
                    let p = Date().timeIntervalSince(start) / SoundCheck.sweepDuration
                    if p >= 1 { break }
                    sweepHz = SoundCheck.sweepHz(progress: p)
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, loops: Bool, gen: Int) {
        player.scheduleBuffer(buffer, at: nil, options: loops ? .loops : [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == gen else { return }
                self.playing = nil
                self.sweepHz = nil
            }
        }
        player.play()
    }

    private func enqueue(_ buffer: AVAudioPCMBuffer) {
        player.scheduleBuffer(buffer, completionHandler: nil)
        player.play()
    }

    private func stereo(_ mono: [Float], _ channel: SoundCheck.Channel, _ f: AVAudioFormat) -> AVAudioPCMBuffer {
        let g = channel.gains
        return Self.buffer(left: mono.map { $0 * g.left }, right: mono.map { $0 * g.right }, format: f)
    }

    private static func buffer(left: [Float], right: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer {
        let n = min(left.count, right.count)
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        left.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: n) }
        right.withUnsafeBufferPointer { b.floatChannelData![1].update(from: $0.baseAddress!, count: n) }
        return b
    }
}
