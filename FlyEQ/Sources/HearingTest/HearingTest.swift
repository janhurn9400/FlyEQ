import Foundation
import Observation
import RaceKit

/// Runs the hearing test: right ear, then left, eight frequencies each, one `HearingSearch` per frequency. During
/// the test the earbuds play their factory tuning (no own EQ, no compensation) with noise cancellation on; both are
/// approved commands and are restored afterwards. The result is a `HearingCompensation` that the app lays over every
/// EQ. Also opens on an existing result to adjust it (`adjust: true`).
@MainActor
@Observable
final class HearingTest {
    enum Phase: Equatable {
        case intro, running, result
    }

    /// What the test sets up before the first tone (takes a few seconds; shown so it does not look stuck).
    enum Prep: Equatable {
        case audio, tuning, noise, volume
    }

    /// Why the test waits.
    enum Hold: Equatable {
        case none, user, volume, output, ear
        /// Noise cancellation is off (the buds report another mode): quiet tones would drown in the surroundings.
        case noise
    }

    let model: AppModel
    private(set) var phase = Phase.intro
    private(set) var hold = Hold.none
    /// Set while getting ready, nil once the tones start.
    private(set) var preparing: Prep?
    private(set) var ear = HearingEar.right
    private(set) var done = 0
    /// A tap during a silent catch step: shown briefly.
    private(set) var falseTap = false
    /// The result comes from a test just taken (Discard / Keep), not from opening an existing one (Remove / Done).
    private(set) var isNew = false

    /// Eight pitches per ear plus the 1 kHz retest.
    static let total = (HearingProfile.frequencies.count + 1) * HearingEar.allCases.count
    /// The 1 kHz retest may differ this much (dB) before the result counts as uncertain.
    static let retestTolerance = 10.0
    /// Taps at silence over the whole test from which the result counts as uncertain.
    static let falseTapLimit = 3
    /// Shortest time after a tone in which a tap still counts for it (s).
    static let responseWindow = 0.8

    private let tone = HearingTonePlayer()
    private var tapped = false
    private var task: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    private var previousEQ: AppModel.EQChoice?
    private var previousNoise: NoiseControl?
    private var previousVolume: Float?
    /// The compensation before this window opened: Discard goes back to it.
    private let previousHearing: HearingCompensation?
    /// The profile this test belongs to: its result never goes into another one.
    private let profile: UUID?
    private let base: EQPreset

    init(model: AppModel, adjust: Bool = false) {
        self.model = model
        base = model.hearingTestBase
        previousHearing = model.hearing
        profile = model.currentProfileID
        if adjust, model.hearing != nil { phase = .result }
    }

    var progress: Double { Double(done) / Double(Self.total) }

    // MARK: Flow

    func start() {
        guard phase == .intro, !model.isBusyWithEarbuds else { return }
        stopTask?.cancel()  // the last test's stream is needed again
        previousEQ = model.eqChoice
        previousNoise = model.session.noiseControl
        // Factory tuning without own changes or compensation, and quiet surroundings: set up in `prepare()`, one
        // step after the other.
        done = 0
        model.hearingSuspended = true
        phase = .running
        task = Task { await run() }
    }

    func heard() {
        guard phase == .running, hold == .none else { return }
        tapped = true
    }

    func pause() { if hold == .none { hold = .user } }

    func resume() {
        if hold == .noise { model.setNoise(.anc); return }  // continues by itself once the buds report it
        if hold == .volume, SystemVolume.canSet { SystemVolume.set(SystemVolume.target) }
        if hold == .user || hold == .ear || (hold == .volume && SystemVolume.isOnTarget)
            || (hold == .output && SystemVolume.isBluetoothOutput) {
            hold = .none
        }
    }

    /// Cancel or Discard: everything as before this window opened.
    func cancel() {
        task?.cancel()
        if phase == .running {
            restoreSurroundings()
            stopToneAfterRestore()
        } else {
            tone.stop()
        }
        if model.currentProfileID == profile, model.hearing != previousHearing { model.hearing = previousHearing }
    }

    /// Remove the compensation altogether.
    func remove() {
        if model.currentProfileID == profile { model.hearing = nil }
    }

    /// Take the test again (from an existing result).
    func retake() {
        isNew = false
        phase = .intro
    }

    private func restoreSurroundings() {
        model.hearingSuspended = false
        model.restore(previousEQ)
        if let previousNoise {
            // The EQ command goes first; noise control after it so the two do not overlap. Compared only then: a
            // test cancelled while getting ready may still be switching noise cancellation on.
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                await waitForCommands()
                model.setNoise(previousNoise)
            }
        }
        if let previousVolume { SystemVolume.set(previousVolume) }
        previousVolume = nil
    }

    // MARK: Test loop

    /// One change at a time, with the audio stream already running. The earbuds' sound processor runs only while
    /// audio streams to them (live EQ commands are refused otherwise), and switching the preset while the stream
    /// starts hung the firmware (dropped connection on Mac and Android, 2026-12-06). So: open the stream (silence)
    /// first, let it settle, then lay the factory tuning on live (no preset switch), then noise control and volume.
    private func prepare() async {
        defer { preparing = nil }
        preparing = .audio
        do { try tone.start() } catch { model.errorMessage = error.localizedDescription }
        try? await Task.sleep(for: .seconds(1.5))
        if Task.isCancelled { return }
        preparing = .tuning
        model.playForHearingTest(base)
        await waitForCommands()
        if model.session.noiseControl != .anc {
            preparing = .noise
            try? await Task.sleep(for: .milliseconds(400))
            model.setNoise(.anc)
            await waitForCommands()
        }
        try? await Task.sleep(for: .milliseconds(400))
        if Task.isCancelled { return }
        preparing = .volume
        if SystemVolume.canSet {
            previousVolume = SystemVolume.current
            SystemVolume.set(SystemVolume.target)
        }
        try? await Task.sleep(for: .seconds(1))
    }

    /// Closes the audio stream only once the EQ is back, so the restore lands while the stream still runs.
    private func stopToneAfterRestore() {
        stopTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            await waitForCommands()
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            tone.stop()
        }
    }

    /// Waits until no EQ or noise control command is on its way (at most 10 s).
    private func waitForCommands() async {
        for _ in 0..<100 where model.isSendingCommands {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
        }
    }

    /// One pitch on one ear: a coarse and a fine run (a third when they disagree). Nil when cancelled.
    private func measure(_ index: Int, ear e: HearingEar, estimate: Double?) async -> HearingSearch? {
        var search = HearingSearch(catchTrial: Bool.random(), startLevel: HearingSearch.startLevel(estimate: estimate),
                                   orient: estimate == nil)
        while let step = search.current {
            await waitWhileHeld()
            if Task.isCancelled { return nil }
            tapped = false
            guard await tone.play(frequency: HearingProfile.frequencies[index], level: step.level, ear: e) else {
                // No sound came out (another app took the audio, the output changed): never count that as "not heard".
                if Task.isCancelled { return nil }
                if hold == .none { hold = .user }
                continue
            }
            // Time to react, the Bluetooth delay included, and a pause of random length so the next tone is not
            // predictable. A tap anywhere in it belongs to this tone: near the threshold people often notice only
            // the last pulse, and a late tap must not count for the next, louder step.
            try? await Task.sleep(for: .seconds(Self.responseWindow + Double.random(in: 0...0.4)))
            if Task.isCancelled { return nil }
            if hold != .none { continue }  // paused meanwhile: play this step again
            if tapped {
                if step.level == nil { flashFalseTap() }
                search.tap()
            } else {
                search.timeout()
            }
        }
        return search
    }

    private func run() async {
        await prepare()
        let notHeardLevel = HearingSearch.ceiling + HearingSearch.step
        var thresholds: [HearingEar: [Double]] = [:]
        var notHeard = Set<Double>()
        var inconsistent = false
        var falseTaps = 0
        for e in HearingEar.allCases {
            ear = e
            if e == .left {
                hold = .ear  // short pause with "now the left ear"
                await waitWhileHeld()
            }
            var measured = [Double?](repeating: nil, count: HearingProfile.frequencies.count)
            for index in HearingProfile.order {
                // Start a little below what is expected (the other ear at this pitch, else the nearest pitch
                // measured); without any estimate a coarse orientation run comes first.
                let estimate = thresholds[.right]?[index] ?? HearingProfile.nearestMeasured(index, in: measured)
                guard let search = await measure(index, ear: e, estimate: estimate) else { return }
                measured[index] = search.threshold ?? notHeardLevel
                falseTaps += search.falseTaps
                if search.notHeard { notHeard.insert(HearingProfile.frequencies[index]) }
                done += 1
            }
            var values = measured.map { $0 ?? notHeardLevel }
            // Reliability: 1 kHz once more, now with practice. The two results are averaged; far apart, the
            // result says so.
            let k = HearingProfile.order[0]
            guard let again = await measure(k, ear: e, estimate: values[k]) else { return }
            let second = again.threshold ?? notHeardLevel
            falseTaps += again.falseTaps
            if abs(second - values[k]) > Self.retestTolerance { inconsistent = true }
            values[k] = (values[k] + second) / 2
            done += 1
            thresholds[e] = values
        }
        if falseTaps >= Self.falseTapLimit { inconsistent = true }
        finish(HearingCompensation(left: thresholds[.left]!, right: thresholds[.right]!, notHeard: notHeard.sorted(),
                                   strength: previousHearing?.strength ?? HearingProfile.defaultStrength,
                                   inconsistent: inconsistent ? true : nil))
    }

    /// The test is over: the user's own EQ plays again, now with the new compensation on top.
    private func finish(_ result: HearingCompensation) {
        model.hearing = result  // still suspended: nothing is sent yet
        restoreSurroundings()
        stopToneAfterRestore()
        isNew = true
        phase = .result
    }

    /// Waits while paused; also pauses by itself when the volume or the output changes.
    private func waitWhileHeld() async {
        while !Task.isCancelled {
            if hold == .none {
                if !SystemVolume.isBluetoothOutput { hold = .output }
                else if !SystemVolume.isOnTarget { hold = .volume }
                else if ancOff { hold = .noise }
                else { return }
            }
            try? await Task.sleep(for: .milliseconds(250))
            if hold == .noise, !ancOff { hold = .none }
            if hold == .volume, SystemVolume.isOnTarget, !SystemVolume.canSet { hold = .none }
            if hold == .output, SystemVolume.isBluetoothOutput { hold = .none }
        }
    }

    /// The buds report a noise mode other than noise cancellation (nil = unknown, then the test does not wait).
    private var ancOff: Bool {
        guard let mode = model.session.noiseControl else { return false }
        return mode != .anc
    }

    private func flashFalseTap() {
        falseTap = true
        Task { try? await Task.sleep(for: .seconds(2.5)); falseTap = false }
    }

    #if DEBUG
    /// Debug: straight to the result (screenshots, `-showHearingResult`).
    func showSample() {
        // Thresholds that reproduce the maintainer's own test (+3 dB at 500 Hz, +2 dB at 1 kHz at 70 %,
        // lows 11 dB weaker), so screenshots show a real result instead of made-up numbers.
        let measured: [Double] = [-70.6, -67.1, -73.1, -79.9, -81.4, -80.2, -74.9, -71.0]
        var hearing = HearingCompensation(left: measured, right: measured)
        hearing.strength = 0.7
        model.hearing = hearing
        done = Self.total
        isNew = true
        phase = .result
    }
    #endif

    // MARK: Result

    var hearing: HearingCompensation? { model.hearing }
    var gains: [Double] { model.hearing?.gains ?? [] }

    var strength: Double {
        get { model.hearing?.strength ?? HearingProfile.defaultStrength }
        set { model.hearing?.strength = newValue }
    }

    var enabled: Bool {
        get { model.hearing?.enabled ?? false }
        set { model.hearing?.enabled = newValue }
    }
}
