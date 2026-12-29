import Foundation
import Observation

public enum BudsError: Error, Equatable, Sendable {
    case notConnected
    case blocked(String)
    case timeout
    case rejected
    case verificationFailed(String)
    /// The buds report a chip the write commands were not verified on; the session stays read only.
    case unverifiedChip(String)
}

/// What the buds report about themselves (NVKEY `0x1002` chip name, `0xFC06` firmware, read only).
public struct ChipInfo: Equatable, Sendable {
    public var name: String
    public var firmware: String?

    public init(name: String, firmware: String? = nil) {
        self.name = name
        self.firmware = firmware
    }

    public static let nameKey: UInt16 = 0x1002
    public static let firmwareKey: UInt16 = 0xFC06

    /// Chip families whose write commands (Flycc channel `0x2100`, `0x0E03`) were verified on real buds.
    /// AB1571AM was tested; Flycc and the Airoha SDK treat the whole AB157x family the same way.
    public static let verifiedFamilies = ["AB157"]

    /// Writes are allowed only for a verified family.
    public var isVerified: Bool {
        Self.verifiedFamilies.contains { name.uppercased().hasPrefix($0) }
    }

    /// Short form for the UI, e.g. "AB1571AM" from "AB1571AM_Earbuds".
    public var shortName: String {
        String(name.split(separator: "_").first ?? Substring(name))
    }

    static func text(_ bytes: [UInt8]) -> String? {
        let trimmed = bytes.prefix { $0 != 0 }
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) else { return nil }
        return String(decoding: trimmed, as: UTF8.self)
    }
}

public struct LogEntry: Identifiable, Sendable {
    public enum Direction: String, Sendable { case tx = "TX", rx = "RX", info = "INFO" }
    public let id = UUID()
    public let date: Date
    public let direction: Direction
    public let text: String
    public let bytes: [UInt8]

    public init(date: Date, direction: Direction, text: String, bytes: [UInt8]) {
        self.date = date
        self.direction = direction
        self.text = text
        self.bytes = bytes
    }
}

/// State and commands for one pair of buds. UI-free, observable from SwiftUI.
@MainActor
@Observable
public final class BudsSession {
    public private(set) var isReady = false
    public private(set) var battery: Battery? {
        didSet {
            batteryLink = link
            if let battery { onBattery?(battery) }
        }
    }
    /// Called with every battery reading (status push or info answer), for the battery log.
    @ObservationIgnored public var onBattery: ((Battery) -> Void)?
    public private(set) var settings: DeviceSettings? { didSet { settingsLink = link } }
    /// The last `0x2100/09` info answer (payload from `09`): byte 1 is Flycc's project id (`CloneModels.detect`).
    public private(set) var deviceInfo: [UInt8]?
    public private(set) var log: [LogEntry] = []
    public var onLog: ((LogEntry) -> Void)?
    /// Messages the buds sent on their own (no request was waiting for them), e.g. a mode changed on the bud or the
    /// case lid. Read only; the function test watches these.
    /// Messages the buds sent on their own (no request waiting for them), with the raw frame, newest last.
    public private(set) var unsolicited: [(date: Date, message: FlyccMessage, bytes: [UInt8])] = []

    /// The custom EQ curve currently on the buds (sent with `0x0E03`), nil while a preset is active.
    /// Not readable from the buds: it is what this session last sent successfully.
    public internal(set) var customEQ: [PEQBand]?
    /// The four custom EQ slots stored on the buds, nil until `readSlots()` ran on this connection.
    public internal(set) var customSlots: [CustomSlot]?
    /// The group `0x0901` last named on the old layout. The settings EQ byte is not enough there: with two slots saved
    /// and the second one (group 6) playing, the Max V3 TB reports index 0 as if its first preset played (2026-12-26).
    var playingGroup: Int?
    /// The selected EQ group (1–5 factory presets, 6+ custom slots), from the settings answer; a saved slot on the old
    /// layout that the settings answer cannot name comes from `0x0901`.
    public var eqSelection: Int? {
        // BES2600: the earbuds' own EQ counts as the one factory preset, one of ours as a custom slot.
        if isBES { return besEQ == .original ? 1 : besEQ == .changed ? 6 : nil }
        let announced = settings?.eqSelection
        guard announced == 1, let group = playingGroup, hasOldLayoutSlotSaved,
              customSlots?.contains(where: { $0.selection == group }) == true else { return announced }
        return group
    }
    /// A custom slot is saved on an old-layout chip, so index 0 in the settings answer may be wrong.
    var hasOldLayoutSlotSaved: Bool {
        chip?.isVerified != true && settings?.hasFullFlyccLayout != true && customSlots?.contains { $0.selection != nil } == true
    }
    /// BES2600 earbuds are connected: `bes` does the talking, nothing of RACE goes out.
    @ObservationIgnored private var bes: BESControl?
    /// What a BES2600 pair's EQ is: its own, one of ours, or one from another app. Nil on all other earbuds.
    public private(set) var besEQ: BESEQ.Opened?
    /// How much of the custom EQ sent last fits a BES2600 pair's limits (1 = all of it).
    public private(set) var customEQShare = 1.0
    public var isBES: Bool { chip?.name == BESControl.chipName }
    /// Chip name and firmware, read once per connection before anything is written.
    public private(set) var chip: ChipInfo?
    /// Set when the chip could not be read; writes stay blocked then as well.
    public private(set) var chipUnknown = false
    /// Firmware build (`0x1E08`), read once per connection after the chip; nil when the buds do not answer it.
    public private(set) var buildInfo: BuildInfo?
    @ObservationIgnored private var buildInfoRead = false
    /// The audio stream as last read (`readAudioLink`); nil while nothing plays or when the buds do not answer.
    public private(set) var audioLink: AudioLink?
    /// Connected, but the buds answered nothing since: usually another device (FlyEQ on a Mac or iPad, or Flycc)
    /// holds their control channel. Clears itself, and reads everything, as soon as anything arrives.
    public private(set) var isSilent = false
    /// Called each time the link is ready and the first refresh finished (also after reconnects).
    public var onConnected: (() -> Void)?
    /// Called after each read of the settings: when something changed, and with every keep-alive.
    @ObservationIgnored public var onSettings: (() -> Void)?

    public var noiseControl: NoiseControl? { settings?.noiseControl }
    /// The factory preset playing; nil while a custom slot plays.
    public var eqPreset: EQPreset? {
        if isBES { return besEQ == .original ? .slEQ : nil }
        guard let preset = settings?.eqPreset, eqSelection == settings?.eqSelection else { return nil }
        guard chip?.isVerified != true, let n = eqPresetCount else { return preset }
        return Int(preset.rawValue) < n ? preset : nil
    }
    /// How many factory presets the buds have. The old layout counts saved custom slots in the settings EQ byte (the
    /// Max V3 TB: 3, with one slot saved 4), so they are taken out once the slots were read.
    public var eqPresetCount: Int? {
        if isBES { return allowsCustomEQ ? 1 : 0 }
        guard let groups = settings?.eqPresetCount else { return nil }
        guard chip?.isVerified != true, settings?.hasFullFlyccLayout != true, let slots = customSlots else { return groups }
        let announced = settings.map { Int($0.raw[DeviceSettings.eqPresetIndex] >> 4) } ?? groups
        return min(max(announced - slots.count { $0.selection != nil }, 0), EQPreset.allCases.count)
    }

    /// Re-read settings this often while connected (buds go quiet when idle). 0 = off.
    public var keepAliveInterval: Duration = .seconds(30)
    public var requestTimeout: Duration = .seconds(3)
    public var logLimit = 500

    @ObservationIgnored private let transport: RaceTransport
    @ObservationIgnored private var stream = RaceStream()
    @ObservationIgnored private var waiters: [(id: UUID, match: (FlyccMessage) -> Bool, cont: CheckedContinuation<FlyccMessage, Error>)] = []
    @ObservationIgnored private var keepAlive: Task<Void, Never>?
    /// Any packet arrived since the link became ready.
    @ObservationIgnored private var heardOnThisLink = false
    /// Counts connections. Work that outlives its connection compares it before it stores or reports anything: other
    /// earbuds may be connected by then.
    @ObservationIgnored private(set) var link = 0
    /// The connections `settings` and `battery` were read on, and the chip of the last earbuds.
    @ObservationIgnored private var settingsLink = 0
    @ObservationIgnored private var batteryLink = 0
    @ObservationIgnored private var lastChipName: String?
    @ObservationIgnored private var batteryTask: Task<Void, Error>?
    @ObservationIgnored private var refreshTask: Task<Void, Error>?
    @ObservationIgnored private var chipTask: Task<Void, Never>?
    /// NVKEY answers do not name their key, so NVKEY reads run one after another (never two in flight).
    @ObservationIgnored private var nvkeyChain: Task<Void, Never>?
    /// Set while a private NVKEY is being read: its answer is logged without content.
    @ObservationIgnored private var maskNVKeyReply = false
    /// No NVKEY read before this (after a timeout, see `nvkeyLateGrace`).
    @ObservationIgnored private var nvkeyQuietUntil: ContinuousClock.Instant?

    public init(transport: RaceTransport) {
        self.transport = transport
        transport.onReady = { [weak self] in self?.linkReady() }
        transport.onData = { [weak self] in self?.receive($0) }
        transport.onDisconnect = { [weak self] in self?.linkLost() }
        if transport.isReady { linkReady() }
    }

    // MARK: - Public API

    /// Reads device info (incl. battery) and all settings, as Flycc does on connect.
    /// Concurrent calls share one read instead of sending the requests twice.
    public func refresh() async throws {
        if let running = refreshTask { return try await running.value }
        let task = Task { try await self.performRefresh() }
        refreshTask = task
        defer { if refreshTask == task { refreshTask = nil } }
        try await task.value
    }

    private func performRefresh() async throws {
        await ensureChip()
        if let bes {
            try await readSettings()
            await bes.readEQ()
            guard self.bes === bes else { return }
            besEQ = bes.hasEQ ? bes.eq.holds : bes.opened
            return
        }
        try await readBattery()
        try await readSettings()
        await readBuildInfoOnce()
    }

    /// Reads the firmware build once per connection (read only; buds that do not answer it are asked once).
    private func readBuildInfoOnce() async {
        guard !buildInfoRead, chip != nil else { return }
        buildInfoRead = true
        if case .other(let p)? = try? await request(FlyccCommand.requestBuildInfo(), timeout: .milliseconds(1500), matching: {
            if case .other(let p) = $0 { p.id == RaceID.buildInfo } else { false }
        }) { buildInfo = BuildInfo(payload: p.payload) }
    }

    /// Reads codec, bit rate and latency of the audio stream (read only). Nil while nothing plays (the buds answer
    /// with status 1 then) or when they do not support it.
    @discardableResult
    public func readAudioLink() async -> AudioLink? {
        guard isReady else { audioLink = nil; return nil }
        let msg = try? await request(FlyccCommand.requestAudioLink(), timeout: .milliseconds(1500)) {
            if case .other(let p) = $0 { p.id == RaceID.audioLink } else { false }
        }
        if case .other(let p)? = msg { audioLink = AudioLink(payload: p.payload) } else { audioLink = nil }
        return audioLink
    }

    /// Transparency level in 0.01 dB (`TransparencyGain`), nil until read or on chips without it.
    public private(set) var transparencyGain: Int?

    /// Whether these earbuds have the transparency level (firmware traced: AB1571 and the Max V3 TB).
    public var supportsTransparencyGain: Bool { TransparencyGain.isSupported(chip: chip, info: deviceInfo) }
    /// They forget the level (in the case), so the app has to keep it.
    public var forgetsTransparencyGain: Bool { TransparencyGain.forgetsLevel(chip: chip, info: deviceInfo) }

    /// Reads the transparency level (`0x0901` module 7, read only).
    @discardableResult
    public func readTransparencyGain() async -> Int? {
        guard isReady, supportsTransparencyGain else { transparencyGain = nil; return nil }
        let msg = try? await request(TransparencyGain.readFrame(), timeout: .milliseconds(1500)) {
            if case .other(let p) = $0 { p.id == RaceID.eqCurrent && p.type == .response && p.payload.starts(with: TransparencyGain.readModule) } else { false }
        }
        if case .other(let p)? = msg, let g = TransparencyGain.parseRead(p.payload) { transparencyGain = g }
        return transparencyGain
    }

    /// Sets the transparency level (RAM; the AB1571 stores it on power-off) and verifies it by reading it back.
    public func setTransparencyGain(_ centi: Int) async throws {
        try await checkWritable()
        // The Max would change the noise cancelling level instead if the mode was just switched on the headphones.
        if forgetsTransparencyGain { try await readSettings() }
        // Only in transparency: the buds apply the gain to the mode that plays (and store it for that mode on power-off).
        guard supportsTransparencyGain, TransparencyGain.isAllowed(centi), noiseControl == .transparency else {
            throw BudsError.rejected
        }
        let msg = try await request(TransparencyGain.setFrame(centi), timeout: .seconds(3)) {
            if case .other(let p) = $0 { p.id == TransparencyGain.ancID && p.type == .response } else { false }
        }
        guard case .other(let p) = msg, TransparencyGain.parseSetAnswer(p.payload) == centi else { throw BudsError.rejected }
        append(.info, "Transparency level → \(TransparencyGain.label(centi))", [])
        // The buds answer before the audio side has taken the value over, so an immediate read can still give the
        // old one: read back a few times (the CLI test read after 2 s).
        for _ in 0..<8 {
            try? await Task.sleep(for: .milliseconds(250))
            if await readTransparencyGain() == centi { return }
        }
        throw BudsError.verificationFailed("Transparency level not applied")
    }

    /// Reads only the device info (battery levels and the case lid), read-only.
    /// Concurrent calls share one read.
    public func readBattery() async throws {
        if bes != nil { _ = try await readSettings(); return }  // one reply holds both
        if let running = batteryTask { return try await running.value }
        let task = Task {
            let info = try await self.request(FlyccCommand.requestInfo()) { if case .info = $0 { true } else { false } }
            if case .info(let d) = info, let b = FlyccMessage.battery(fromInfo: d) { self.battery = b }
        }
        batteryTask = task
        defer { if batteryTask == task { batteryTask = nil } }
        try await task.value
    }

    @discardableResult
    public func readSettings() async throws -> DeviceSettings {
        if let bes {
            guard let state = await bes.readState() else { throw BudsError.timeout }
            guard self.bes === bes else { throw BudsError.notConnected }
            if battery != state.battery { battery = state.battery }
            let now = DeviceSettings(bes: state)
            if settings != now { settings = now }
            settingsLink = link
            batteryLink = link
            heard()
            return now
        }
        let msg = try await request(FlyccCommand.requestSettings()) { if case .settings = $0 { true } else { false } }
        guard case .settings(let s) = msg else { throw BudsError.rejected }
        settings = s
        if s.eqSelection == 1, hasOldLayoutSlotSaved, let group = try? await readEQSelection() { playingGroup = group }
        onSettings?()
        return s
    }

    /// Reads the chip once per connection; concurrent callers share one read.
    func ensureChip() async {
        guard chip == nil, !chipUnknown else { return }
        if bes != nil {
            if lastChipName != BESControl.chipName { dropReadingsOfOtherEarbuds() }
            lastChipName = BESControl.chipName
            chip = ChipInfo(name: BESControl.chipName)
            return
        }
        if let running = chipTask { return await running.value }
        let task = Task { await self.readChip() }
        chipTask = task
        await task.value
        if chipTask == task { chipTask = nil }
    }

    /// Reads chip name and firmware (both read only). A failure leaves the session read only.
    private func readChip() async {
        let link = link
        do {
            guard let name = ChipInfo.text(try await readNVKey(ChipInfo.nameKey)) else { throw BudsError.rejected }
            var info = ChipInfo(name: name)
            if let f = try? await readNVKey(ChipInfo.firmwareKey) { info.firmware = ChipInfo.text(f) }
            guard link == self.link, isReady else { throw BudsError.notConnected }
            if name != lastChipName { dropReadingsOfOtherEarbuds() }
            lastChipName = name
            chip = info
            chipUnknown = false
            append(.info, "Chip \(info.name), Firmware \(info.firmware ?? "?")\(info.isVerified ? "" : " (not verified)")", [])
        } catch BudsError.timeout {
            // No answer (yet): leave it open, the next refresh or write asks again.
            append(.info, "Chip not read yet (no answer)", [])
        } catch BudsError.notConnected {
            // The link broke meanwhile: that says nothing about the chip, the next connection reads it anew.
            append(.info, "Chip not read (connection lost)", [])
        } catch {
            guard link == self.link, isReady else { return }
            dropReadingsOfOtherEarbuds()
            lastChipName = nil
            chipUnknown = true
            append(.info, "Chip not readable, read only", [])
        }
    }

    /// Settings and battery stay over a short disconnect (the same earbuds come back). With other earbuds they must go:
    /// the old settings would decide what may be sent to the new ones.
    private func dropReadingsOfOtherEarbuds() {
        if settingsLink != link { settings = nil }
        if batteryLink != link { battery = nil }
    }

    /// How far this session may write: verified chip, another chip that speaks the Flycc channel
    /// (experimental, every write is read back), or read only.
    public enum WriteAccess: String, Equatable, Sendable {
        case verified, experimental, readOnly
    }

    public var writeAccess: WriteAccess {
        guard let chip else { return .readOnly }
        if isBES { return settings == nil ? .readOnly : .experimental }
        if chip.isVerified { return .verified }
        return settings?.looksLikeFlycc == true ? .experimental : .readOnly
    }

    /// Custom EQ (`0x0E03`): verified chips, unverified ones with the full AB1571AM settings layout, or an
    /// experimental chip whose picked model has its live EQ confirmed (`liveEQUnlocked`, e.g. the Max V3 TB).
    public var allowsCustomEQ: Bool {
        guard let chip else { return false }
        if isBES { return bes?.hasEQ == true && besEQ != nil }
        return chip.isVerified || settings?.hasFullFlyccLayout == true
            || (writeAccess == .experimental && liveEQUnlocked?() == true)
    }

    /// Set by the app: whether the model the user picked has its live EQ confirmed (`CloneModel.liveEQ`). The model
    /// is the user's choice, not something the buds report, so the session asks instead of storing it.
    public var liveEQUnlocked: (@MainActor () -> Bool)?

    /// Writes go to a verified chip, or experimentally to another chip whose settings answer has the Flycc layout.
    func checkWritable() async throws {
        await ensureChip()
        if chip == nil, !chipUnknown { throw BudsError.timeout }  // buds did not answer; not a verdict on the chip
        guard let chip else { throw BudsError.unverifiedChip("unknown") }
        if chip.isVerified { return }
        if settings == nil || settingsLink != link { _ = try? await readSettings() }
        guard settingsLink == link, settings?.looksLikeFlycc == true else { throw BudsError.unverifiedChip(chip.shortName) }
    }

    // MARK: - BES2600

    /// The settings that can be changed on the connected BES2600 earbuds (`BESControl.writable`).
    public var besWritable: Set<BES.Setting> { bes?.writable ?? [] }

    /// Plays the earbuds' own EQ with `changes` on top; `flat`: `changes` alone, without their own EQ. The earbuds
    /// keep it, also without the app. Replaces an EQ from another app, so only call it for the user's choice.
    public func setBESEQ(_ changes: [PEQBand], flat: Bool = false) async throws {
        guard isReady, let bes, let own = bes.eq.backup.flatMap({ BES.parseEQ($0.original) }) else { throw BudsError.notConnected }
        let undo = flat ? own.peqBands.map { PEQBand(frequency: $0.frequency, gain: -$0.gain, q: $0.q) } : []
        let result = await bes.eq.apply(changes + undo, force: true)
        guard self.bes === bes else { throw BudsError.notConnected }
        besEQ = bes.eq.holds
        append(.info, "BES EQ: \(result)", [])
        switch result {
        case .applied(let share):
            customEQShare = share
            customEQ = besEQ == .original ? nil : changes
        case .lost: throw BudsError.timeout
        case .notTaken: throw BudsError.verificationFailed("EQ not applied")
        case .differs(let restored):
            throw BudsError.verificationFailed(restored ? "The earbuds took other values, so their own EQ is back"
                                               : "The earbuds took other values. Choose “Original EQ”")
        case .refused: throw BudsError.rejected
        }
    }

    /// The EQ a BES2600 pair holds now becomes its original one: what own EQs build on and what comes back.
    public func adoptBESEQ() -> Bool {
        guard let bes, bes.eq.adoptCurrent() else { return false }
        besEQ = bes.eq.holds
        customEQ = nil
        return true
    }

    private func setBES(_ setting: BES.Setting, _ value: UInt8, check: (BES.State) -> Bool) async throws {
        guard isReady, let bes else { throw BudsError.notConnected }
        defer { if self.bes === bes, let state = bes.state { settings = DeviceSettings(bes: state) } }
        try await bes.set(setting, value, check: check)
    }

    // MARK: - Diagnostics (read only)

    /// NVKEYs read for the diagnostic export: chip and firmware, plus the keys the Airoha SDK uses for settings on
    /// AB155x/AB1562 (from AirReps156X `libmmi`), so their layout can be checked before anything is ever written.
    public static let diagnosticNVKeys: [(key: UInt16, label: String)] = [
        (ChipInfo.nameKey, "Chip"),
        (ChipInfo.firmwareKey, "Firmware"),
        (0xF202, "Device name (default)"),
        (0xF203, "Device name (user)"),
        (0xF2F0, "In-ear detection (SDK AB155x)"),
        (0xF2F3, "Touch on/off (SDK AB155x)"),
        (0xF2E7, "Key mapping (SDK AB155x)"),
        (0xF2EA, "Voice assistant (SDK AB155x/1562)"),
        (0xE18C, "Configuration (SDK AB155x)"),
    ] + (0..<5).map { (StockCurve.nvkeyBase + UInt16($0), "Factory EQ \($0 + 1)") }
        // Where the EQ lives on chips without the v3 keys (AB155x/1562, PairFree's "old" layout, as in
        // `race_cli.py peq-read`): AB1562E answered the v3 keys empty. Read only, to learn the layout before any EQ test.
        + [(0xE401, "EQ audio path (v3)"), (0xE402, "EQ groups (v3)"), (0xF233, "EQ audio path (old)"),
           (0xF234, "EQ groups (old)")]
        + (0..<6).map { (0xF260 + UInt16($0), "EQ coefficients \($0) (old, assumed)") }
        + sdkSaveTargetKeys

    /// Where the Airoha SDK saves custom EQ slot i (0-3, shown as 1-4) on the old layout (coefficients 0xF27C + i, UI data
    /// 0xEF00 + i; `MgrPeqData.setPeqCoefTargetNvKey`, `UpdateAndSavePeqData` takes 0...3, as Flycc's 0xE42C + i on AB157x),
    /// plus the SDK's device type (byte 0 = headset, else earbuds) and the firmware's company/model name (FOTA info).
    /// Read only, to see whether these keys exist before any save path is considered.
    private static let sdkSaveTargetKeys: [(key: UInt16, label: String)] = {
        var keys: [(key: UInt16, label: String)] = []
        for i in UInt16(0)..<4 { keys.append((0xF27C + i, "Custom EQ \(i + 1) coefficients (SDK, old layout)")) }
        for i in UInt16(0)..<4 { keys.append((0xEF00 + i, "Custom EQ \(i + 1) UI data (SDK)")) }
        keys.append((0xF2B0, "Device type (SDK)"))
        keys.append((0xF500, "Model name (SDK FOTA)"))
        return keys
    }()

    /// Module ids for `0x2C83` GET_MMI_COMMON_CONFIG (SDK AB1568 branch; AB157x/158x reportedly use it too).
    public static let diagnosticMMIModules: [(module: UInt16, label: String)] = [
        (0, "Touch on/off"), (1, "Auto-Power-Off"), (2, "In-ear detection / auto pause"), (12, "Share-Mode"),
    ]

    /// Reads everything for a diagnostic report. Only read commands; unanswered reads are recorded as such.
    public func collectDiagnostics() async -> Diagnostics {
        await ensureChip()
        var report = Diagnostics(created: Date(), chip: chip?.name, firmware: chip?.firmware,
                                 access: writeAccess.rawValue)
        if let bes {
            func hex(_ bytes: [UInt8]?) -> String { bytes.map(hexString) ?? "none" }
            var q = ["BES EQ now": hex(bes.eq.current), "BES EQ original": hex(bes.eq.backup?.original),
                     "BES EQ state": besEQ.map { "\($0)" } ?? "none", "BES writes": "\(bes.eq.steps.count)"]
            for read in [BES.Read.supportedFunctions, .battery, .noiseState] {
                q["BES \(read.label)"] = hex(await bes.read(read))
            }
            if let step = bes.eq.steps.last {
                q["BES EQ last sent"] = hex(step.sent)
                q["BES EQ last answer"] = hex(step.answer)
                q["BES EQ last read back"] = hex(step.readBack)
            }
            if let info = transport.linkInfo { q["Link"] = info }
            report.queries = q
            report.log = log.suffix(200).map { e in
                "\(e.date.formatted(.iso8601)) \(e.direction.rawValue) \(e.text)\(e.bytes.isEmpty ? "" : " | " + hexString(e.bytes))"
            }
            return report
        }
        if case .info(let d)? = try? await request(FlyccCommand.requestInfo(), matching: {
            if case .info = $0 { true } else { false }
        }) { report.info = hexString(d) }
        if let s = try? await readSettings() { report.settings = hexString(s.raw) }
        report.access = writeAccess.rawValue
        let short = min(requestTimeout, .milliseconds(1500))
        for (key, label) in Self.diagnosticNVKeys {
            let name = String(format: "0x%04X %@", key, label)
            do {
                let v = try await readNVKey(key, timeout: short)
                report.nvkeys[name] = v.isEmpty ? "empty"
                    : Self.privateNVKeys.contains(key) ? "set, \(v.count) bytes (content hidden)" : hexString(v)
            } catch {
                report.nvkeys[name] = "no answer"
            }
        }
        var queries: [String: String] = [:]
        for (name, frame, id) in [("0x1E08 Build info", FlyccCommand.requestBuildInfo(), RaceID.buildInfo),
                                  ("0x0CCF Audio link", FlyccCommand.requestAudioLink(), RaceID.audioLink)] {
            let msg = try? await request(frame, timeout: short) {
                if case .other(let p) = $0 { p.id == id } else { false }
            }
            queries[name] = if case .other(let p)? = msg { hexString(p.payload) } else { "no answer" }
        }
        if let info = transport.linkInfo { queries["Link"] = info }
        report.queries = queries
        for (module, label) in Self.diagnosticMMIModules {
            let name = "Module \(module) \(label)"
            do {
                let msg = try await request(FlyccCommand.requestMMIConfig(module), timeout: short) {
                    if case .other(let p) = $0 { p.id == RaceID.mmiConfigGet } else { false }
                }
                if case .other(let p) = msg { report.mmiConfig[name] = hexString(p.payload) }
            } catch {
                report.mmiConfig[name] = "no answer"
            }
        }
        report.log = log.suffix(200).map { e in
            "\(e.date.formatted(.iso8601)) \(e.direction.rawValue) \(e.text)\(e.bytes.isEmpty ? "" : " | " + hexString(e.bytes))"
        }
        return report
    }

    /// Sets noise control and verifies it by reading the settings back.
    public func setNoiseControl(_ value: NoiseControl) async throws {
        if bes != nil {
            guard let raw = BES.noiseModes.firstIndex(of: value) else { throw BudsError.rejected }
            return try await setBES(.noise, UInt8(raw)) { $0.noise == value }
        }
        try await checkWritable()
        try await setAndVerify(FlyccCommand.set(value), setting: SettingID.noiseControl, label: value.displayName) {
            $0.noiseControl == value
        }
    }

    /// Sets the EQ preset and verifies it by reading the settings back. Replaces an active custom EQ:
    /// if the buds still report the same preset, it switches via a neighbour so the firmware reloads it.
    public func setEQPreset(_ value: EQPreset) async throws {
        if let bes {
            let result = await bes.eq.restore(force: true)
            guard self.bes === bes else { throw BudsError.notConnected }
            besEQ = bes.eq.holds
            append(.info, "BES EQ, original: \(result)", [])
            guard result == .restored else { throw result == .unreadable ? BudsError.timeout : .verificationFailed("EQ not applied") }
            customEQ = nil
            customEQShare = 1
            return
        }
        try await checkWritable()
        let all = Array(EQPreset.allCases.prefix(chip?.isVerified == true ? 5 : eqPresetCount ?? 5))
        guard all.contains(value) else { throw BudsError.rejected }
        // From a saved slot on the old layout the group is switched like the slots are: with group 6 playing, the Max V3
        // TB answers the preset setting with OK and ignores it (2026-12-26).
        if hasOldLayoutSlotSaved, let now = eqSelection, customSlots?.contains(where: { $0.selection == now }) == true {
            return try await selectFactoryGroup(Int(value.rawValue) + 1)
        }
        if customEQ != nil, settings?.eqPreset == value {
            let other = all[(all.firstIndex(of: value)! + 1) % all.count]
            try await setAndVerify(FlyccCommand.set(other), setting: SettingID.eqPreset, label: other.displayName) {
                $0.eqPreset == other
            }
        }
        try await setAndVerify(FlyccCommand.set(value), setting: SettingID.eqPreset, label: value.displayName) {
            $0.eqPreset == value
        }
        customEQ = nil
    }

    /// Sets a further setting and verifies it by reading the settings back.
    /// Refused unless the setting is approved in `OutgoingGuard` (tested with the CLI first).
    public func setOption(_ option: BudsOption, value: UInt8) async throws {
        if bes != nil {
            switch option {
            case .wearDetection: return try await setBES(.wearDetection, value) { $0.wearDetection == (value == 1) }
            case .gameMode: return try await setBES(.gameMode, value) { $0.gameMode == (value == 1) }
            default: throw BudsError.rejected
            }
        }
        try await checkWritable()
        guard option.choices.contains(where: { $0.value == value }) else { throw BudsError.rejected }
        // Unverified chips: only settings their answer carries (the Max V3 TB's is shorter), and only from a value we
        // know, so the old one can always be written back.
        if chip?.isVerified != true {
            guard let current = settings?.value(option), option.choices.contains(where: { $0.value == current }) else {
                throw BudsError.rejected
            }
        }
        let label = "\(option.title) → \(option.choices.first { $0.value == value }?.name ?? "\(value)")"
        try await setAndVerify(FlyccCommand.set(option, value: value), setting: option.rawValue, label: label) {
            $0.value(option) == value
        }
    }

    /// Whether `setHeadsetColor` works on the connected headphones.
    public var canSetHeadsetColor: Bool {
        isReady && writeAccess != .readOnly && settings.map { HeadsetColor.canChange(settings: $0.raw, info: deviceInfo) } == true
    }

    /// Stores another colour in a Max V3 TB (setting 27) and reads it back. Only the pictures iPhone and Mac show
    /// depend on it.
    public func setHeadsetColor(_ color: HeadsetColor) async throws {
        try await checkWritable()
        let now = try await readSettings()
        guard color.isUSBC, HeadsetColor.canChange(settings: now.raw, info: deviceInfo) else { throw BudsError.rejected }
        guard now.raw[HeadsetColor.setting] != color.value else { return }
        try await setAndVerify(FlyccCommand.set(setting: UInt8(HeadsetColor.setting), value: color.value),
                               setting: UInt8(HeadsetColor.setting), label: "Headset color") {
            $0.raw.count > HeadsetColor.setting && $0.raw[HeadsetColor.setting] == color.value
        }
    }

    /// Sends a custom EQ curve (`0x0E03`, RAM only, replaces the preset curve) and waits for status 00.
    /// The coefficients are computed off the main actor.
    public func setCustomEQ(_ bands: [PEQBand], masterGain: Double = 0) async throws {
        try await checkWritable()
        guard allowsCustomEQ else { throw BudsError.unverifiedChip(chip?.shortName ?? "unknown") }
        let frame = try await Task.detached(priority: .userInitiated) {
            try FlyccCommand.realtimePEQ(bands, masterGain: masterGain)
        }.value
        let ack = try await request(frame) { if case .peqAck = $0 { true } else { false } }
        guard case .peqAck(let ok) = ack, ok else { throw BudsError.rejected }
        customEQ = bands
    }

    /// Reads a preset's factory tuning (`0x0A00`, read only): NVKEY `0xE410 + preset` on the AB1571AM layout, else
    /// the preset's group in the old layout (`0xF233` audio path → group list, e.g. `0xF234` → `0xF260 + n` on the
    /// Max V3 TB), only for presets the buds announce.
    public func readStockCurve(_ preset: EQPreset) async throws -> StockCurve {
        if let bes {
            guard preset == .slEQ, let own = bes.eq.backup.flatMap({ BES.parseEQ($0.original) }) else { throw BudsError.rejected }
            return own.stockCurve
        }
        let key: UInt16
        if chip?.isVerified == true || settings?.hasFullFlyccLayout == true {
            key = StockCurve.nvkeyBase + UInt16(preset.rawValue)
        } else {
            guard Int(preset.rawValue) < (eqPresetCount ?? 0),
                  let list = StockCurve.oldLayoutGroupList(try await readNVKey(StockCurve.oldAudioPathKey)),
                  let keys = PEQSlots.parseGroupList(try await readNVKey(list))?.map({ $0.first?.key }),
                  Int(preset.rawValue) < keys.count, let k = keys[Int(preset.rawValue)] else { throw BudsError.rejected }
            key = k
        }
        guard let curve = StockCurve(nvkeyValue: try await readNVKey(key)) else { throw BudsError.rejected }
        return curve
    }

    // MARK: - Internals

    /// NVKEYs that may hold what the user typed (the earbuds' name): the session log and the diagnostics report
    /// show only their length, since reports often end up in public GitHub issues.
    public static let privateNVKeys: Set<UInt16> = [0xF203]
    /// After an NVKEY read timed out, the next one waits this long: the answer names no key, so a late answer to the
    /// first would otherwise be taken for the second (AirReps Studio hit the same with late flash page replies).
    static let nvkeyLateGrace: Duration = .seconds(1)

    /// One NVKEY read (`0x0A00`), queued behind any other NVKEY read.
    func readNVKey(_ key: UInt16, timeout: Duration? = nil) async throws -> [UInt8] {
        let previous = nvkeyChain
        let task = Task { () async throws -> [UInt8] in
            await previous?.value
            if let quiet = self.nvkeyQuietUntil, quiet > .now {
                try? await Task.sleep(until: quiet)
            }
            self.nvkeyQuietUntil = nil
            self.maskNVKeyReply = Self.privateNVKeys.contains(key)
            defer { self.maskNVKeyReply = false }
            do {
                let msg = try await self.request(FlyccCommand.requestNVKey(key), timeout: timeout) {
                    if case .nvkeyValue = $0 { true } else { false }
                }
                guard case .nvkeyValue(let v) = msg else { throw BudsError.rejected }
                return v
            } catch BudsError.timeout {
                // A late answer lands as unsolicited during the pause instead of answering the next read.
                self.nvkeyQuietUntil = .now + Self.nvkeyLateGrace
                throw BudsError.timeout
            }
        }
        nvkeyChain = Task { _ = try? await task.value }
        return try await task.value
    }

    private func setAndVerify(_ frame: [UInt8], setting: UInt8, label: String,
                              check: (DeviceSettings) -> Bool) async throws {
        let ack = try await request(frame) {
            if case .setAck(let s, _) = $0 { s == setting } else { false }
        }
        guard case .setAck(_, let ok) = ack, ok else { throw BudsError.rejected }
        let after = try await readSettings()
        guard check(after) else { throw BudsError.verificationFailed("\(label) not applied") }
    }

    func request(_ frame: [UInt8], timeout: Duration? = nil,
                         matching: @escaping (FlyccMessage) -> Bool) async throws -> FlyccMessage {
        let id = UUID()
        let timeout = timeout ?? requestTimeout
        return try await withCheckedThrowingContinuation { cont in
            waiters.append((id, matching, cont))
            do {
                try send(frame)
            } catch {
                finish(id, with: .failure(error))
                return
            }
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                self?.finish(id, with: .failure(BudsError.timeout))
            }
        }
    }

    private func finish(_ id: UUID, with result: Result<FlyccMessage, Error>) {
        guard let i = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: i).cont.resume(with: result)
    }

    private func send(_ frame: [UInt8]) throws {
        guard bes == nil else { throw BudsError.notConnected }  // these earbuds speak no RACE
        let verdict = OutgoingGuard.check(frame)
        guard verdict.allowed else { throw BudsError.blocked(verdict.reason) }
        do {
            try transport.write(frame)
        } catch .blocked(let reason) {
            throw BudsError.blocked(reason)
        } catch {
            throw BudsError.notConnected
        }
        let text = (try? RaceFrame.decode(frame)).map(Self.describe) ?? "?"
        append(.tx, text, frame)
    }

    private func receive(_ chunk: [UInt8]) {
        for item in stream.feed(chunk) {
            switch item {
            case .packet(let p):
                heard()
                let msg = FlyccMessage(p)
                if maskNVKeyReply, case .nvkeyValue(let v) = msg {
                    // The user's own name: keep the header and length, not the text.
                    append(.rx, "\(Self.describe(p)), content hidden (\(v.count) bytes)", Array(p.bytes.prefix(8)))
                } else {
                    append(.rx, Self.describe(p), p.bytes)
                }
                apply(msg)
                if let i = waiters.firstIndex(where: { $0.match(msg) }) {
                    waiters.remove(at: i).cont.resume(returning: msg)
                } else {
                    unsolicited.append((Date(), msg, p.bytes))
                    if unsolicited.count > 50 { unsolicited.removeFirst(unsolicited.count - 50) }
                }
            case .junk(let b), .incomplete(let b):
                append(.rx, "No complete RACE frame", b)
            }
        }
    }

    /// Something arrived from the earbuds; after a silent start everything is read now.
    private func heard() {
        heardOnThisLink = true
        guard isSilent else { return }
        isSilent = false
        append(.info, "The earbuds answer again", [])
        let link = link
        Task {
            try? await self.refresh()
            guard self.isReady, link == self.link else { return }
            self.onConnected?()
        }
    }

    /// Status event `0D 06`: case lid / case state changed (sonabud).
    public static let caseEvent: UInt8 = 0x06

    private func apply(_ msg: FlyccMessage) {
        switch msg {
        case .battery(let b): battery = b
        case .settings(let s): settings = s
        case .info(let d): if deviceInfo != d { deviceInfo = d }
        case .noiseControlChanged:
            // Pushed when changed on the bud itself; re-read to keep the whole state consistent.
            Task { try? await self.readSettings() }
        case .statusEvent(Self.caseEvent):
            // Lid opened or closed (or buds in/out of the case): the push carries no levels, so read them.
            Task { try? await self.readBattery() }
        default: break
        }
    }

    /// Everything that belongs to one connection.
    private func resetLink() {
        isSilent = false
        heardOnThisLink = false
        customEQ = nil  // unknown after a reconnect (RAM only); the app re-sends its choice
        customSlots = nil
        besEQ = nil
        customEQShare = 1
        playingGroup = nil
        chip = nil  // other buds may connect next
        chipUnknown = false
        deviceInfo = nil
        buildInfo = nil
        buildInfoRead = false
        audioLink = nil
        transparencyGain = nil
        chipTask = nil
        refreshTask = nil
        batteryTask = nil
    }

    private func linkReady() {
        link += 1
        let link = link
        resetLink()
        bes = transport.bes
        bes?.onChange = { [weak self] in Task { _ = try? await self?.readSettings() } }
        bes?.onLog = { [weak self] dir, text, bytes in self?.append(dir, text, bytes) }
        isReady = true
        stream.reset()
        append(.info, "Connected", [])
        Task {
            // Right after connecting the buds sometimes miss the first request; try the initial read a few times
            // before the app starts sending (it re-sends the active custom EQ on `onConnected`).
            for attempt in 0..<3 {
                guard link == self.link else { return }  // connected anew meanwhile: that connection does it
                do {
                    try await refresh()
                    break
                } catch {
                    // Two tries and not a single packet: say so now (the keep-alive keeps asking, `receive` takes
                    // it from there) instead of after the third.
                    guard attempt < 2, isReady, attempt == 0 || heardOnThisLink else { break }
                    try? await Task.sleep(for: .milliseconds(600))
                }
            }
            guard isReady, link == self.link else { return }
            guard heardOnThisLink else {
                // Not a single packet: the keep-alive below keeps asking, `receive` picks it up from there.
                isSilent = true
                append(.info, "The earbuds do not answer", [])
                return
            }
            onConnected?()
        }
        keepAlive?.cancel()
        let interval = keepAliveInterval
        guard interval > .zero else { return }
        keepAlive = Task { [weak self] in
            while !Task.isCancelled {
                // Ask more often while the buds stay silent, so they come back quickly once they are free.
                let silent = self?.isSilent == true
                try? await Task.sleep(for: silent ? min(interval, .seconds(5)) : interval)
                guard let self, self.isReady else { return }
                _ = try? await self.readSettings()
            }
        }
    }

    private func linkLost() {
        isReady = false
        bes = nil
        resetLink()
        keepAlive?.cancel()
        append(.info, "Disconnected", [])
        for w in waiters { w.cont.resume(throwing: BudsError.notConnected) }
        waiters.removeAll()
    }

    private func append(_ dir: LogEntry.Direction, _ text: String, _ bytes: [UInt8]) {
        let e = LogEntry(date: Date(), direction: dir, text: text, bytes: bytes)
        log.append(e)
        if log.count > logLimit { log.removeFirst(log.count - logLimit) }
        onLog?(e)
    }

    static func describe(_ p: RacePacket) -> String {
        let prefix = "\(p.type.shortName) 0x\(String(format: "%04X", p.id))"
        if p.type == .command, p.id == RaceID.vendor, p.payload.first == VendorSub.set, p.payload.count >= 5 {
            let v = p.payload[4]
            switch p.payload[1] {
            case SettingID.noiseControl: return "\(prefix) Noise Control → \(NoiseControl(rawValue: v)?.displayName ?? "\(v)")"
            case SettingID.eqPreset: return "\(prefix) EQ-Preset → \(EQPreset(rawValue: v)?.displayName ?? "\(v)")"
            default:
                if let o = BudsOption(rawValue: p.payload[1]) {
                    return "\(prefix) \(o.title) → \(o.choices.first { $0.value == v }?.name ?? "\(v)")"
                }
                return "\(prefix) Setting 0x\(String(format: "%02X", p.payload[1])) → \(v)"
            }
        }
        if p.type == .command {
            switch p.id == RaceID.vendor ? p.payload.first : nil {
            case VendorSub.info: return "\(prefix) Request device info"
            case VendorSub.settings: return "\(prefix) Read settings"
            default: break
            }
            if p.id == RaceID.peqRealtime, let blocks = AirohaPEQ.parseRealtimePayload(p.payload) {
                return "\(prefix) Custom EQ: \(blocks.first?.shorts.first ?? 0) band(s), \(blocks.count) rates"
            }
            return prefix
        }
        switch FlyccMessage(p) {
        case .battery(let b):
            func f(_ l: Level) -> String { "\(l.percent) %\(l.charging ? " ⚡" : "")" }
            return "\(prefix) Battery L \(f(b.left)), R \(f(b.right)), Case \(f(b.caseLevel)), lid \(b.lidOpen ? "open" : "closed")"
        case .settings(let s):
            return "\(prefix) Settings: \(s.noiseControl?.displayName ?? "?"), EQ \(s.eqPreset?.displayName ?? "?")"
        case .setAck(let id, let ok): return "\(prefix) Set 0x\(String(format: "%02X", id)): \(ok ? "OK" : "rejected")"
        case .noiseControlChanged(let n): return "\(prefix) Noise Control on the bud → \(n.displayName)"
        case .gameModeChanged(let on): return "\(prefix) Gaming mode \(on ? "on" : "off")"
        case .statusEvent(let e): return "\(prefix) Status-Event 0x\(String(format: "%02X", e))"
        case .info: return "\(prefix) Device info"
        case .nvkeyValue(let v): return "\(prefix) NVKEY value (\(v.count) bytes)"
        case .peqAck(let ok): return "\(prefix) Custom EQ: \(ok ? "OK" : "rejected")"
        case .other: return prefix
        }
    }
}
