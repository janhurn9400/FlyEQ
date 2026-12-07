import AVFoundation
#if os(macOS)
import CoreAudio
#endif

/// Notices when audio starts playing, so a live EQ curve can be sent again. The earbuds' sound processor runs only
/// while audio streams to them: a live curve (`0x0E03`) sent while nothing plays is refused, and when the stream
/// starts the buds load their stored EQ. Mac: the default output device starts running (any app). iPhone: another
/// app starts audio (only seen while FlyEQ is in the foreground; `check()` also polls it).
@MainActor
final class PlaybackWatcher {
    private let onStart: () -> Void

    init(onStart: @escaping () -> Void) {
        self.onStart = onStart
        #if os(macOS)
        watchDefaultOutput()
        #else
        NotificationCenter.default.addObserver(forName: AVAudioSession.silenceSecondaryAudioHintNotification,
                                               object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt
            guard raw.flatMap(AVAudioSession.SilenceSecondaryAudioHintType.init) == .begin else { return }
            MainActor.assumeIsolated { self?.onStart() }
        }
        #endif
    }

    /// Something plays now (iPhone: another app's audio; Mac: the default output runs). A hint for the UI only.
    static var isPlaying: Bool {
        #if DEBUG
        // Screenshot mode (`-demoName`): pretend music plays, so no "start your music" hints show up.
        if UserDefaults.standard.string(forKey: "demoName") != nil { return true }
        #endif
        #if os(iOS)
        return AVAudioSession.sharedInstance().isOtherAudioPlaying
        #else
        var address = defaultOutputAddress
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        guard id != kAudioObjectUnknown else { return false }
        var running = runningAddress
        var value = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &running, 0, nil, &size, &value) == noErr && value != 0
        #endif
    }

    #if os(iOS)
    private var wasPlaying = false

    /// Called now and then while the app is visible: another app's audio may have started meanwhile.
    func check() {
        let playing = AVAudioSession.sharedInstance().isOtherAudioPlaying
        defer { wasPlaying = playing }
        if playing, !wasPlaying { onStart() }
    }
    #endif

    #if os(macOS)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var running = false

    private static var defaultOutputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                   mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static var runningAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                   mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private lazy var runningListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        Task { @MainActor in self?.runningChanged() }
    }

    private func watchDefaultOutput() {
        var address = Self.defaultOutputAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            Task { @MainActor in self?.followDefaultOutput() }
        }
        followDefaultOutput()
    }

    /// Listens to the current default output (it changes when the earbuds connect or another output is chosen).
    private func followDefaultOutput() {
        var address = Self.defaultOutputAddress
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        guard id != device else { return }
        var running = Self.runningAddress
        if device != kAudioObjectUnknown {
            AudioObjectRemovePropertyListenerBlock(device, &running, .main, runningListener)
        }
        device = id
        self.running = false
        if id != kAudioObjectUnknown {
            AudioObjectAddPropertyListenerBlock(id, &running, .main, runningListener)
            runningChanged()
        }
    }

    private func runningChanged() {
        var address = Self.runningAddress
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return }
        let now = value != 0
        defer { running = now }
        if now, !running { onStart() }
    }
    #endif
}
