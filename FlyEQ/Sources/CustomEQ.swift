import Foundation
import RaceKit

/// The result of "Find my sound" an EQ was made from.
struct FoundSound: Codable, Hashable {
    /// The three controls in dB, as the test found them: bass, vocals, treble (`SoundAxes`), or bass, mids,
    /// treble (`ToneEQ`) for sounds found before 2026-12-08 (`axes` 1).
    var tone: [Double]
    /// Which controls `tone` holds: 1 `ToneEQ` (a basic-mode EQ), 2 `SoundAxes` (a graphic EQ).
    var axes = 2
    /// The factory tuning the test played on.
    var base: EQPreset
    var date: Date
    /// The Personal Tuning that played on top during the search (empty: off; nil: found before this was recorded).
    /// The found EQ is chosen with it, so a changed tuning adds to it or leaves a gap (`AppModel.tuningChanged`).
    var tuning: [PEQBand]?
    /// What the blind comparisons chose per control, before any dragging on the result (nil: found before this was
    /// recorded, 2026-12-16). Same axes as `tone`.
    var chosen: [Double]?

    /// Marks these EQs in lists, the same symbol that starts "Find my sound".
    static let symbol = "music.note.list"

    private enum CodingKeys: String, CodingKey { case tone, axes, baseIndex, date, tuning, chosen }

    init(tone: [Double], axes: Int = 2, base: EQPreset, date: Date = .now, tuning: [PEQBand]? = nil, chosen: [Double]? = nil) {
        self.chosen = chosen
        self.tone = tone
        self.axes = axes
        self.base = base
        self.date = date
        self.tuning = tuning
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tone = try c.decode([Double].self, forKey: .tone)
        axes = try c.decodeIfPresent(Int.self, forKey: .axes) ?? 1
        base = EQPreset(rawValue: UInt8(clamping: try c.decode(Int.self, forKey: .baseIndex))) ?? .slEQ
        date = try c.decode(Date.self, forKey: .date)
        tuning = try c.decodeIfPresent([PEQBand].self, forKey: .tuning)
        chosen = try c.decodeIfPresent([Double].self, forKey: .chosen).flatMap { $0.count == 3 ? $0 : nil }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tone, forKey: .tone)
        try c.encode(axes, forKey: .axes)
        try c.encode(Int(base.rawValue), forKey: .baseIndex)
        try c.encode(date, forKey: .date)
        try c.encodeIfPresent(tuning, forKey: .tuning)
        try c.encodeIfPresent(chosen, forKey: .chosen)
    }

    var names: [String] { axes == 1 ? ToneEQ.names : SoundAxes.names }
    /// The EQ the test made from `tone`.
    var mode: EQMode { axes == 1 ? .basic : .graphic }
    var bands: [PEQBand] { axes == 1 ? ToneEQ.bands(tone) : SoundAxes.bands(tone) }
}

extension CustomEQ {
    /// Still exactly what "Find my sound" found (not adjusted since).
    var isUnchangedFind: Bool {
        guard let found else { return false }
        return base == found.base && bands == found.bands
    }

    /// Icon for a list row: a found EQ, a described one (✨), or a plain custom curve.
    var rowSymbol: String { found != nil ? FoundSound.symbol : (described ? "sparkles" : "waveform.path.ecg") }
    /// Found and described EQs are tinted so they stand out from hand-made ones.
    var rowTinted: Bool { found != nil || described }
    /// A one-line note under the name for the special kinds.
    var rowSubtitle: String? {
        if found != nil { return String(localized: "Your personal sound") }
        if described { return String(localized: "Built from your description") }
        return nil
    }
}

/// A user-defined EQ curve. Only parameters, never raw RACE bytes (CLAUDE.md, Phase 5): the app always builds
/// the command itself via `FlyccCommand.realtimePEQ`, which validates every value.
struct CustomEQ: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var bands: [PEQBand]
    /// How the curve is edited: three tone controls, ten fixed bands, or free parametric bands.
    var mode: EQMode = .basic
    /// Bass, mid and treble in dB (`ToneEQ`); only meaningful in `.basic`, where it defines `bands`.
    var tone: [Double] = [0, 0, 0]
    /// The factory tuning the bands are added to (nil = flat, the bands alone).
    /// `0x0E03` replaces the preset curve, so without a base the buds lose their tuning.
    var base: EQPreset? = .slEQ
    /// Colour theme of the share card (`PresetTheme`); nil = derived from the id.
    var theme: Int?
    /// The curve last saved to a slot on the buds (as the buds store it), used to recognise that slot.
    var slotBands: [PEQBand]?
    /// The bands and base the slot was written from: when they differ now, the copy on the buds is outdated.
    var slotSource: [PEQBand]?
    var slotBase: EQPreset?
    /// The hearing compensation baked into the slot when it was written (nil = none).
    var slotHearing: [PEQBand]?
    /// The music limiter level (dB) the slot's headroom was made for ("Clean Bass"); nil = written without headroom.
    var slotLimit: Double?
    /// `slotBands` for the old layout (Max V3 TB), whose slots hold only coefficients: what was written, to recognise
    /// the slot. nil on the AB157x layout.
    var slotCoef: Data?
    /// Set when "Find my sound" made this EQ: its original result. Stays when the EQ is adjusted later.
    var found: FoundSound?
    /// Set when "Describe your sound" built this EQ from a description (marks the row with a ✨).
    var described = false
    /// What "Describe a change" did to it, each change on its own (nil: nothing yet).
    var changes: EQChangeLog?
    /// How the EQ was edited before the first of them.
    var modeBeforeChanges: EQMode?

    var advanced: Bool { mode == .parametric }

    init(id: UUID = UUID(), name: String, bands: [PEQBand], mode: EQMode = .graphic, tone: [Double] = [0, 0, 0],
         base: EQPreset? = .slEQ) {
        self.id = id
        self.name = name
        self.bands = bands
        self.mode = mode
        self.tone = tone
        self.base = base
    }

    private enum CodingKeys: String, CodingKey { case id, name, bands, advanced, mode, tone, baseIndex, theme, slotBands, slotSource, slotBase, slotHearing, slotLimit, slotCoef, found, described, changes, modeBeforeChanges }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(bands, forKey: .bands)
        try c.encode(mode.rawValue, forKey: .mode)
        try c.encode(advanced, forKey: .advanced)  // read by older builds
        try c.encode(tone, forKey: .tone)
        try c.encode(base.map { Int($0.rawValue) } ?? -1, forKey: .baseIndex)
        try c.encodeIfPresent(theme, forKey: .theme)
        try c.encodeIfPresent(slotBands, forKey: .slotBands)
        try c.encodeIfPresent(slotSource, forKey: .slotSource)
        try c.encodeIfPresent(slotBase.map { Int($0.rawValue) }, forKey: .slotBase)
        try c.encodeIfPresent(slotHearing, forKey: .slotHearing)
        try c.encodeIfPresent(slotLimit, forKey: .slotLimit)
        try c.encodeIfPresent(slotCoef, forKey: .slotCoef)
        try c.encodeIfPresent(found, forKey: .found)
        if described { try c.encode(true, forKey: .described) }
        try c.encodeIfPresent(changes, forKey: .changes)
        try c.encodeIfPresent(modeBeforeChanges?.rawValue, forKey: .modeBeforeChanges)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        bands = try c.decode([PEQBand].self, forKey: .bands)
        if let raw = try c.decodeIfPresent(Int.self, forKey: .mode), let m = EQMode(rawValue: raw) {
            mode = m
        } else {
            let advanced = try c.decodeIfPresent(Bool.self, forKey: .advanced) ?? !GraphicEQ.matches(bands)
            mode = advanced ? .parametric : .graphic
        }
        tone = try c.decodeIfPresent([Double].self, forKey: .tone) ?? [0, 0, 0]
        let baseIndex = try c.decodeIfPresent(Int.self, forKey: .baseIndex) ?? 0
        base = baseIndex < 0 ? nil : EQPreset(rawValue: UInt8(clamping: baseIndex)) ?? .slEQ
        theme = try c.decodeIfPresent(Int.self, forKey: .theme)
        slotBands = try c.decodeIfPresent([PEQBand].self, forKey: .slotBands)
        slotSource = try c.decodeIfPresent([PEQBand].self, forKey: .slotSource)
        slotBase = try c.decodeIfPresent(Int.self, forKey: .slotBase).flatMap { EQPreset(rawValue: UInt8(clamping: $0)) }
        slotHearing = try c.decodeIfPresent([PEQBand].self, forKey: .slotHearing)
        slotLimit = try c.decodeIfPresent(Double.self, forKey: .slotLimit)
        slotCoef = try c.decodeIfPresent(Data.self, forKey: .slotCoef)
        found = try? c.decodeIfPresent(FoundSound.self, forKey: .found)
        described = try c.decodeIfPresent(Bool.self, forKey: .described) ?? false
        changes = (try? c.decodeIfPresent(EQChangeLog.self, forKey: .changes)) ?? nil
        modeBeforeChanges = ((try? c.decodeIfPresent(Int.self, forKey: .modeBeforeChanges)) ?? nil).flatMap(EQMode.init)
    }

    /// A flat new curve on top of `base` (the preset that is playing, so the sound does not change when applied).
    static func new(named name: String, base: EQPreset? = .slEQ) -> CustomEQ {
        CustomEQ(name: name, bands: ToneEQ.bands([0, 0, 0]), mode: .basic, base: base)
    }

    /// Templates earlier versions created on first launch. The list now starts empty; untouched copies of these
    /// are removed when loading (see `CustomEQStore.load`). The names are the German ones those versions stored.
    private static let formerStarters: [(name: String, gains: [Double])] = [
        ("Flach", []),
        ("Bass-Boost", [5, 5, 3, 1]),
        ("Klare Stimmen", [-1, -1, -1, 0, 0, 1, 3, 3, 1, 0]),
    ]

    var isUntouchedFormerStarter: Bool {
        Self.formerStarters.contains { name == $0.name && mode == .graphic && base == .slEQ && bands == GraphicEQ.bands($0.gains) }
    }

    /// Values clamped and band count limited, so a stored or edited curve is always sendable, and the mode
    /// consistent with the bands.
    var sanitized: CustomEQ {
        var copy = self
        copy.bands = Array(bands.prefix(AirohaPEQ.maxBands)).map(\.clamped)
        if copy.bands.isEmpty { copy.bands = GraphicEQ.bands([]) }
        copy.tone = (0..<3).map { i in i < tone.count ? min(max(tone[i].rounded(), ToneEQ.range.lowerBound), ToneEQ.range.upperBound) : 0 }
        if copy.mode != .parametric, !GraphicEQ.matches(copy.bands) { copy.mode = .parametric }
        if copy.mode == .basic, copy.bands != ToneEQ.bands(copy.tone) { copy.mode = .graphic }
        return copy
    }

    /// Whether switching to `target` keeps the curve exactly (otherwise the app asks first).
    func switchIsLossless(to target: EQMode) -> Bool {
        switch target {
        case .parametric: true
        case .graphic: mode != .parametric || GraphicEQ.matches(bands)
        case .basic: mode == .basic || bands == ToneEQ.bands(tone) || ToneEQ.represents(bands)
        }
    }

    /// Switches the editing mode. Going to a simpler mode approximates the curve.
    func withMode(_ target: EQMode) -> CustomEQ {
        var copy = self
        switch target {
        case .parametric:
            break
        case .graphic:
            if !GraphicEQ.matches(bands) { copy.bands = GraphicEQ.approximating(bands) }
        case .basic:
            // Unchanged since basic mode: keep the stored tone values (rounding makes the fit ambiguous).
            if bands != ToneEQ.bands(tone) {
                let graphic = GraphicEQ.matches(bands) ? bands : GraphicEQ.approximating(bands)
                copy.tone = ToneEQ.fit(graphic)
            }
            copy.bands = ToneEQ.bands(copy.tone)
        }
        copy.mode = target
        return copy
    }

    /// Basic mode: sets one tone control and rebuilds the bands from it.
    func withTone(_ index: Int, _ gain: Double) -> CustomEQ {
        var copy = self
        copy.tone[index] = min(max(gain.rounded(), ToneEQ.range.lowerBound), ToneEQ.range.upperBound)
        copy.bands = ToneEQ.bands(copy.tone)
        return copy
    }
}

enum EQMode: Int, CaseIterable, Identifiable, Hashable {
    case basic = 0, graphic = 1, parametric = 2
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .basic: String(localized: "Simple")
        case .graphic: String(localized: "10-Band")
        case .parametric: String(localized: "Parametric")
        }
    }
    var summary: String {
        switch self {
        case .basic: String(localized: "Bass, mids and treble, ±6 dB")
        case .graphic: String(localized: "10 octave bands from 32 Hz to 16 kHz, ±12 dB")
        case .parametric: String(localized: "Free bands: frequency, gain and Q")
        }
    }
}

/// Basic mode: three tone controls spread over the ten graphic bands with soft overlaps.
/// The three controls "Find my sound" compares. Not `ToneEQ`: its mids are so broad that after level matching
/// "more mids" sounds like less bass and treble, a choice the other two already ask. Vocals instead is a narrower
/// presence bump around 2 kHz (1–4 kHz), which bass and treble cannot make. The result is a graphic EQ (whole dB per
/// band), so what plays in the test is exactly what is saved. Android mirror: `SoundAxes` in `CustomEq.kt`.
enum SoundAxes {
    static let names = [String(localized: "Bass"), String(localized: "Vocals"), String(localized: "Treble")]
    /// Share of each control per graphic band (32 Hz … 16 kHz).
    static let weights: [[Double]] = [
        [0.85, 0.85, 0.65, 0.25, 0, 0, 0, 0, 0, 0],
        [0, 0, 0, 0, 0, 0.25, 0.8, 0.4, 0, 0],
        [0, 0, 0, 0, 0, 0, 0, 0.2, 0.85, 0.85],
    ]

    static func gains(_ tone: [Double]) -> [Double] {
        (0..<GraphicEQ.frequencies.count).map { i in
            (0..<3).reduce(0.0) { $0 + weights[$1][i] * (($1 < tone.count) ? tone[$1] : 0) }.rounded()
        }
    }

    static func bands(_ tone: [Double]) -> [PEQBand] { GraphicEQ.bands(gains(tone)) }
}

enum ToneEQ {
    static let range: ClosedRange<Double> = -6...6
    static let names = [String(localized: "Bass"), String(localized: "Mids"), String(localized: "Treble")]
    static let ranges = ["20–250 Hz", "250 Hz–4 kHz", "4–16 kHz"]
    static let details = [
        String(localized: "Foundation: bass instruments, kick drum, sub-bass"),
        String(localized: "Body and presence: voices, guitars, piano"),
        String(localized: "Brilliance and air: cymbals, overtones, sibilance"),
    ]
    /// Share of each tone control per graphic band (32 Hz … 16 kHz).
    static let weights: [[Double]] = [
        [0.85, 0.85, 0.65, 0.25, 0, 0, 0, 0, 0, 0],
        [0, 0, 0.1, 0.45, 0.8, 0.8, 0.55, 0.15, 0, 0],
        [0, 0, 0, 0, 0, 0, 0.15, 0.55, 0.85, 0.85],
    ]

    static func gains(_ tone: [Double]) -> [Double] {
        (0..<GraphicEQ.frequencies.count).map { i in
            (0..<3).reduce(0.0) { $0 + weights[$1][i] * (($1 < tone.count) ? tone[$1] : 0) }.rounded()
        }
    }

    static func bands(_ tone: [Double]) -> [PEQBand] { GraphicEQ.bands(gains(tone)) }

    /// Tone values that come closest to the given graphic bands (least squares, then rounded and clamped).
    static func fit(_ bands: [PEQBand]) -> [Double] {
        let g = bands.map(\.gain)
        var a = [[Double]](repeating: [0, 0, 0], count: 3)
        var b = [0.0, 0, 0]
        for r in 0..<3 {
            for c in 0..<3 { a[r][c] = zip(weights[r], weights[c]).reduce(0) { $0 + $1.0 * $1.1 } }
            b[r] = zip(weights[r], g).reduce(0) { $0 + $1.0 * $1.1 }
        }
        // Cramer's rule (3×3, well conditioned).
        func det(_ m: [[Double]]) -> Double {
            m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
                + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
        }
        let d = det(a)
        return (0..<3).map { k in
            var m = a
            for r in 0..<3 { m[r][k] = b[r] }
            return min(max((det(m) / d).rounded(), range.lowerBound), range.upperBound)
        }
    }

    /// True when the bands are exactly what some tone setting produces.
    static func represents(_ bands: [PEQBand]) -> Bool {
        GraphicEQ.matches(bands) && Self.bands(fit(bands)) == bands
    }
}

/// Names for the ten graphic bands, shown while adjusting them.
extension GraphicEQ {
    static let regions = ["Sub-bass", "Sub-bass", "Bass", "Low mids", "Low mids", "Mids", "Presence", "Presence", "Brilliance", "Brilliance"]
    static let regionDetails: [String: String] = [
        "Sub-bass": String(localized: "Lowest bass range, more punch than pitch"),
        "Bass": String(localized: "Bass instruments and kick drum"),
        "Low mids": String(localized: "Body of voices and instruments; too much sounds muddy"),
        "Mids": String(localized: "Core of voices and instruments"),
        "Presence": String(localized: "Speech clarity and localisation; too much sounds harsh"),
        "Brilliance": String(localized: "Overtones, cymbals and air"),
    ]
}

/// The simple EQ: ten octave bands at fixed frequencies. The sliders go in whole dB; typed values may have a decimal.
enum GraphicEQ {
    static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    /// One octave wide (Q ≈ 1.41), so neighbouring bands blend into a smooth curve.
    static let q = 1.4
    static let gainRange: ClosedRange<Double> = -12...12

    /// Ten bands from the given gains (missing ones are 0 dB).
    static func bands(_ gains: [Double]) -> [PEQBand] {
        frequencies.enumerated().map { i, f in
            PEQBand(frequency: f, gain: i < gains.count ? min(max(gains[i], gainRange.lowerBound), gainRange.upperBound) : 0, q: q)
        }
    }

    static func matches(_ bands: [PEQBand]) -> Bool {
        bands.count == frequencies.count
            && zip(bands, frequencies).allSatisfy { $0.isPlainPeaking && $0.frequency == $1 && $0.q == q && gainRange.contains($0.gain) }
    }

    /// The nearest simple curve for any set of bands. Neighbouring octave bands overlap (ten bands at +3 dB sum
    /// to about +4.2 dB), so the gains are solved so that the summed response at the ten frequencies matches,
    /// instead of copying the response values (which overshoots by roughly 40 %).
    static func approximating(_ bands: [PEQBand]) -> [PEQBand] {
        let target = AirohaPEQ.responseDB(bands, at: frequencies)
        var gains = target
        for _ in 0..<12 {
            let now = AirohaPEQ.responseDB(self.bands(gains), at: frequencies)
            gains = zip(gains, zip(target, now)).map { g, tn in
                min(max(g + 0.7 * (tn.0 - tn.1), gainRange.lowerBound), gainRange.upperBound)
            }
        }
        return self.bands(gains.map { $0.rounded() })
    }
}

/// Persists the user's curves, the active choice and the factory curves read from the buds in UserDefaults, per
/// device profile (`profile` nil: the keys of app versions without profiles, read once for the migration).
struct CustomEQStore {
    var profile: UUID?

    /// The key of `base` in this store's profile.
    func key(_ base: String) -> String { profile.map { "\(base)@\($0.uuidString)" } ?? base }

    private var stockKey: String { key("stockCurves.v1") }
    private var stockOwnerKey: String { key("stockCurves.owner") }

    /// The preset or slot the buds reported when the active custom EQ was chosen (`AppModel.liveOverSelection`).
    var activeOverSelection: Int? {
        get { defaults.object(forKey: key("activeOverSelection")) as? Int }
        nonmutating set { defaults.set(newValue, forKey: key("activeOverSelection")) }
    }

    /// The transparency level chosen for earbuds that forget it (Max V3 TB), 0.01 dB; nil = standard.
    var transparencyLevel: Int? {
        get { defaults.object(forKey: key("transparencyLevel")) as? Int }
        nonmutating set { defaults.set(newValue, forKey: key("transparencyLevel")) }
    }

    /// "Clean Bass" is on for these earbuds (`AppModel.cleanBass`).
    var cleanBass: Bool {
        get { defaults.bool(forKey: key("cleanBass")) }
        nonmutating set { defaults.set(newValue, forKey: key("cleanBass")) }
    }

    /// The music limiter level last read from these earbuds (dB).
    /// The note that suggests the bass fix was closed or followed for these headphones.
    var bassFixSuggested: Bool {
        get { defaults.bool(forKey: key("bassFixSuggested")) }
        nonmutating set { defaults.set(newValue, forKey: key("bassFixSuggested")) }
    }

    var musicLimit: Double? {
        get { defaults.object(forKey: key("musicLimit")) as? Double }
        nonmutating set { defaults.set(newValue, forKey: key("musicLimit")) }
    }

    /// Chip and firmware the cached factory curves were read from.
    var stockOwner: String? {
        get { defaults.string(forKey: stockOwnerKey) }
        nonmutating set { defaults.set(newValue, forKey: stockOwnerKey) }
    }

    func loadStock() -> [EQPreset: StockCurve] {
        guard let data = defaults.data(forKey: stockKey),
              let raw = try? JSONDecoder().decode([UInt8: StockCurve].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: raw.compactMap { k, v in EQPreset(rawValue: k).map { ($0, v) } })
    }

    func saveStock(_ curves: [EQPreset: StockCurve]) {
        let raw = Dictionary(uniqueKeysWithValues: curves.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(raw) { defaults.set(data, forKey: stockKey) }
    }

    /// Demo mode (`-demo`) keeps its own EQs, so trying things out never touches the real ones.
    let defaults = ProcessInfo.processInfo.arguments.contains("-demo")
        ? UserDefaults(suiteName: "io.github.janhurn9400.FlyEQ.demo") ?? .standard
        : .standard
    private var listKey: String { key("customEQs.v2") }
    private var activeKey: String { key("activeCustomEQ.v2") }

    /// Every key a profile owns, for copying older data into the first profile and for deleting a profile.
    static let profileKeys = ["stockCurves.v1", "stockCurves.owner", "activeOverSelection", "customEQs.v2",
                              "activeCustomEQ.v2", "hearingCompensation.v1", "cleanBass", "musicLimit", "limiterBackup",
                              "bassFixUnlocked", "bassFixSuggested", "transparencyLevel"]

    func load() -> [CustomEQ] {
        guard let data = defaults.data(forKey: listKey),
              let list = try? JSONDecoder().decode([CustomEQ].self, from: data) else { return [] }
        return list.map(\.sanitized).filter { !$0.isUntouchedFormerStarter }
    }

    func save(_ list: [CustomEQ]) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: listKey) }
    }

    var activeID: UUID? {
        get { defaults.string(forKey: activeKey).flatMap(UUID.init(uuidString:)) }
        nonmutating set { defaults.set(newValue?.uuidString, forKey: activeKey) }
    }
}

extension PEQBand {
    var frequencyText: String {
        frequency >= 1000
            ? "\((frequency / 1000).formatted(.number.precision(.fractionLength(0...1)))) kHz"
            : "\(Int(frequency.rounded())) Hz"
    }

    var gainText: String {
        "\(gain >= 0 ? "+" : "−")\(abs(gain).formatted(.number.precision(.fractionLength(1)))) dB"
    }

    var qText: String { "Q \(q.formatted(.number.precision(.fractionLength(1...2))))" }
}
