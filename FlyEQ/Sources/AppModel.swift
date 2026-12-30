import Foundation
import Observation
import RaceKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Owns the Bluetooth link and the session; UI actions go through here.
@MainActor
@Observable
final class AppModel {
    let session: BudsSession
    let transport: RaceTransport
    /// GATT on iOS; on the Mac GATT first and classic RFCOMM when GATT finds nothing (`MacRaceLink`). BES2600 earbuds
    /// are looked for next to it (`BESLink`).
    let link: BudsLink?

    private(set) var linkState: CoreBluetoothLink.State = .idle
    private(set) var pendingNoise: NoiseControl?
    private(set) var pendingEQ: EQPreset?
    private(set) var pendingOption: BudsOption?
    var errorMessage: String?

    // Custom EQ
    /// The shown profile's EQs, tuning and factory curves (`switchProfile` points it at another profile).
    @ObservationIgnored private var store = CustomEQStore()
    var customEQs: [CustomEQ] { didSet { store.save(customEQs) } }
    /// The user's choice: a custom curve (nil = Flycc preset). Re-sent on every connect (the buds keep it in RAM only).
    private(set) var activeCustomID: UUID? {
        didSet {
            store.activeID = activeCustomID
            guard !loadingProfile else { return }
            if activeCustomID == nil { liveOverSelection = nil }
            // Chosen for earbuds that are not connected: it plays as soon as they connect.
            else if !isReady { liveOverSelection = nil }
            else if oldValue != activeCustomID { liveOverSelection = session.eqSelection }
        }
    }
    /// The preset or slot the buds reported when the active custom EQ was chosen. The live curve lies over it in RAM;
    /// when the buds report another one later, another device or app chose an EQ meanwhile and this one is not sent
    /// again (two FlyEQs, iPhone and Mac, would otherwise take turns overriding each other).
    @ObservationIgnored private var liveOverSelection: Int? { didSet { store.activeOverSelection = liveOverSelection } }

    /// The buds still play what this app chose last; otherwise the active custom EQ is let go.
    private func keepActiveCustom() -> Bool {
        guard activeCustomID != nil else { return false }
        if session.isBES {
            // They keep the EQ themselves. Their original one, or a foreign one: chosen elsewhere meanwhile.
            if session.besEQ == .changed || (session.besEQ == .original && liveOverSelection == nil) { return true }
            activeCustomID = nil
            return false
        }
        guard let then = liveOverSelection, let now = session.eqSelection, then != now else { return true }
        activeCustomID = nil
        return false
    }
    private(set) var isSendingCustom = false
    /// A curve to send live. `trim`: extra master gain (≤ 0). `ownHeadroom` off: the trim already holds the headroom
    /// both sides of an A/B comparison share, so none is added per side.
    typealias LiveCurve = (eq: CustomEQ, trim: Double, ownHeadroom: Bool)
    @ObservationIgnored private var queuedCurve: LiveCurve?
    /// "Find my sound" plays its variants live; sent again when audio starts, instead of the active EQ.
    @ObservationIgnored private(set) var preview: LiveCurve?
    /// What played when the preview began. A slot is no longer reported as playing once a live curve lies over it.
    @ObservationIgnored private var beforePreview: EQChoice?
    /// Factory tuning per preset, read from the buds (NVKEY, read only) and cached.
    private(set) var stockCurves: [EQPreset: StockCurve] { didSet { store.saveStock(stockCurves) } }
    /// Hearing compensation from the hearing test, laid over every EQ while enabled (see `HearingCompensation`).
    var hearing: HearingCompensation? {
        didSet {
            store.hearing = hearing
            guard !loadingProfile else { return }
            if oldValue?.enabled != hearing?.enabled || oldValue?.bands != hearing?.bands {
                applyHearing()
                // A slot saved with this compensation baked in (on another device) can be recognised now.
                Task { await matchSlotsByCurve() }
            }
        }
    }
    /// "Clean Bass": curves FlyEQ sends (own EQs, not plain factory presets) play as much quieter as they need to stay
    /// below the earbuds' music limiter (`MusicHeadroom`). Only the level that is sent changes, never the EQ itself, so shared EQs stay as they are.
    private(set) var cleanBass = false
    /// The limit last read from these earbuds (Max V3 TB only), kept for editing offline.
    private(set) var musicLimit: Double?
    /// The note about the bass fix was closed or followed for these headphones.
    private var bassFixSuggested = false
    /// The Max V3 TB bass fix: reading, writing and undoing the raised limit (`BassFix`).
    @ObservationIgnored let bassFix = BassFix()
    /// The hearing test runs: it plays the factory tuning without the compensation, and no EQ can be chosen.
    var hearingSuspended = false { didSet { if !hearingSuspended { hearingTestPreset = nil } } }
    /// The factory tuning the hearing test plays live, sent again when the earbuds reconnect or their audio restarts.
    @ObservationIgnored private var hearingTestPreset: EQPreset?
    /// Audio starting somewhere: the live curve is sent again (`resendLiveCurve`).
    @ObservationIgnored private var playback: PlaybackWatcher?
    @ObservationIgnored private var resendTask: Task<Void, Never>?
    @ObservationIgnored private var sendLoop: Task<Void, Never>?

    /// Every battery reading while connected, for the battery page (remaining time, health).
    let batteryLog: BatteryLog
    /// A colour is being written to the headphones (`writeColor`).
    var isWritingColor = false

    // Device profiles (see `AppModel+Profiles.swift`)
    @ObservationIgnored let profileStore = ProfileStore()
    var profiles: [DeviceProfile] { didSet { profileStore.save(profiles) } }
    /// The profile shown: the connected earbuds' one, or any other one to look at and edit offline.
    var currentProfileID: UUID? {
        didSet {
            profileStore.currentID = currentProfileID
            ModelPicker.profile = currentProfileID
        }
    }
    /// The profile of the earbuds connected now; nil while none are connected or new ones were not added yet.
    var connectedProfileID: UUID?
    /// Earbuds connected that no profile knows: offered as new ones ("Add").
    var newEarbuds: NewEarbuds?
    /// Known earbuds connected while an EQ of another profile is being edited: offered instead of switching at once.
    var switchOffer: UUID?
    /// An EQ editor is open (set by the editor), so a connect does not switch the profile under it.
    @ObservationIgnored var isEditing = false
    /// EQs made by `newCustom` that the user has not touched yet. A draft is discarded when its editor closes
    /// untouched, so merely opening "New EQ" and leaving never saves an empty one.
    @ObservationIgnored private var draftEQs: Set<UUID> = []
    /// A new EQ the setup made to describe a sound: the iPhone opens its editor with "Describe your sound".
    var describeRequest: UUID?
    /// What played before a draft was made; it plays again when the draft is discarded.
    @ObservationIgnored private var playedBeforeDraft: [UUID: EQChoice] = [:]
    /// Set while another profile's data is put in place: nothing is sent or re-matched meanwhile.
    @ObservationIgnored var loadingProfile = false

    init() {
        #if DEBUG
        batteryLog = BatteryLog(demo: DemoBuds.isRequested)
        #else
        batteryLog = BatteryLog()
        #endif
        let known = ProfileStore().migrateIfNeeded()
        profiles = known
        let current = ProfileStore().currentID.flatMap { id in known.contains { $0.id == id } ? id : nil }
            ?? known.first?.id
        currentProfileID = current
        ModelPicker.profile = current
        store = CustomEQStore(profile: current ?? ProfileStore.unassigned)
        let list = store.load()
        customEQs = list
        let active = store.activeID.flatMap { id in list.contains { $0.id == id } ? id : nil }
        activeCustomID = active
        liveOverSelection = active == nil ? nil : store.activeOverSelection
        stockCurves = store.loadStock()
        cleanBass = store.cleanBass
        musicLimit = store.musicLimit
        bassFixSuggested = store.bassFixSuggested
        hearing = store.hearing
        #if DEBUG
        if DemoBuds.isRequested {
            let demo: RaceTransport = DemoBES.isRequested ? DemoBES(writable: Self.besWritable) : DemoBuds()
            transport = demo
            link = nil
            session = BudsSession(transport: demo)
            session.onConnected = { [weak self] in self?.connected() }
            session.onSettings = { [weak self] in self?.keepTransparencyLevel() }
            session.liveEQUnlocked = { [weak self] in self?.modelHasLiveEQ ?? false }
            session.onBattery = { [weak self] in self?.logBattery($0) }
            return
        }
        #endif
        #if os(macOS)
        let race = MacRaceLink(restoreIdentifier: "io.github.janhurn9400.FlyEQ.central")
        #else
        let race = CoreBluetoothLink(restoreIdentifier: "io.github.janhurn9400.FlyEQ.central")
        #endif
        let bes = BESLink(writable: Self.besWritable, masksCommands: Self.besMasksCommands)
        let link = BudsLink(race: race, bes: bes)
        self.link = link
        transport = link
        session = BudsSession(transport: link)
        session.onConnected = { [weak self] in self?.connected() }
        session.onSettings = { [weak self] in self?.keepTransparencyLevel() }
        session.liveEQUnlocked = { [weak self] in self?.modelHasLiveEQ ?? false }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) {
            [weak self] _ in MainActor.assumeIsolated { self?.modelMayHaveChanged() }
        }
        session.onBattery = { [weak self] in self?.logBattery($0) }
        link.onStateChange = { [weak self] in self?.linkChanged($0) }
        bes.known = { [weak self] in
            (self?.profiles ?? []).filter { $0.chip == BESControl.chipName }.flatMap(\.linkIDs)
                .compactMap { $0.hasPrefix("ble:") ? UUID(uuidString: String($0.dropFirst(4))) : nil }
        }
        // New earbuds only while sound goes to Bluetooth headphones, so nobody else's pair is picked up.
        bes.mayScan = { SystemVolume.isBluetoothOutput }
        bes.stored = { Self.besBackup($0) }
        bes.store = { id, backup in
            guard let backup, let data = try? JSONEncoder().encode(backup) else { return false }
            UserDefaults.standard.set(data, forKey: "besEQ.\(id)")
            return Self.besBackup(id) == backup
        }
    }

    // MARK: BES2600

    /// The noise mode, confirmed on the tester's earbuds (2026-12-28). The other switches are only shown.
    private static let besWritable: Set<BES.Setting> = [.noise]
    #if BES_WRITE_TEST
    /// Test builds for the tester's earbuds: commands on a masked connection (`BESChannel`).
    private static let besMasksCommands = true
    #else
    private static let besMasksCommands = false
    #endif

    /// The saved EQ of one BES2600 pair. It stays when the profile is deleted: the earbuds may still hold one of ours.
    /// Else the one of the earlier EQ test page, so an EQ left from that test can still be undone.
    private static func besBackup(_ id: String) -> BESEQ.Backup? {
        let d = UserDefaults.standard
        return (d.data(forKey: "besEQ.\(id)") ?? d.data(forKey: "besEQTestBackup"))
            .flatMap { try? JSONDecoder().decode(BESEQ.Backup.self, from: $0) }
    }

    /// The earbuds shown have a BES2600: one EQ, which they keep themselves.
    var isBES: Bool { shownChipName == BESControl.chipName }

    var canSetNoise: Bool { canWrite && (!session.isBES || session.besWritable.contains(.noise)) }

    /// The EQ from another app that a BES2600 pair holds becomes its original one.
    func adoptBESEQ() {
        guard canPickEQ, sendLoop == nil, pendingEQ == nil, session.adoptBESEQ() else { return }
        activeCustomID = nil
        Task { await readStockCurves() }
    }

    /// The link's identifier of the connected earbuds (demo mode: none, the name stands in).
    var linkDeviceID: String? { link?.deviceID }

    /// Puts the shown profile's EQs, tuning and factory tunings in place. Sends nothing.
    func loadProfileData() {
        loadingProfile = true
        defer { loadingProfile = false }
        store = CustomEQStore(profile: currentProfileID ?? ProfileStore.unassigned)
        queuedCurve = nil
        customEQs = store.load()
        activeCustomID = store.activeID.flatMap { id in customEQs.contains { $0.id == id } ? id : nil }
        liveOverSelection = activeCustomID == nil ? nil : store.activeOverSelection
        stockCurves = store.loadStock()
        cleanBass = store.cleanBass
        musicLimit = store.musicLimit
        bassFixSuggested = store.bassFixSuggested
        hearing = store.hearing
        // The battery page shows the history of the profile shown, also offline.
        if let id = currentProfileID {
            batteryLog.use(device: "profile:\(id.uuidString)", legacyName: currentProfile?.bluetoothName)
        }
    }

    /// Still no RACE buds some seconds after the search began: the UI offers the report for unknown earbuds.
    private(set) var searchingLong = false
    @ObservationIgnored private var searchTimer: Task<Void, Never>?

    private func linkChanged(_ state: CoreBluetoothLink.State) {
        linkState = state
        if case .ready = state {} else { earbudsGone() }
        switch state {
        case .searching, .disconnected:
            guard searchTimer == nil else { return }
            searchTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                self?.searchingLong = true
            }
        default:
            searchTimer?.cancel()
            searchTimer = nil
            searchingLong = false
        }
    }

    private func logBattery(_ battery: Battery) {
        // Only for recognised earbuds shown now, so a reading never lands in another profile's history.
        guard isReady, let id = currentProfileID else { return }
        batteryLog.use(device: "profile:\(id.uuidString)", legacyName: currentProfile?.bluetoothName)
        batteryLog.record(battery, noise: session.noiseControl)
    }

    /// No RACE earbuds found for a while: offer "Unknown earbuds: create report".
    var offersUnknownReport: Bool { searchingLong && !isReady }

    func start() {
        if let id = currentProfileID {
            batteryLog.use(device: "profile:\(id.uuidString)", legacyName: currentProfile?.bluetoothName)
        }
        if let link {
            link.start()
        } else {
            // Debug: `-demoName "<name>"` names the simulated buds (screenshots without "Demo" in them).
            linkState = .ready(UserDefaults.standard.string(forKey: "demoName") ?? "Demo-Buds")
            transport.onReady?()
        }
    }

    /// Connected, and the earbuds shown are the connected ones (not another profile, not new earbuds before "Add").
    var isReady: Bool { session.isReady && transport.isReady && showsConnectedEarbuds }

    /// The profile whose earbuds the session's readings (battery, settings) come from.
    private var readingsProfile: UUID?

    /// The session's readings belong to the earbuds shown. They stay over a short disconnect, but are never shown for
    /// another profile.
    private var showsReadings: Bool {
        isReady || (!viewsOtherThanConnected && readingsProfile != nil && readingsProfile == currentProfileID)
    }
    var battery: Battery? { showsReadings ? session.battery : nil }
    var settings: DeviceSettings? { showsReadings ? session.settings : nil }
    var noiseControl: NoiseControl? { settings?.noiseControl }

    /// How the buds are connected: GATT (Bluetooth LE service) or, on the Mac, classic RFCOMM; nil when not connected.
    var connectionKind: String? {
        guard isReady, link != nil else { return nil }
        #if os(macOS)
        if (link?.race as? MacRaceLink)?.usesRFCOMM == true { return String(localized: "Classic Bluetooth (RFCOMM)") }
        #endif
        return String(localized: "Bluetooth GATT")
    }

    /// Connected, and the chip is verified or speaks the Flycc channel (experimental). Everything else is read only.
    /// Not while the bass fix writes: nothing else goes out then.
    var canWrite: Bool { isReady && session.writeAccess != .readOnly && !bassFix.isWriting }

    /// An EQ can be chosen. Not during the hearing test, which measures through the factory tuning.
    var canPickEQ: Bool { canWrite && !hearingSuspended }

    /// The factory presets the connected buds have: all five on verified chips, else as many as their settings
    /// announce (the Max V3 TB has 3).
    var availablePresets: [EQPreset] {
        let all = EQPreset.allCases
        // Offline: as many as the profile's earbuds had (the Max V3 TB has 3).
        guard isReady else { return Array(all.prefix(currentProfile?.presetCount ?? all.count)) }
        guard session.chip?.isVerified != true, let n = session.eqPresetCount else { return Array(all) }
        return Array(all.prefix(n))
    }

    /// Explains the read-only mode for buds whose chip could not be matched.
    var readOnlyNotice: String? {
        guard isReady, !session.isBES else { return nil }
        if session.chipUnknown {
            return String(localized: "The chip of these earbuds could not be read. FlyEQ only shows information and sends no settings.")
        }
        if let chip = session.chip, session.writeAccess == .readOnly {
            return String(localized: "These earbuds (\(chip.shortName)) do not respond like Flycc earbuds. FlyEQ only shows information and sends no settings. A diagnostics export helps to add support for them.")
        }
        return nil
    }

    /// Connected, read only, and the Flycc channel gave neither battery nor settings: the controls would all be
    /// empty, so the UI shows only the chip and the way to a diagnostics export.
    var isUnsupported: Bool {
        isReady && !session.isBES && session.writeAccess == .readOnly && session.battery == nil && session.settings == nil
            && (session.chip != nil || session.chipUnknown)
    }

    /// Shown for other chips that speak the Flycc channel: writes are allowed and read back.
    var experimentalNotice: String? {
        guard isReady, session.writeAccess == .experimental, !isConfirmedModel, let chip = session.chip else { return nil }
        if session.isBES {
            return String(localized: "Experimental: FlyEQ was tested on one pair of BES2600 earbuds so far. The EQ and noise control can be changed, the other settings are only shown.")
        }
        return String(localized: "Experimental: \(chip.shortName) has not been tested. Every change is read back; FlyEQ reports features that did not take effect.")
    }

    /// Preset name: the Flycc table for the tested AB157x buds, neutral numbers for other chips
    /// (Flycc picks one of several name tables per product, see docs/protocol.md).
    /// Names by the picked model where the table knows them (Flycc's names differ per model, the buds only report the
    /// index), else Flycc's names on tested chips, else neutral numbers.
    func presetName(_ preset: EQPreset) -> String {
        let i = Int(preset.rawValue)
        if isBES { return String(localized: "Original EQ") }
        if let names = CloneModels.model(id: myModel)?.presetNames, i < names.count { return names[i] }
        // The chip of the earbuds shown, not of other ones connected meanwhile.
        let verified = shownChipName.map { ChipInfo(name: $0).isVerified } ?? false
        return verified ? preset.displayName : String(localized: "Preset \(i + 1)")
    }

    /// Mac: the answer to the HR check (`AT+CB` over classic SPP, `HRCheckRow`), without serial numbers.
    var hrStatus: HRBuild.Status?

    /// Diagnostic report (read only) as a JSON document for export.
    func makeDiagnostics(functionTest: FunctionTestReport? = nil) async -> DiagnosticsDocument? {
        guard isReady else { return nil }
        var report = await session.collectDiagnostics()
        report.functionTest = functionTest
        report.hrProbe = hrStatus?.keys
        report.platform = Self.platformDescription
        if !CloneModels.candidates(chipName: session.chip?.name).isEmpty {
            report.model = ModelPicker.report(key: CloneModels.key(chipName: session.chip?.name))
                ?? detectedModel.map { CloneModels.report(id: $0.id) }
        }
        guard let data = try? report.jsonData() else { return nil }
        return DiagnosticsDocument(data: data, fileName: report.fileName)
    }

    /// The model the user picked in the community table (`CloneModels` id), for the chip connected now or, offline,
    /// the only one ever picked.
    var myModel: String? {
        _ = modelChoices  // the choice lives in UserDefaults, which Observation does not see
        let d = UserDefaults.standard
        if let key = CloneModels.key(chipName: shownChipName) {
            if let id = d.string(forKey: ModelPicker.defaultsKey(key)), CloneModels.model(id: id) != nil { return id }
            // Offline, what the profile's earbuds gave away last time (the connected ones may be others).
            if let id = isReady ? detectedModel?.id : currentProfile?.detectedModel { return id }
            // A chip only one model uses needs no question.
            let candidates = CloneModels.candidates(chipName: shownChipName)
            return candidates.count == 1 ? candidates[0].id : nil
        }
        // No chip known: the one model picked for this profile.
        let suffix = currentProfileID.map { "@\($0.uuidString)" } ?? ""
        let picked = Set(d.dictionaryRepresentation().compactMap { k, v in
            k.hasPrefix("cloneModel.") && (suffix.isEmpty ? !k.contains("@") : k.hasSuffix(suffix))
                ? (v as? String).flatMap { $0.isEmpty ? nil : $0 } : nil
        })
        return picked.count == 1 ? picked.first : nil
    }

    /// Where a report is made, e.g. "macOS 26.1, FlyEQ 0.9.3 (34)": transport and app version matter for reading it.
    static var platformDescription: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        #if os(macOS)
        let os = "macOS"
        #else
        let os = "iOS"
        #endif
        let info = Bundle.main.infoDictionary
        let app = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        return "\(os) \(v.majorVersion).\(v.minorVersion).\(v.patchVersion), FlyEQ \(app)"
    }

    /// The model the buds give away themselves (Flycc's project id, the firmware's project number), nil unless exactly
    /// one of the chip's models fits.
    var detectedModel: CloneModel? {
        CloneModels.detect(chipName: session.chip?.name, firmware: session.chip?.firmware, info: session.deviceInfo)
    }

    /// Over-ear headphones (a "Max" model picked in the table): one battery, no case lid.
    var isHeadphones: Bool { CloneModels.model(id: myModel)?.headphones == true }

    /// Symbol for the user's earbuds everywhere in the app: headphones on a Max model.
    var budsSymbol: String { isHeadphones ? "headphones" : "earbuds" }

    /// Bumped when the user picks a model, so everything that depends on `myModel` follows at once.
    var modelChoices = 0 {
        didSet {
            modelMayHaveChanged()
            if musicLimit == nil { Task { await readMusicLimit() } }  // picked after connecting
        }
    }

    /// Symbol for a profile: the model its earbuds gave away or the user picked for it, else what its chip allows.
    func symbol(for p: DeviceProfile) -> String {
        if p.id == currentProfileID { return budsSymbol }
        let picked = CloneModels.key(chipName: p.chip).flatMap { UserDefaults.standard.string(forKey: "cloneModel.\($0)@\(p.id.uuidString)") }
        if let m = CloneModels.model(id: picked) ?? CloneModels.model(id: p.detectedModel) { return m.symbol }
        let candidates = CloneModels.candidates(chipName: p.chip)
        return !candidates.isEmpty && candidates.allSatisfy(\.headphones) ? "headphones" : "earbuds"
    }

    /// The model a received EQ was made on, when that is known to be another one than the user's.
    func otherModel(_ preset: SharedPreset) -> CloneModel? {
        guard let mine = myModel, let theirs = CloneModels.model(id: preset.origin?.model), theirs.id != mine,
              !preset.isMade(forModel: mine, stock: stockCurves) else { return nil }
        return theirs
    }

    /// Which models to ask about, where the model matters (sharing, the gallery's "My Earbuds"): only while the user
    /// has not answered for this chip and the chip fits more than one model.
    var modelQuestion: (key: String, candidates: [CloneModel])? {
        _ = modelChoices  // the choice lives in UserDefaults, which Observation does not see
        guard isReady, let key = CloneModels.key(chipName: session.chip?.name) else { return nil }
        let candidates = CloneModels.candidates(chipName: session.chip?.name)
        guard candidates.count > 1, detectedModel == nil,
              (UserDefaults.standard.string(forKey: ModelPicker.defaultsKey(key)) ?? "").isEmpty else { return nil }
        return (key, candidates)
    }

    /// Where a shared EQ is made: the picked model's name, else the chip (never the Bluetooth name, which often holds
    /// the owner's name), and the fingerprint of the factory tuning it builds on. Nil before the buds were read.
    func presetOrigin(base: EQPreset?) -> SharedPreset.Origin? {
        let model = CloneModels.model(id: myModel)
        guard let device = model?.name ?? CloneModels.key(chipName: shownChipName) else { return nil }
        return SharedPreset.Origin(device: device, model: model?.id, tuning: base.flatMap { stockCurves[$0]?.fingerprint })
    }

    var deviceName: String {
        currentProfile?.name ?? linkName ?? String(localized: "Earbuds")
    }

    /// The Bluetooth name of the earbuds connecting or connected now.
    var linkName: String? {
        switch linkState {
        case .connecting(let n), .ready(let n): n
        default: nil
        }
    }

    var statusText: String {
        if viewsOtherThanConnected { return offlineStatus }
        return switch linkState {
        case .idle: String(localized: "Starting …")
        case .bluetoothOff: String(localized: "Bluetooth is off")
        case .unauthorized: String(localized: "No Bluetooth permission")
        case .unsupported: String(localized: "Bluetooth is not supported")
        case .searching: String(localized: "Looking for earbuds …")
        case .connecting: String(localized: "Connecting …")
        case .ready where session.isSilent: String(localized: "Connected, no answer")
        case .ready where connectedProfileID == nil && newEarbuds == nil: String(localized: "Connecting …")
        case .ready: session.chip.map { String(localized: "Connected · \($0.shortName)") } ?? String(localized: "Connected")
        case .disconnected: String(localized: "Disconnected, reconnecting …")
        }
    }

    /// Shown under the status when not connected.
    var hint: String? {
        switch linkState {
        case .unauthorized:
            String(localized: "Allow FlyEQ to use Bluetooth in System Settings under Privacy & Security.")
        case .ready where session.isSilent && session.isBES:
            String(localized: "The earbuds don’t answer. Close the HBluetooth app completely, put the earbuds in the case for a moment and connect them again.")
        case .ready where session.isSilent:
            String(localized: "The earbuds don’t answer. Is FlyEQ or Flycc open on another device, such as a Mac, iPhone or iPad? Close it there, and FlyEQ picks the earbuds up by itself.")
        case .searching, .disconnected:
            String(localized: "Take the earbuds out of the case and connect them to this device. The Flycc app must not be open at the same time.")
        default:
            nil
        }
    }

    /// Why no EQ can be chosen right now (greyed-out rows say why); nil while one can, or for the moment of connecting.
    var eqLockedReason: String? {
        if canWrite, session.isBES, !session.allowsCustomEQ { return String(localized: "FlyEQ can’t change the EQ of these earbuds yet.") }
        guard !canWrite, !bassFix.isWriting else { return nil }
        if isReady { return String(localized: "FlyEQ can’t change the EQ of these earbuds yet.") }
        if !viewsOtherThanConnected {
            switch linkState {
            case .connecting: return nil
            case .ready where !session.isSilent: return nil
            default: break
            }
        }
        return String(localized: "\(deviceName) is not connected. Connect it to play an EQ; you can edit your own EQs any time.")
    }

    func setNoise(_ value: NoiseControl) {
        guard canSetNoise, pendingNoise == nil, value != session.noiseControl else { return }
        pendingNoise = value
        Task {
            defer { pendingNoise = nil }
            do {
                try await session.setNoiseControl(value)
                errorMessage = nil
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    /// Transparency level (`TransparencyGain`, 0.01 dB) being written, for the slider's busy state.
    private(set) var pendingTransparency: Int?

    /// The transparency level slider (Settings): on earbuds whose firmware has it (AB1571, Max V3 TB).
    var showsTransparencyLevel: Bool { canWrite && session.supportsTransparencyGain }

    /// The level can be changed only while transparency plays: the buds apply the gain to the active mode.
    var transparencyLevelActive: Bool { session.noiseControl == .transparency }

    /// The level these earbuds report, or while transparency is off the one FlyEQ will set again.
    var transparencyLevel: Int? {
        guard session.forgetsTransparencyGain, !transparencyLevelActive, session.transparencyGain != nil,
              let kept = store.transparencyLevel else { return session.transparencyGain }
        return kept
    }

    /// Picked while another level was being written; sent right after it.
    private var queuedTransparency: Int?
    /// Levels in a row that could not be set again: after a few FlyEQ stops asking until the next connection.
    @ObservationIgnored private var failedRestores = 0

    /// The Max V3 TB forgets the level in the case: whenever its settings were read and transparency plays, the level
    /// is checked and set again if needed. Quiet when it fails; the next read of the settings tries again.
    private func keepTransparencyLevel() {
        guard canWrite, session.forgetsTransparencyGain, transparencyLevelActive, pendingTransparency == nil,
              failedRestores < 3, let kept = store.transparencyLevel else { return }
        pendingTransparency = kept
        Task {
            // Just switched to: let the mode start first.
            try? await Task.sleep(for: .milliseconds(700))
            let reads = await session.readTransparencyGain()
            if canWrite, queuedTransparency == nil,
               let level = TransparencyGain.toRestore(kept: kept, reads: reads, mode: session.noiseControl) {
                do {
                    try await session.setTransparencyGain(level)
                    failedRestores = 0
                } catch {
                    // Switched to another mode meanwhile is no failure.
                    if transparencyLevelActive { failedRestores += 1 }
                }
            }
            transparencyWritten()
        }
    }

    private func transparencyWritten() {
        pendingTransparency = nil
        if let next = queuedTransparency {
            queuedTransparency = nil
            setTransparencyGain(next)
        }
    }

    func setTransparencyGain(_ centi: Int) {
        guard canWrite, transparencyLevelActive else { return }
        if pendingTransparency != nil {
            // The slider stays usable while one level is written: the latest pick follows right after.
            queuedTransparency = centi
            pendingTransparency = centi
            return
        }
        guard centi != session.transparencyGain else { return }
        pendingTransparency = centi
        let store = store  // the profile it was chosen for
        Task {
            do {
                try await session.setTransparencyGain(centi)
                if session.forgetsTransparencyGain {
                    store.transparencyLevel = centi == 0 ? nil : centi
                    failedRestores = 0
                }
                errorMessage = nil
            } catch {
                errorMessage = Self.message(for: error)
                await session.readTransparencyGain()
            }
            transparencyWritten()
        }
    }

    /// A further setting can be changed: buds writable and the command approved (tested with the CLI).
    func optionWritable(_ option: BudsOption) -> Bool {
        if session.isBES {
            let setting: BES.Setting? = option == .wearDetection ? .wearDetection : option == .gameMode ? .gameMode : nil
            return canWrite && setting.map(session.besWritable.contains) == true
        }
        return canWrite && OutgoingGuard.isApproved(option) && optionShown(option)
    }

    /// The picked model's settings as Flycc shows them (the Max V3 TB has no stem or head-tracking settings); all
    /// when no model is picked or the table lists none.
    func optionShown(_ option: BudsOption) -> Bool {
        CloneModels.model(id: myModel)?.options?.contains(option) ?? true
    }

    /// The noise modes the picked model has (the Max V3 TB has no adaptive mode).
    var noiseModes: [NoiseControl] { CloneModels.model(id: myModel)?.noiseModes ?? NoiseControl.allCases }

    /// The picked model has its live EQ confirmed (`CloneModel.liveEQ`); the session lets custom EQs through on an
    /// experimental chip then.
    var modelHasLiveEQ: Bool { CloneModels.model(id: myModel)?.liveEQ == true }

    /// A clone model we have confirmed on real hardware (its live EQ is verified, `CloneModel.liveEQ`), e.g. the
    /// Max V3 TB. Such a model is shown as supported, not experimental: the chip itself is still unverified, so
    /// writes keep the read-back path, but the user should not see a scary "untested" warning for a model we know works.
    var isConfirmedModel: Bool { modelHasLiveEQ }

    /// Picking such a model while connected unlocks the live EQ: read its factory tunings then (the picker writes
    /// the choice straight to the defaults, so the change comes in as a defaults notification).
    @ObservationIgnored private var lastLiveEQ = false
    private func modelMayHaveChanged() {
        let now = modelHasLiveEQ
        guard now != lastLiveEQ else { return }
        lastLiveEQ = now
        if now { startProfileSession() }  // factory tunings, slots, limiter: everything the model unlocks
    }

    /// Further settings that are shown but cannot be changed yet.
    var unapprovedOptions: [BudsOption] { BudsOption.allCases.filter { !OutgoingGuard.isApproved($0) } }

    func setOption(_ option: BudsOption, _ value: UInt8) {
        guard canWrite, pendingOption == nil, session.settings?.value(option) != value else { return }
        pendingOption = option
        Task {
            defer { pendingOption = nil }
            do {
                try await session.setOption(option, value: value)
                errorMessage = nil
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    /// `forTest`: the hearing test's own switch; nothing else changes the EQ while it runs.
    func setEQ(_ value: EQPreset, forTest: Bool = false) {
        // Same preset again only when the compensation has to be added or removed.
        let compensated = session.customEQ != nil
        guard canWrite, forTest || !hearingSuspended, pendingEQ == nil, value != session.eqPreset || activeCustomID != nil || activeSlot != nil
                || compensated != !hearingBands.isEmpty else { return }
        pendingEQ = value
        let profile = currentProfileID
        Task {
            defer { pendingEQ = nil }
            do {
                // A slot being written selects its own EQ at the end: the preset comes after it.
                for _ in 0..<200 where pendingSlot != nil { try await Task.sleep(for: .milliseconds(100)) }
                // A custom curve still on its way would land after the preset and override it: drop the queued one
                // and let the one in flight finish first.
                queuedCurve = nil
                await sendLoop?.value
                try await session.setEQPreset(value)
                guard currentProfileID == profile else { return }
                activeCustomID = nil
                errorMessage = nil
                sendCompensatedPreset(value)
            } catch {
                errorMessage = Self.message(for: error)
                // The EQ that played was deleted: nothing to go back to.
                if let id = activeCustomID, customEQ(id) == nil { activeCustomID = nil }
            }
        }
    }

    // MARK: - Custom EQ

    enum EQChoice: Hashable {
        case preset(EQPreset)
        case custom(UUID)
        /// A custom slot on the buds that no EQ in the app matches (saved by another app).
        case slot(Int)

        /// An own EQ or a slot, not a factory preset.
        var isOwn: Bool { if case .preset = self { false } else { true } }
    }

    /// What the EQ list shows as selected.
    var eqChoice: EQChoice? {
        if let p = pendingEQ { return .preset(p) }
        if let id = activeCustomID { return .custom(id) }
        guard isReady else { return nil }
        if let slot = activeSlot { return slotOwner(slot).map { .custom($0.id) } ?? .slot(slot.index) }
        return session.eqPreset.map(EQChoice.preset)
    }

    func customEQ(_ id: UUID) -> CustomEQ? { customEQs.first { $0.id == id } }

    /// At most this many own EQs (the same as a transfer carries), checked wherever one is added.
    static let maxEQs = PresetLibrary.maxCount
    var canAddEQ: Bool { customEQs.count < Self.maxEQs }

    /// The factory tuning that plays now, the starting point of a new EQ: the base of the EQ playing (live or from its
    /// slot), else the preset the buds report. Nil (flat) when it plays without a base, or on chips whose factory
    /// tunings the app cannot read (no live EQ there), where a base could not be sent anyway.
    var currentBase: EQPreset? {
        if isReady, session.chip != nil, !session.allowsCustomEQ { return nil }
        switch eqChoice {
        case .preset(let p): return p
        case .custom(let id): return customEQ(id)?.base
        case .slot: return nil  // another app's curve, the factory tuning already inside
        case nil: return .slEQ
        }
    }

    /// Makes a custom curve the active EQ and sends it.
    func applyCustom(_ id: UUID) {
        guard let eq = customEQ(id), !hearingSuspended else { return }
        // Chosen while a preset switch is still running: right after it, or the preset would win.
        if pendingEQ != nil { return whenIdle { $0.applyCustom(id) } }
        if case .saved(let slot) = budsState(eq), canUseSlots {
            // Stored on the buds (with the current hearing compensation): just switch there, nothing is written.
            // An outdated slot is sent live instead, so what plays is always current.
            selectSlot(slot)
            return
        }
        activeCustomID = id
        pickedDuringSlot = true
        send(eq)
    }

    /// Stores an edited curve; sends it right away when it is the active one (coalesced while dragging).
    func updateCustom(_ eq: CustomEQ) {
        var clean = eq.sanitized
        guard let i = customEQs.firstIndex(where: { $0.id == clean.id }) else { return }
        // Set back to flat by hand: the described changes are gone from the curve, so from the list too.
        if clean.changes?.hasActive == true, clean.bands.allSatisfy({ $0.gain == 0 }) {
            clean.changes = nil
            clean.modeBeforeChanges = nil
        }
        if let watched = undoWatches, watched.id == clean.id, watched.bands != clean.bands { dismissUndo() }
        customEQs[i] = clean
        draftEQs.remove(clean.id)   // a real edit: this EQ is kept now
        // Also when it plays from its slot: edits are heard live (the slot is updated with the buds icon).
        if activeCustomID == clean.id || (activeCustomID == nil && eqChoice == .custom(clean.id)) {
            activeCustomID = clean.id
            guard !hearingSuspended else { return }  // plays when the test is over
            pickedDuringSlot = true
            send(clean)
        }
    }

    /// EQs belong to a pair of earbuds: none can be made or imported before the first earbuds were added, so no EQ
    /// made without hearing it on real earbuds plays on the first ones that connect.
    var hasProfile: Bool { currentProfileID != nil }

    @discardableResult
    func newCustom() -> UUID? {
        guard hasProfile, canAddEQ else { return nil }
        var n = customEQs.count + 1
        while customEQs.contains(where: { $0.name == String(localized: "My EQ \(n)") }) { n += 1 }
        // Same starting point as what plays now (also when an EQ plays from its slot).
        let eq = CustomEQ.new(named: String(localized: "My EQ \(n)"), base: currentBase)
        playedBeforeDraft = eqChoice.map { [eq.id: $0] } ?? [:]
        customEQs.append(eq)
        draftEQs.insert(eq.id)   // not kept unless the user actually changes something
        return eq.id
    }

    /// Called when an EQ editor closes. If this EQ was created by "New EQ" and never touched (still a flat basic
    /// curve on its default base), it is removed, so opening "New EQ" and leaving again saves nothing.
    /// The Mac menu moves between bubble and window: the editor that disappears lives on in the other one.
    @ObservationIgnored var movesEditor = false

    func discardUntouchedDraft(_ id: UUID) {
        guard draftEQs.contains(id) else { return }
        draftEQs.remove(id)
        let before = playedBeforeDraft.removeValue(forKey: id)
        guard let eq = customEQ(id), eq.mode == .basic, eq.found == nil,
              eq.bands.allSatisfy({ $0.gain == 0 }) else { return }
        // The draft played while it was open: back to the own EQ (or slot) from before, not to its factory tuning.
        if eqChoice == .custom(id), let before {
            switch before {
            case .custom(let old) where customEQ(old) == nil: break  // deleted meanwhile
            case .slot where !canWrite, .preset: break
            case .custom, .slot:
                customEQs.removeAll { $0.id == id }
                activeCustomID = nil
                return restore(before)
            }
        }
        deleteCustom(id, undoable: false)
    }

    /// Before another profile is shown: new EQs nobody touched do not stay behind in this one.
    func discardUntouchedDrafts() {
        for id in draftEQs {
            customEQs.removeAll { $0.id == id && $0.mode == .basic && $0.bands.allSatisfy { $0.gain == 0 } }
            if let active = activeCustomID, customEQ(active) == nil { activeCustomID = nil }
        }
        draftEQs = []
        playedBeforeDraft = [:]
    }

    // MARK: Hearing test

    /// The base the hearing test plays through: the factory tuning that plays now (so the test hears what the
    /// user hears, minus their own changes).
    var hearingTestBase: EQPreset {
        switch eqChoice {
        case .preset(let p): p
        case .custom(let id): customEQ(id)?.base ?? .slEQ
        default: session.eqPreset ?? .slEQ
        }
    }

    /// The hearing test plays the factory tuning `preset` live (`0x0E03`), without the compensation. No preset
    /// switch on the buds: switching while their audio stream starts hung the firmware (AB1571AM, Mac and Android,
    /// 2026-12-06). Falls back to the preset switch when the factory curve is unknown.
    func playForHearingTest(_ preset: EQPreset) {
        guard stockCurves[preset] != nil else { setEQ(preset, forTest: true); return }
        hearingTestPreset = preset
        send(CustomEQ(name: "", bands: [], mode: .graphic, base: preset))
    }

    // MARK: Find my sound

    /// Plays a "Find my sound" setting (bass, vocals, treble, `SoundAxes`) on the factory tuning `base` live, with
    /// the hearing compensation on top, `trim` dB quieter (A/B level matching). Stays the live curve until
    /// `endPreview()`, also when audio starts.
    /// `other`: the side it is compared with; both get the headroom of the one that needs more, so the pair stays level.
    func previewSound(_ tone: [Double], base: EQPreset, trim: Double = 0, other: (tone: [Double], trim: Double)? = nil) {
        let eq = CustomEQ(name: "", bands: SoundAxes.bands(tone), mode: .graphic, base: base)
        var sides: [(bands: [PEQBand], trim: Double)] = [(eq.bands, trim)]
        if let other { sides.append((SoundAxes.bands(other.tone), other.trim)) }
        let next: LiveCurve = (eq, trim + sharedHeadroom(sides, base: base), false)
        preview = next
        send(next)
    }

    // MARK: Clean Bass

    /// The switch is offered: a model whose limiter we know, and its limit was read.
    var canUseCleanBass: Bool { hasBassLimiter && musicLimit != nil }

    /// The model the bass fix is for, unless the headphones themselves say they are another one.
    var hasBassLimiter: Bool {
        MusicLimiterFix.isOffered(model: myModel, detected: isReady ? detectedModel?.id : currentProfile?.detectedModel)
    }

    /// A connected Max V3 TB that still holds bass back, and nobody was told about the fix yet: many would never find it.
    var suggestsBassFix: Bool {
        #if DEBUG
        // Screenshot hook: the demo earbuds are no Max V3 TB.
        if !bassFixSuggested, ProcessInfo.processInfo.arguments.contains("-showBassFixSuggestion") { return true }
        #endif
        return !bassFixSuggested && isReady && !viewsOtherThanConnected && hasBassLimiter && (musicLimit ?? 0) < -1
            && !bassFix.isUnlocked(self)
    }

    func closeBassFixSuggestion() {
        store.bassFixSuggested = true
        bassFixSuggested = true
    }

    /// The limit EQs have to stay below now; nil while Clean Bass is off or not available, and during the hearing test.
    var headroomLimit: Double? { cleanBass && canUseCleanBass && !hearingSuspended ? musicLimit : nil }

    func setCleanBass(_ on: Bool) {
        guard on != cleanBass else { return }
        cleanBass = on
        store.cleanBass = on
        applyHearing()
        Task { await matchSlotsByCurve() }
    }

    /// Reads the limiter before anything is sent, so the headroom fits what the earbuds do now (read only). When the
    /// read fails the last known limit stays.
    func readMusicLimit() async {
        guard hasBassLimiter, usesOldLayoutSlots else { return }
        // Written, but they still play with the old limit.
        if bassFix.needsRestart, musicLimit != nil { return }
        let profile = currentProfileID
        let limit: Double?
        do { limit = try await session.readMusicLimiter()?.limitDB } catch { return }
        // Nil: read, but not the layout we know. Then the switch goes away instead of using an old value.
        guard currentProfileID == profile, isReady, musicLimit != limit else { return }
        musicLimit = limit
        store.musicLimit = musicLimit
    }

    /// The limiter's raw data from both cups, for the byte view (read only).
    /// Not right in the middle of other commands, and asked for again when an answer is missing.
    func readLimiterData(onRetry: (Error?) -> Void = { _ in }) async throws -> MusicLimiterReading {
        await waitForCommands()
        return try await session.readMusicLimiterBothCups(attempts: 3, onRetry: onRetry)
    }

    /// Compares what both ear cups have stored (read only), after whatever else is being sent.
    func compareSides(onFound: (SidesReport) -> Void) async throws -> SidesReport {
        await waitForCommands()
        return try await session.compareSides(onFound: onFound)
    }

    private func waitForCommands() async {
        for _ in 0..<150 where isReady && (startupReads > 0 || isSendingCommands) {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// How much quieter this EQ plays because of Clean Bass (≤ 0; 0 when it needs nothing or its base is unknown).
    /// From the target curve, within the fit's error of what is sent.
    func headroom(bands: [PEQBand], base: EQPreset?) -> Double {
        sharedHeadroom([(bands, 0)], base: base)
    }

    /// The same once the headphones were restarted after a write of the bass fix; nil when no restart is due.
    func headroomAfterRestart(bands: [PEQBand], base: EQPreset?) -> Double? {
        guard headroomLimit != nil, bassFix.needsRestart, let value = bassFix.reading?.agent,
              let limit = MusicLimiter(nvkeyValue: value)?.limitDB, limit != musicLimit else { return nil }
        return sharedHeadroom([(bands, 0)], base: base, limit: limit)
    }

    /// For "more bass" while Clean Bass is on: where the curve on this base still has room below the limiter. Nil: the
    /// plain lift (Clean Bass is off, or the base is unknown).
    func bassRoom(base: EQPreset?) -> BassRoom? {
        guard let limit = headroomLimit else { return nil }
        let curve = base.flatMap { stockCurves[$0] }
        if base != nil, curve == nil { return nil }
        return BassRoom(base: curve, extra: hearingBands, limitDB: limit)
    }

    /// The slot of `eq` was written at another level than Clean Bass gives it now. An EQ that needs no headroom either
    /// way keeps its slot.
    func slotLevelChanged(_ eq: CustomEQ) -> Bool {
        guard eq.slotLimit != headroomLimit else { return false }
        let side = [(bands: eq.bands, trim: 0.0)]
        return sharedHeadroom(side, base: eq.base, limit: eq.slotLimit) != sharedHeadroom(side, base: eq.base, limit: headroomLimit)
    }

    private func sharedHeadroom(_ sides: [(bands: [PEQBand], trim: Double)], base: EQPreset?) -> Double {
        sharedHeadroom(sides, base: base, limit: headroomLimit)
    }

    private func sharedHeadroom(_ sides: [(bands: [PEQBand], trim: Double)], base: EQPreset?, limit: Double?) -> Double {
        guard let limit else { return 0 }
        let curve = base.flatMap { stockCurves[$0] }
        if base != nil, curve == nil { return 0 }
        let need = sides.map { side in
            let target = PEQFit.targetDB(base: curve, user: side.bands + hearingBands)
            return MusicHeadroom.trim(responseDB: target.map { $0 + side.trim }, limitDB: limit)
        }.min() ?? 0
        // The master gain ends at -12 dB. Two sides of a comparison must not run into it differently, or they are no
        // longer equally loud (1.5 dB are left for the level match of the fit).
        let room = AirohaPEQ.masterRange.lowerBound + 1.5 - (sides.map(\.trim).min() ?? 0)
        return max(need, min(0, sides.count > 1 ? room : AirohaPEQ.masterRange.lowerBound))
    }

    // MARK: EQ Tuner (natural language)

    /// The curve a Tuner intent produces, for preview and apply: `build` on the named base (fuzzy-matched, else the
    /// current base), `edit` = the active curve plus the suggested bands. Nil when the wish mapped to nothing.
    func tunerCurve(_ intent: EQTuner.Intent) -> CustomEQ? {
        CustomEQ.fromTuner(intent, current: activeCustomID.flatMap(customEQ),
                           currentBase: currentBase ?? .slEQ, name: String(localized: "EQ Tuner"),
                           presetName: presetName)
    }

    /// What a wish names as its base ("mir gefällt Pure Voice, aber …").
    enum NamedBase: Equatable {
        case preset(EQPreset), flat
        /// A preset other earbuds have, not these.
        case unavailable(String)
    }

    /// Preset names the tuner listens for: those of the user's earbuds, and known ones of others, so naming one of
    /// them gets an honest answer instead of silence.
    var tunerPresetNames: [String] {
        let own = availablePresets.map { presetName($0) }
        let others = EQPreset.allCases.map(\.displayName) + CloneModels.all.flatMap { $0.presetNames ?? [] }
        return (own + others).reduce(into: []) { list, name in
            if !list.contains(where: { $0.lowercased() == name.lowercased() }) { list.append(name) }
        }
    }

    func namedBase(_ intent: EQTuner.Intent) -> NamedBase? {
        guard intent.mode == .build, let name = intent.base else { return nil }
        if EQTuner.isFlat(name) { return .flat }
        func same(_ other: String) -> Bool { other.lowercased() == name.lowercased() }
        if let preset = availablePresets.first(where: { same(presetName($0)) }) { return .preset(preset) }
        return tunerPresetNames.contains(where: same) ? .unavailable(name) : nil
    }

    /// Stores an EQ described on another base than the open one's as a new EQ and plays it; the open one stays as it is.
    func addDescribed(_ eq: CustomEQ) -> UUID? {
        guard hasProfile, canAddEQ else { return nil }
        let clean = eq.sanitized
        customEQs.append(clean)
        endPreview()
        applyCustom(clean.id)
        return clean.id
    }

    /// Plays a Tuner curve live (RAM, `0x0E03`) through the same approved path as any custom EQ — not saved to the
    /// buds or the library. Does nothing unless the buds are writable. `endPreview()` stops it. Also plays a received
    /// preset before it is added (`ImportView`).
    func previewTunerLive(_ eq: CustomEQ) {
        guard canWrite else { return }
        if preview == nil { beforePreview = eqChoice }
        preview = (eq, 0, true)
        send(eq)
    }

    /// Ends such a preview and plays what played before it (or what was chosen meanwhile).
    func stopPreview() {
        let before = beforePreview
        endPreview()
        restore(eqChoice ?? before)
    }

    /// Result page of a found EQ: plays the EQ `id` or its factory tuning, both at the level of the quieter one.
    /// `nil` ends the comparison and plays the EQ as usual.
    func compareFound(_ id: UUID, factory: Bool?) {
        guard let eq = customEQ(id) else { return endPreview() }  // deleted meanwhile
        guard let factory else {
            endPreview()
            applyCustom(id)
            return
        }
        let flat = CustomEQ(name: "", bands: ToneEQ.bands([0, 0, 0]), mode: .basic, base: eq.base)
        let trims = PreferenceSearch.levelTrims(firstDB: AirohaPEQ.responseDB(eq.bands, at: PEQFit.grid),
                                                secondDB: AirohaPEQ.responseDB(flat.bands, at: PEQFit.grid))
        let shared = sharedHeadroom([(eq.bands, trims.first), (flat.bands, trims.second)], base: eq.base)
        let next: LiveCurve = factory ? (flat, trims.second + shared, false) : (eq, trims.first + shared, false)
        preview = next
        send(next)
    }

    /// The A/B test is over; what plays next is up to the caller (`restore` or `applyCustom`).
    func endPreview() {
        preview = nil
        beforePreview = nil
    }

    /// Stores the result of "Find my sound" (`SoundAxes`) as a graphic EQ on `base` and plays it.
    @discardableResult
    func addFoundEQ(tone: [Double], base: EQPreset, chosen: [Double]? = nil) -> UUID? {
        guard hasProfile, canAddEQ else { return nil }
        var n = 1
        func name(_ n: Int) -> String { n == 1 ? String(localized: "Find My Sound") : String(localized: "Find My Sound \(n)") }
        while customEQs.contains(where: { $0.name == name(n) }) { n += 1 }
        var eq = CustomEQ(name: name(n), bands: SoundAxes.bands(tone), mode: .graphic, base: base).sanitized
        eq.found = FoundSound(tone: tone, base: base, tuning: tuningBands, chosen: chosen)
        customEQs.append(eq)
        endPreview()
        applyCustom(eq.id)
        return eq.id
    }

    /// Reads after connecting that still run (`startProfileSession`).
    @ObservationIgnored private var startupReads = 0

    /// An EQ command is on its way (preset, live curve, slot or noise control).
    var isSendingCommands: Bool { pendingEQ != nil || pendingNoise != nil || pendingSlot != nil || isSendingCustom }

    /// Plays `choice` again (after the hearing test, or when it was cancelled or its result discarded).
    func restore(_ choice: EQChoice?) {
        switch choice {
        case .preset(let p) where p == session.eqPreset && activeCustomID == nil:
            // The buds still have this preset; the test only laid a live curve over it. Send it again with the
            // compensation (or go back to the plain preset when it is off).
            applyHearing()
        case .preset(let p): setEQ(p)
        case .custom(let id): applyCustom(id)
        case .slot(let i): selectSlot(i)
        case nil: break
        }
    }

    /// The bands added on top of every EQ now (empty when off, during the hearing test, or without a result).
    var hearingBands: [PEQBand] {
        guard !hearingSuspended, let hearing, hearing.enabled else { return [] }
        return hearing.bands
    }

    /// Personal Tuning as it plays outside the hearing test (empty when off or without a result).
    var tuningBands: [PEQBand] {
        guard let hearing, hearing.enabled else { return [] }
        return hearing.bands
    }

    /// A found sound was chosen with another Personal Tuning than the one playing now (switched, changed strength or a
    /// new test): the two now add up, or the sound misses what the tuning used to give. 1 dB anywhere counts.
    func tuningChanged(_ found: FoundSound) -> Bool {
        guard let then = found.tuning else { return false }
        let f = SoundMatch.frequencies
        return zip(AirohaPEQ.responseDB(then, at: f), AirohaPEQ.responseDB(tuningBands, at: f)).contains { abs($0 - $1) >= 1 }
    }

    /// Hearing compensation needs the live EQ and the factory curves for presets: verified chips, and chips whose
    /// live EQ is unlocked (their factory tunings come from the old layout).
    /// Not on BES2600 earbuds yet: they store every EQ sent and the level match of the comparisons was never tried.
    var canUseHearing: Bool { canWrite && session.allowsCustomEQ && !session.isBES }

    /// An EQ can be listened to before it is added.
    var canListen: Bool { canWrite && session.allowsCustomEQ }

    /// Sends what plays now again, with or without the hearing compensation (it was switched or changed).
    func applyHearing() {
        guard canWrite, pendingEQ == nil, !hearingSuspended else { return }
        if preview != nil { return resendLiveCurve() }  // the comparison goes on, now with the changed tuning
        if let id = activeCustomID {
            applyCustom(id)
        } else if let slot = activeSlot {
            // A slot written with another compensation plays live until it is updated (buds icon).
            if let owner = slotOwner(slot), budsState(owner) != .saved(slot.index) { applyCustom(owner.id) }
        } else if let preset = session.eqPreset {
            if hearingBands.isEmpty {
                if session.customEQ != nil { setEQ(preset) }  // back to the plain preset
            } else {
                sendCompensatedPreset(preset)
            }
        }
    }

    /// A factory preset plus the hearing compensation, sent live (needs the preset's factory curve).
    /// Without a compensation the preset plays as the earbuds hold it, also with Clean Bass on.
    private func sendCompensatedPreset(_ preset: EQPreset) {
        guard !hearingBands.isEmpty, stockCurves[preset] != nil else { return }
        send(CustomEQ(name: "", bands: [], mode: .graphic, base: preset))
    }

    /// Name or theme only: stored, not re-sent (the curve is unchanged).
    func renameCustom(_ id: UUID, to name: String) {
        guard let i = customEQs.firstIndex(where: { $0.id == id }) else { return }
        customEQs[i].name = name
        draftEQs.remove(id)
    }

    func setTheme(_ id: UUID, _ theme: Int) {
        guard let i = customEQs.firstIndex(where: { $0.id == id }) else { return }
        customEQs[i].theme = theme
    }

    // MARK: Undo

    /// The last destructive action, undoable for `undoSeconds` (glass "Undo" button). Only one at a time: a new one
    /// finalises the previous.
    struct UndoOffer: Identifiable {
        let id = UUID()
        let title: String
        let until: Date
        let undo: @MainActor () -> Void
        /// Runs when the time is up (e.g. freeing the slot of a deleted EQ), not when undone.
        let commit: (@MainActor () -> Void)?
    }

    static let undoSeconds = 10.0
    private(set) var undoOffer: UndoOffer?
    /// The EQ and curve the offer is about: another edit of that EQ ends it (`offerUndoDescribed`).
    @ObservationIgnored var undoWatches: (id: UUID, bands: [PEQBand])?

    func offerUndo(_ title: String, undo: @escaping @MainActor () -> Void, commit: (@MainActor () -> Void)? = nil) {
        undoOffer?.commit?()
        undoWatches = nil
        let offer = UndoOffer(title: title, until: Date().addingTimeInterval(Self.undoSeconds), undo: undo, commit: commit)
        undoOffer = offer
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.undoSeconds))
            guard let self, self.undoOffer?.id == offer.id else { return }
            self.undoOffer = nil
            offer.commit?()
        }
    }

    func performUndo() {
        guard let offer = undoOffer else { return }
        undoOffer = nil
        undoWatches = nil
        offer.undo()
    }

    /// Also before another profile is shown: an undo belongs to the EQs it was offered for.
    func dismissUndo() {
        guard let offer = undoOffer else { return }
        undoOffer = nil
        undoWatches = nil
        offer.commit?()
    }

    /// Settings the buds report that FlyEQ shows but cannot change (read only, `ExtraSetting`).
    var extraReadings: [ExtraReading] {
        guard let raw = settings?.raw else { return [] }
        return ExtraSetting.read(settings: raw, info: session.deviceInfo)
    }

    // MARK: Shared presets

    /// A preset received by link, QR code or file, waiting for confirmation (`ImportView`).
    var incomingPreset: IncomingPreset?

    #if os(iOS)
    /// The hearing test sheet, nil when closed (presented from the root view, see `HearingSheet`).
    var hearingTestSheet: HearingSheet?
    /// "Find my sound" is open (sheet from the root view, like the hearing test).
    var soundFinderOpen = false
    /// The button the hearing test or "Find my sound" sheet grows out of (`zoomSource`), nil: none on screen.
    var sheetSource: String?
    #endif

    /// A collection of EQs from another device (`.flyeqlib` or `flyeq://library`), waiting for confirmation.
    var incomingLibrary: IncomingLibrary?

    /// `flyeq://preset?d=…`, an AirReps Studio sound link, a `.flyeq` file, or a whole collection (`flyeq://library?d=…`, `.flyeqlib`).
    /// Only parses and validates; nothing is stored or sent yet. `transfer`: opened from "Transfer to another
    /// device"; a collection that arrives any other way (preset import, a shared QR code) comes with a warning.
    func open(_ url: URL, transfer: Bool = false) {
        do throws(PresetError) {
            if url.isFileURL {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                // Preset files are small; don't read anything big into memory.
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard size <= PresetLibrary.maxFileSize, let data = try? Data(contentsOf: url) else { throw .notAPreset }
                if url.pathExtension.lowercased() == PresetLibrary.fileExtension || (try? SharedPreset(fileData: data)) == nil,
                   let library = try? PresetLibrary(fileData: data) {
                    return receive(library, transfer: transfer)
                }
                if transfer { throw .notAPreset }
                if let preset = try? SharedPreset(fileData: data) {
                    incomingPreset = IncomingPreset(preset: preset)
                } else if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                          (try? EQTextImport.parse(text)) != nil {
                    // A text file with Equalizer APO / AutoEQ filters (e.g. "… ParametricEQ.txt").
                    importEQText(text, name: url.deletingPathExtension().lastPathComponent)
                } else {
                    incomingPreset = IncomingPreset(preset: try SharedPreset(fileData: data))
                }
            } else if PresetLibrary.isLibraryLink(url) {
                receive(try PresetLibrary(link: url), transfer: transfer)
            } else {
                if transfer { throw .notAPreset }
                if EQTextImport.studioLink(in: url.absoluteString) != nil {
                    importEQText(url.absoluteString)
                    return
                }
                incomingPreset = IncomingPreset(preset: try SharedPreset(link: url))
            }
        } catch {
            errorMessage = transfer && error == .notAPreset
                ? String(localized: "This is not a FlyEQ transfer. Import single presets under Equalizer › Import Preset.")
                : SharedPreset.message(for: error)
        }
    }

    /// Equalizer APO / AutoEQ / Squiglink filters or an AirReps Studio code, as text (pasted or from a file).
    /// Like every import it only fills the preview; nothing is stored or sent before the user confirms.
    /// Returns false when the text holds no EQ.
    @discardableResult
    func importEQText(_ text: String, name: String? = nil) -> Bool {
        do throws(EQTextImport.Failure) {
            let r = try EQTextImport.parse(text, name: name)
            incomingPreset = IncomingPreset(preset: r.preset, note: Self.importNote(r))
            return true
        } catch {
            errorMessage = switch error {
            case .graphicEQ: String(localized: "This is a GraphicEQ curve. FlyEQ imports parametric filters: in AutoEQ, take the “ParametricEQ” file.")
            case .onlyUnsupported: String(localized: "None of these filters can be played on the earbuds (only peaking and shelf filters are supported).")
            case .brokenCode: String(localized: "This AirReps code is damaged or incomplete.")
            case .tooLong: String(localized: "The text is too long for an EQ.")
            case .nothingFound: String(localized: "No EQ was found. FlyEQ reads Equalizer APO / AutoEQ filters (“Filter 1: ON PK Fc 100 Hz Gain 3 dB Q 1”) and AirReps codes.")
            }
            return false
        }
    }

    /// The clipboard as EQ text (Equalizer APO / AutoEQ filters or an AirReps code).
    func pasteEQText() {
        #if os(iOS)
        let text = UIPasteboard.general.string
        #else
        let text = NSPasteboard.general.string(forType: .string)
        #endif
        guard let text, !text.isEmpty else {
            errorMessage = String(localized: "The clipboard is empty. Copy the EQ text first (Equalizer APO, AutoEQ or an AirReps code).")
            return
        }
        importEQText(text)
    }

    nonisolated static func importNote(_ r: EQTextImport.Result) -> String {
        var parts: [String] = [r.source == .airRepsCode
            ? (r.preset.base == nil ? String(localized: "From an AirReps code, on the flat base.")
                : String(localized: "From an AirReps code, on top of the factory tuning SL EQ."))
            : String(localized: "From EQ filters, on the flat base.")]
        if r.dropped > 0 { parts.append(String(localized: "Left out after the tenth filter: \(r.dropped).")) }
        if r.unsupported > 0 { parts.append(String(localized: "Left out because the earbuds can't play their type: \(r.unsupported).")) }
        if r.switchedOff > 0 { parts.append(String(localized: "Switched-off filters left out: \(r.switchedOff).")) }
        if r.preamp != nil { parts.append(String(localized: "FlyEQ sets the level itself, so the preamp is not needed.")) }
        return parts.joined(separator: " ")
    }

    private func receive(_ library: PresetLibrary, transfer: Bool) {
        guard hasProfile else {
            errorMessage = String(localized: "Connect your earbuds first, then open it again: FlyEQ keeps EQs per pair of earbuds.")
            return
        }
        let existing = library.presets.filter(hasEQ).count
        // Personal Tuning when it differs from the one here. Outside "Transfer to another device" (a collection that came
        // the preset way, say a camera scan) it is only ever taken with its own button, never by default.
        let tuning = library.tuning.flatMap { t in hearing.map(\.transferTuning) == t ? nil : t }
        incomingLibrary = IncomingLibrary(library: library, warn: !transfer, existing: existing,
                                          tuning: tuning, replacesTuning: tuning != nil && hearing != nil)
    }

    /// All own EQs for another device, with this device's Personal Tuning (the same person: the other device should
    /// sound the same, and slots saved with it baked in are recognised there); nil without any EQ.
    var libraryForTransfer: PresetLibrary? {
        customEQs.isEmpty ? nil : PresetLibrary(presets: customEQs.prefix(PresetLibrary.maxCount).map { $0.shared(author: nil) },
                                                tuning: hearing?.transferTuning)
    }

    /// An EQ with this name and curve is already in the app.
    private func hasEQ(_ preset: SharedPreset) -> Bool {
        let eq = CustomEQ(preset)
        return customEQs.contains { $0.name == eq.name && $0.bands == eq.bands && $0.base == eq.base && $0.mode == eq.mode }
    }

    /// Adds the EQs that are not in the app yet, and with `tuning` the other device's Personal Tuning. Nothing is
    /// written to the buds: EQs already there are recognised (also those saved with that tuning baked in).
    func importLibrary(_ library: PresetLibrary, tuning: PresetLibrary.Tuning? = nil) {
        incomingLibrary = nil
        guard hasProfile else { return }
        let before = hearing
        if let tuning { hearing = HearingCompensation(transfer: tuning) }
        var added: [UUID] = []
        for preset in library.presets where !hasEQ(preset) && canAddEQ {
            var eq = CustomEQ(preset)
            var name = eq.name, n = 2
            while customEQs.contains(where: { $0.name == name }) { name = "\(eq.name) \(n)"; n += 1 }
            eq.name = name
            customEQs.append(eq)
            added.append(eq.id)
        }
        guard !added.isEmpty || tuning != nil else { return }
        Task { await matchSlotsByCurve() }
        let title = added.isEmpty ? String(localized: "Personal Tuning taken over")
            : tuning != nil ? String(localized: "\(added.count) EQs and Personal Tuning added") : String(localized: "\(added.count) EQs added")
        offerUndo(title) { [weak self] in
            guard let self else { return }
            // One of them plays: back to its factory tuning, like after deleting it.
            let playing = self.customEQs.first { added.contains($0.id) && self.eqChoice == .custom($0.id) }
            self.customEQs.removeAll { added.contains($0.id) }
            if let playing { self.leaveDeleted(playing) }
            if tuning != nil { self.whenIdle { $0.hearing = before } }
        }
    }

    /// Stores a confirmed preset as a new custom EQ (name made unique).
    @discardableResult
    func importPreset(_ preset: SharedPreset) -> UUID? {
        guard hasProfile, canAddEQ else { return nil }
        var eq = CustomEQ(preset)
        var name = eq.name, n = 2
        while customEQs.contains(where: { $0.name == name }) { name = "\(eq.name) \(n)"; n += 1 }
        eq.name = name
        customEQs.append(eq)
        incomingPreset = nil
        Task { await matchSlotsByCurve() }
        return eq.id
    }

    func duplicateCustom(_ id: UUID) {
        guard hasProfile, let eq = customEQ(id), canAddEQ else { return }
        var copy = CustomEQ(name: String(localized: "\(eq.name) Copy"), bands: eq.bands, mode: eq.mode, tone: eq.tone, base: eq.base)
        copy.theme = eq.theme
        // Right below the original: at the end of a long list the copy went unnoticed.
        let index = customEQs.firstIndex { $0.id == id }.map { $0 + 1 } ?? customEQs.count
        customEQs.insert(copy, at: index)
    }

    /// Deletes a curve; undoable for a while. Its slot on the buds is freed (flat curve) only when that time is up.
    /// If it was playing, the buds go back to its factory tuning (a slot reports none), else the preset they report.
    /// `undoable: false` (making room for a new EQ, confirmed in its own sheet): gone at once, as undo would bring
    /// the list over the limit again.
    func deleteCustom(_ id: UUID, undoable: Bool = true) {
        draftEQs.remove(id)
        guard let index = customEQs.firstIndex(where: { $0.id == id }) else { return }
        let eq = customEQs[index]
        let playing = eqChoice == .custom(id)
        let slot = canUseSlots ? savedSlot(eq) : nil
        customEQs.remove(at: index)
        if playing { leaveDeleted(eq) }
        let profile = currentProfileID
        let commit: @MainActor () -> Void = { [weak self] in
            guard let self, let slot, self.currentProfileID == profile, self.canUseSlots,
                  // still holding the deleted EQ's curve (not replaced meanwhile)
                  let now = self.slots.first(where: { $0.index == slot.index }),
                  now.content == slot.content, now.coef == slot.coef,
                  self.slotOwner(slot) == nil else { return }
            self.freeSlot(slot.index)
        }
        guard undoable else { return whenIdle { _ in commit() } }
        offerUndo(String(localized: "“\(eq.name)” deleted"), undo: { [weak self] in
            guard let self, !self.customEQs.contains(where: { $0.id == id }) else { return }
            self.customEQs.insert(eq, at: min(index, self.customEQs.count))
            // Not under the switch to the factory tuning that deleting started: it would be ignored.
            if playing { self.whenIdle { $0.applyCustom(id) } }
        }, commit: commit)
    }

    /// The EQ that plays was deleted: its factory tuning plays instead.
    private func leaveDeleted(_ eq: CustomEQ) {
        if canWrite { setEQ(eq.base ?? session.eqPreset ?? .slEQ) }
        // Not connected (the live curve was RAM only), or the earbuds are busy with something else.
        if pendingEQ == nil, activeCustomID == eq.id { activeCustomID = nil }
    }

    /// Runs `action` once no preset switch or slot write is on its way (at once when there is none).
    private func whenIdle(_ action: @escaping @MainActor (AppModel) -> Void) {
        guard pendingEQ != nil || pendingSlot != nil else { return action(self) }
        Task {
            for _ in 0..<200 where pendingEQ != nil || pendingSlot != nil { try? await Task.sleep(for: .milliseconds(100)) }
            action(self)
        }
    }

    /// Writes a flat curve: the slot counts as free again (the buds cannot delete a slot).
    private func freeSlot(_ index: Int) {
        guard canWrite, pendingSlot == nil else { return }
        pendingSlot = index
        Task {
            defer { pendingSlot = nil }
            do {
                await sendLoop?.value
                try await sessionResetSlot(index)
                // Writing switches to the slot and back, which drops a live curve (own EQ, compensated preset):
                // send what should play again.
                pendingSlot = nil
                resendLiveCurve()
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    private func connected() {
        if playback == nil { playback = PlaybackWatcher { [weak self] in self?.audioStarted() } }
        // Only earbuds with a profile get their EQ: new ones wait for "Add", and nothing goes out while another
        // profile is shown.
        guard resolveProfile() else { return }
        startProfileSession()
    }

    /// What connecting does once the earbuds' profile is shown: factory tunings, the active EQ, slots, tuning.
    func startProfileSession() {
        guard isReady else { return }
        readingsProfile = currentProfileID
        lastLiveEQ = modelHasLiveEQ
        startupReads += 1
        Task {
            defer { startupReads -= 1 }
            // First on the old layout: its settings count saved slots as presets until the slots are known.
            if usesOldLayoutSlots { _ = try? await session.readOldLayoutSlots() }
            await readMusicLimit()
            await readStockCurves()
            if hearingSuspended || preview != nil {
                resendLiveCurve()  // reconnected during a test or comparison: that goes on, not the own EQ
            } else if keepActiveCustom(), let id = activeCustomID, let eq = customEQ(id) {
                send(eq)
            }
            await readSlots()
            // Personal Tuning over a preset, or a slot that is outdated (then its EQ plays live).
            if activeCustomID == nil, preview == nil { applyHearing() }
            await session.readTransparencyGain()
            failedRestores = 0
            keepTransparencyLevel()
            rememberCapabilities()
        }
    }

    // MARK: Slots on the buds
    //
    // Own EQs live in the app; the four slots on the buds are copies that play without the app and survive a restart.
    // A new EQ is asked about once ("write to the buds?"), later the buds icon in its row writes or updates it.
    // Curves other apps stored are not listed; they only come up when a slot has to be replaced.

    enum BudsState: Equatable {
        /// Slots not read (not connected, or a chip whose layout is unknown).
        case unknown
        case appOnly
        case saved(Int)
        /// On the buds, but edited since.
        case outdated(Int)
        case saving
    }

    /// All four slots are taken: the user picks which one to replace.
    struct SlotChoice: Identifiable {
        let id = UUID()
        let eqID: UUID
    }

    var slotChoice: SlotChoice?
    private(set) var pendingSlot: Int? {
        didSet {
            guard pendingSlot == nil, resendAfterSlot else { return }
            resendAfterSlot = false
            resendLiveCurve()
        }
    }
    /// A live curve was held back because a slot was being written.
    @ObservationIgnored private var resendAfterSlot = false
    /// The user chose or edited an EQ since the slot write began: that one plays afterwards, not the slot.
    @ObservationIgnored private var pickedDuringSlot = false

    /// A slot was selected: it plays, unless the user chose something else meanwhile.
    private func slotPlays() {
        if pickedDuringSlot, activeCustomID != nil { liveOverSelection = session.eqSelection } else { activeCustomID = nil }
    }
    @ObservationIgnored private var savingEQ: UUID?

    /// The four custom slots, empty until read (AB157x by curve, the old layout by the coefficients).
    var slots: [CustomSlot] { isReady ? session.customSlots ?? [] : [] }

    /// The old-layout slot path (Max V3 TB): live EQ unlocked, but neither a verified AB157x chip nor the full Flycc
    /// layout. Slots live under `0xF27C+i`, hold no band data, and are written to both cups. Mirrors RaceKit's
    /// `checkOldLayoutSlotsWritable`.
    var usesOldLayoutSlots: Bool {
        isReady && !session.isBES && session.allowsCustomEQ && session.chip?.isVerified != true && session.settings?.hasFullFlyccLayout != true
    }

    var canUseSlots: Bool {
        canWrite && (session.chip?.isVerified == true || usesOldLayoutSlots) && !slots.isEmpty && pendingSlot == nil
            && !hearingSuspended
    }

    /// The slot the buds play from (selected and not overridden by a live curve).
    var activeSlot: CustomSlot? {
        guard isReady, session.customEQ == nil, let sel = session.eqSelection else { return nil }
        return slots.first { $0.selection == sel }
    }

    /// The app's EQ whose curve is on this slot: the one FlyEQ saved there, or, for an EQ without factory base,
    /// identical values (a curve another app wrote with exactly these bands counts as this EQ too).
    func slotOwner(_ slot: CustomSlot) -> CustomEQ? {
        if let coef = slot.coef { return customEQs.first { $0.slotCoef == Data(coef) } }
        guard case .bands(let bands) = slot.content else { return nil }
        return customEQs.first { $0.slotBands == bands }
            ?? customEQs.first { $0.base == nil && PEQSlots.decodeUI(PEQSlots.uiData($0.bands)) == bands }
    }

    func savedSlot(_ eq: CustomEQ) -> CustomSlot? {
        slots.first { slotOwner($0)?.id == eq.id }
    }

    func budsState(_ eq: CustomEQ) -> BudsState {
        if savingEQ == eq.id { return .saving }
        let layoutKnown = session.chip?.isVerified == true || usesOldLayoutSlots
        guard isReady, layoutKnown, session.customSlots != nil else { return .unknown }
        guard let slot = savedSlot(eq) else { return .appOnly }
        // Also outdated when the hearing compensation or the headroom changed since the slot was written (baked in).
        let current = (slot.coef == nil && eq.slotBands == nil)
            || (eq.slotSource == eq.bands && eq.slotBase == eq.base && (eq.slotHearing ?? []) == hearingBands
                && !slotLevelChanged(eq))
        return current ? .saved(slot.index) : .outdated(slot.index)
    }

    /// Own EQs in the "On the buds" block (at most four), and the rest ("Only in the app", for trying out).
    /// Without a connection the last known state is used.
    var budsEQs: [CustomEQ] { customEQs.filter(isOnBuds) }
    var appOnlyEQs: [CustomEQ] { customEQs.filter { !isOnBuds($0) } }

    func isOnBuds(_ eq: CustomEQ) -> Bool {
        switch budsState(eq) {
        case .saved, .outdated: true
        case .unknown, .saving: eq.slotBands != nil || eq.slotCoef != nil
        case .appOnly: false
        }
    }

    /// All four slots hold something: writing one more swaps it with one already there.
    var slotsFull: Bool { !slots.isEmpty && !slots.contains { $0.content.isFree } }

    func readSlots() async {
        if usesOldLayoutSlots {
            for _ in 0..<2 where session.customSlots == nil { _ = try? await session.readOldLayoutSlots() }
            await matchSlotsByCoef()
            return
        }
        guard session.chip?.isVerified == true else { return }
        for _ in 0..<2 where session.customSlots == nil { _ = try? await session.readSlots() }
        await matchSlotsByCurve()
    }

    /// `matchSlotsByCurve` for the old layout: compares the stored coefficients instead of the bands.
    private func matchSlotsByCoef() async {
        let hearing = hearingBands
        // Also the limits before and after the bass fix: another device may have saved the slot on the other side of it.
        let limits: [Double?] = musicLimit.map { now in [nil, now] + [-5, 0].filter { $0 != now } } ?? [nil]
        let variants = (hearing.isEmpty ? [[]] : [[], hearing]).flatMap { extra in limits.map { (extra, $0) } }
        for eq in customEQs where savedSlot(eq) == nil {
            let open = slots.filter { $0.coef != nil && slotOwner($0) == nil }.compactMap(\.coef)
            if open.isEmpty { return }
            let curve = eq.base.flatMap { stockCurves[$0] }
            if eq.base != nil && curve == nil { continue }
            for (extra, limit) in variants {
                let coef = await Task.detached(priority: .utility) {
                    let (bands, master) = Self.curveToSend(eq, base: curve, extra: extra, limit: limit)
                    return try? OldLayoutSlots.coefficientData(bands, masterGain: master)
                }.value
                guard let coef, open.contains(coef), let i = customEQs.firstIndex(where: { $0.id == eq.id }) else { continue }
                customEQs[i].slotCoef = Data(coef)
                customEQs[i].slotSource = eq.bands
                customEQs[i].slotBase = eq.base
                customEQs[i].slotHearing = extra.isEmpty ? nil : extra
                customEQs[i].slotLimit = limit
                break
            }
        }
    }

    /// Recognises slots that hold an EQ of this app that FlyEQ saved on another device (or before a reinstall):
    /// the curve on the buds is recomputed from the EQ and the factory tuning, the same way it was saved. Nothing is
    /// written; a match only marks the EQ as "on the buds".
    func matchSlotsByCurve() async {
        if usesOldLayoutSlots { return await matchSlotsByCoef() }
        let open = slots.compactMap { slot -> [PEQBand]? in
            guard slotOwner(slot) == nil, case .bands(let b) = slot.content else { return nil }
            return b
        }
        guard !open.isEmpty else { return }
        // Saved with or without the hearing compensation baked in (it goes along while it is on).
        let hearing = hearingBands
        let variants: [[PEQBand]] = hearing.isEmpty ? [[]] : [[], hearing]
        // Also EQs whose recorded slot was overwritten since (by another device) and EQs without factory base.
        for eq in customEQs where savedSlot(eq) == nil {
            let curve = eq.base.flatMap { stockCurves[$0] }
            if eq.base != nil && curve == nil { continue }
            for extra in variants {
                let stored = await Task.detached(priority: .utility) {
                    PEQSlots.decodeUI(PEQSlots.uiData(Self.curveToSend(eq, base: curve, extra: extra).bands))
                }.value
                guard let stored, open.contains(stored), slots.allSatisfy({ slotOwner($0) == nil || $0.content != .bands(stored) }),
                      customEQ(eq.id).map({ savedSlot($0) == nil }) == true,
                      let i = customEQs.firstIndex(where: { $0.id == eq.id }) else { continue }
                customEQs[i].slotBands = stored
                customEQs[i].slotSource = eq.bands
                customEQs[i].slotBase = eq.base
                customEQs[i].slotHearing = extra.isEmpty ? nil : extra
                break
            }
        }
    }

    /// Taken slots that hold no EQ of this app: saved by another device (each device keeps its own EQ list), before
    /// a reinstall, or by another app. Listed so they can be played and taken into the app.
    var unknownSlots: [CustomSlot] { slots.filter { !$0.content.isFree && slotOwner($0) == nil } }

    /// Plays a slot as stored on the buds (the approved slot selection).
    func playSlot(_ index: Int) { selectSlot(index) }

    /// Takes the curve of an unknown slot into the app as an own EQ, without a factory base (the stored curve already
    /// contains it). While the hearing compensation is on, this device's compensation is taken out again: what is
    /// left is the EQ as if the compensation did not exist, as shared presets are (it never travels with them), and
    /// it is not added twice when the EQ plays. The slot then counts as this EQ with the compensation baked in.
    @discardableResult
    func adoptSlot(_ slot: CustomSlot) -> UUID? {
        guard case .bands(let stored) = slot.content, canAddEQ else { return nil }
        var n = 1
        let name = { (n: Int) in String(localized: "EQ from the Earbuds \(n)") }
        while customEQs.contains(where: { $0.name == name(n) }) { n += 1 }
        let hearing = hearingBands
        let bands = hearing.isEmpty ? stored : Self.withoutHearing(stored, hearing: hearing)
        var eq = CustomEQ(name: name(n), bands: bands, mode: .parametric, base: nil)
        eq.slotBands = stored
        eq.slotSource = bands
        eq.slotBase = nil
        eq.slotHearing = hearing.isEmpty ? nil : hearing
        customEQs.append(eq)
        return eq.id
    }

    /// `stored` minus the hearing compensation, fitted back into the bands the buds take. A peaking filter with the
    /// negated gain undoes one with the same frequency and Q, so the target is exact; only the fit approximates.
    nonisolated static func withoutHearing(_ stored: [PEQBand], hearing: [PEQBand]) -> [PEQBand] {
        let inverse = hearing.map { PEQBand(frequency: $0.frequency, gain: -$0.gain, q: $0.q) }
        let target = PEQFit.targetDB(base: nil, user: stored + inverse)
        return PEQFit.fit(target: target, bands: AirohaPEQ.maxBands, start: stored, iterations: 120).map(\.clamped)
    }

    /// The buds icon or "write to the buds": its own slot, else a free one, else the user picks one to replace.
    func writeToBuds(_ id: UUID) {
        guard let eq = customEQ(id), canUseSlots else { return }
        if let own = savedSlot(eq) { return saveToSlot(id, own.index) }
        if let free = slots.first(where: { $0.content.isFree }) { return saveToSlot(id, free.index) }
        slotChoice = SlotChoice(eqID: id)
    }

    /// For the replace dialog: what a slot holds now.
    func slotDescription(_ slot: CustomSlot) -> String {
        let n = slot.index + 1
        if let owner = slotOwner(slot) { return String(localized: "Swap with “\(owner.name)”") }
        return String(localized: "Replace Slot \(n) (EQ from Another App)")
    }

    /// Stores the curve the app also sends live (factory base + own bands, fitted) on the buds and activates it.
    func saveToSlot(_ id: UUID, _ index: Int) {
        guard canWrite, let eq = customEQ(id), pendingSlot == nil, pendingEQ == nil, !hearingSuspended else { return }
        let replaced = slots.first { $0.index == index }.flatMap(slotOwner).flatMap { $0.id == id ? nil : $0 }
        pendingSlot = index
        pickedDuringSlot = false
        savingEQ = id
        Task {
            defer { pendingSlot = nil; savingEQ = nil }
            do {
                queuedCurve = nil
                await sendLoop?.value
                try await storeInSlot(eq, index, select: true)
                slotPlays()
                errorMessage = nil
                if let replaced {
                    offerUndo(String(localized: "“\(replaced.name)” replaced on the earbuds")) { [weak self] in
                        self?.whenIdle { $0.saveToSlot(replaced.id, index) }
                    }
                }
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    /// Writes `eq` to slot `index` as it sounds now (factory base, own bands and, while it is on, the hearing
    /// compensation baked in, so the slot plays it without the app) and records what the slot holds.
    private func storeInSlot(_ eq: CustomEQ, _ index: Int, select: Bool) async throws {
        // Never without the factory tuning it builds on: the slot would hold something else than what is shown. (A base
        // these earbuds do not have plays as the own curve alone, live as well.)
        if let preset = eq.base, stockCurves[preset] == nil, availablePresets.contains(preset) {
            stockCurves[preset] = try await session.readStockCurve(preset)
        }
        let base = eq.base.flatMap { stockCurves[$0] }
        let hearing = hearingBands
        let limit = headroomLimit
        let (fitted, master) = await Task.detached(priority: .userInitiated) {
            Self.curveToSend(eq, base: base, extra: hearing, limit: limit)
        }.value
        if usesOldLayoutSlots {
            // This layout keeps only coefficients: remember those to recognise the slot.
            try await session.saveOldLayoutSlot(index, bands: fitted, masterGain: master, select: select)
            let coef = session.customSlots?.first { $0.index == index }?.coef.map { Data($0) }
            for i in customEQs.indices where customEQs[i].slotCoef == coef && customEQs[i].id != eq.id {
                customEQs[i].slotCoef = nil
            }
            if let i = customEQs.firstIndex(where: { $0.id == eq.id }) {
                customEQs[i].slotCoef = coef
                customEQs[i].slotBands = nil
                customEQs[i].slotSource = eq.bands
                customEQs[i].slotBase = eq.base
                customEQs[i].slotHearing = hearing.isEmpty ? nil : hearing
                customEQs[i].slotLimit = limit
            }
            return
        }
        // Exactly what the buds will hold (two decimals), so the slot can be matched to this EQ later.
        guard let stored = PEQSlots.decodeUI(PEQSlots.uiData(fitted)) else { throw BudsError.rejected }
        try await session.saveSlot(index, bands: stored, masterGain: master, select: select)
        for i in customEQs.indices where customEQs[i].slotBands == stored && customEQs[i].id != eq.id {
            customEQs[i].slotBands = nil
        }
        if let i = customEQs.firstIndex(where: { $0.id == eq.id }) {
            customEQs[i].slotBands = stored
            customEQs[i].slotSource = eq.bands
            customEQs[i].slotBase = eq.base
            customEQs[i].slotHearing = hearing.isEmpty ? nil : hearing
        }
    }

    /// EQs on the buds that are outdated only because Personal Tuning (switched, strength, new test) or Clean Bass
    /// changed since they were written: the buds play them with the old tuning when FlyEQ is not connected.
    var slotsWithOldTuning: [(eq: CustomEQ, index: Int)] {
        guard canUseSlots else { return [] }
        return budsEQs.compactMap { eq in
            guard case .outdated(let index) = budsState(eq), eq.slotSource == eq.bands, eq.slotBase == eq.base else { return nil }
            return (eq, index)
        }
    }

    /// Writes those slots again with the tuning playing now (the same slot write as "Write to Earbuds"). What plays
    /// stays: a slot that was playing is selected again afterwards.
    func updateSlotsForTuning() {
        let todo = slotsWithOldTuning
        guard canWrite, let first = todo.first, pendingSlot == nil, pendingEQ == nil else { return }
        let playing: Int? = switch eqChoice {
        case .custom(let id): todo.first { $0.eq.id == id }?.index
        default: nil
        }
        pendingSlot = first.index
        pickedDuringSlot = false
        Task {
            defer { pendingSlot = nil; savingEQ = nil }
            do {
                queuedCurve = nil
                await sendLoop?.value
                for (eq, index) in todo {
                    pendingSlot = index
                    savingEQ = eq.id
                    try await storeInSlot(eq, index, select: false)
                }
                // Writing goes back to the selection the buds had, without the live curve: play on as before.
                if let playing {
                    try await sessionSelectSlot(playing)
                    slotPlays()
                } else if let id = activeCustomID, let eq = customEQ(id) {
                    send(eq)
                } else {
                    applyHearing()
                }
                errorMessage = nil
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    /// Selects a slot on the buds, through the keys of whichever layout is connected.
    private func sessionSelectSlot(_ index: Int) async throws {
        if usesOldLayoutSlots { try await session.selectOldLayoutSlot(index) } else { try await session.selectSlot(index) }
    }

    /// Frees a slot on the buds, through the keys of whichever layout is connected.
    private func sessionResetSlot(_ index: Int) async throws {
        if usesOldLayoutSlots { try await session.resetOldLayoutSlot(index) } else { try await session.resetSlot(index) }
    }

    /// Plays a slot (stored on the buds, stays after a restart).
    private func selectSlot(_ index: Int) {
        guard canWrite, pendingSlot == nil, pendingEQ == nil, !hearingSuspended else { return }
        pendingSlot = index
        pickedDuringSlot = false
        Task {
            defer { pendingSlot = nil }
            do {
                queuedCurve = nil
                await sendLoop?.value
                try await sessionSelectSlot(index)
                slotPlays()
                errorMessage = nil
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    /// Reads the factory tuning of every preset the app does not know yet (NVKEY `0xE410 + n`, read only).
    private func readStockCurves() async {
        // AB157x keys on verified chips, the old layout on chips whose live EQ is unlocked (e.g. the Max V3 TB).
        guard let chip = session.chip, session.allowsCustomEQ else { return }
        if session.isBES {
            // Their own EQ, already read and saved on this device.
            if let own = try? await session.readStockCurve(.slEQ), isReady { stockCurves = [.slEQ: own] }
            return
        }
        // The cached curves belong to one pair of buds: other buds (or new firmware) may be tuned differently.
        let owner = "\(chip.name) \(chip.firmware ?? "?")"
        if store.stockOwner != owner {
            stockCurves = [:]
            store.stockOwner = owner
        }
        // Read for the profile shown now; a switch meanwhile must not put these curves into another profile.
        let profile = currentProfileID
        for preset in availablePresets where stockCurves[preset] == nil {
            for _ in 0..<2 where stockCurves[preset] == nil {
                let curve = try? await session.readStockCurve(preset)
                guard currentProfileID == profile, isReady else { return }
                if let curve { stockCurves[preset] = curve }
            }
        }
    }

    /// What is actually sent: the factory tuning plus the user's curve, fitted into ≤ 10 bands, and the master
    /// gain that keeps it at the level of the factory tuning (unchanged custom EQ = same loudness as the preset).
    /// Without a base (or before its curve is known) the user's bands alone, levelled around 0 dB.
    /// `extra`: the hearing compensation, added on top (never stored in a slot).
    /// `trim`: extra master gain (≤ 0), so two A/B variants play equally loud.
    /// `limit`: the music limiter to stay below (Clean Bass); the master gain goes down as far as that needs.
    nonisolated private static func curveToSend(_ eq: CustomEQ, base: StockCurve?, extra: [PEQBand],
                                                trim: Double = 0, limit: Double? = nil) -> (bands: [PEQBand], master: Double) {
        let user = eq.bands + extra
        let bands: [PEQBand]
        if let base {
            bands = PEQFit.tuned(base: base, user: user)
        } else if (1...AirohaPEQ.maxBands).contains(user.count), user.allSatisfy(\.isPlainPeaking) {
            bands = user
        } else {
            // More than 10 bands, shelves or switched-off bands: the library takes only peaking bands, so the curve
            // is fitted (a switched-off band adds nothing to the target).
            bands = PEQFit.fit(target: PEQFit.targetDB(base: nil, user: user), bands: AirohaPEQ.maxBands)
        }
        let matched = PEQFit.levelMatchedMaster(bands, targetDB: PEQFit.targetDB(base: base, user: user))
        func inRange(_ gain: Double) -> Double {
            min(AirohaPEQ.masterRange.upperBound, max(AirohaPEQ.masterRange.lowerBound, gain))
        }
        let master = inRange(matched + min(0, trim))
        guard let limit else { return (bands, master) }
        return (bands, inRange(master + MusicHeadroom.trim(bands: bands, masterGain: master, limitDB: limit)))
    }

    /// Audio started playing. The buds refuse a live curve while nothing plays and load their stored EQ when the
    /// stream starts, so whatever should play live (own EQ, compensated preset, outdated slot) is sent again, a
    /// moment after the start (a preset switch right at the stream start hung the firmware; this waits it out).
    func audioStarted() {
        guard !session.isBES else { return }  // they keep their EQ
        resendTask?.cancel()
        resendTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            // Another device may have chosen an EQ since: read what the buds play before sending ours over it.
            if self.activeCustomID != nil { _ = try? await self.session.readSettings() }
            guard !Task.isCancelled else { return }
            self.resendLiveCurve()
        }
    }

    /// Sends the live curve that should play now again; nothing when a preset or a current slot plays as stored.
    private func resendLiveCurve() {
        guard canWrite, !session.isBES, pendingEQ == nil, pendingSlot == nil else { return }
        if hearingSuspended {
            if let hearingTestPreset { playForHearingTest(hearingTestPreset) }
        } else if let preview {
            send(preview)
        } else if keepActiveCustom(), let id = activeCustomID, let eq = customEQ(id) {
            send(eq)
        } else if let slot = activeSlot {
            if let owner = slotOwner(slot), budsState(owner) != .saved(slot.index) { applyCustom(owner.id) }
        } else if let preset = session.eqPreset {
            sendCompensatedPreset(preset)
        }
    }

    /// Sends the newest curve; while one is in flight only the latest waiting curve is kept.
    private func send(_ eq: CustomEQ) { send((eq, 0, true)) }

    private func send(_ curve: LiveCurve) {
        // re-sent by connected(); chips whose EQ format is unknown (Max V3 TB) get presets only, like read-only ones.
        guard canWrite, session.allowsCustomEQ else { return }
        // Not between the steps of a slot write: sent right after it (`resendLiveCurve`).
        guard pendingSlot == nil else { resendAfterSlot = true; return }
        queuedCurve = curve
        guard sendLoop == nil else { return }
        isSendingCustom = true
        sendLoop = Task {
            while let (next, trim, ownHeadroom) = queuedCurve {
                queuedCurve = nil
                if session.isBES {
                    // The earbuds store every EQ, so only the one a slider rests on goes out.
                    try? await Task.sleep(for: .milliseconds(350))
                    if queuedCurve == nil { await sendBES(next) }
                    continue
                }
                let base = next.base.flatMap { stockCurves[$0] }
                if next.base != nil, base == nil {
                    errorMessage = session.allowsCustomEQ
                        ? String(localized: "The factory tuning has not been read yet. Only your curve is sent.")
                        : String(localized: "The factory tunings of these earbuds are unknown. Only your curve is sent (like “Flat”).")
                }
                let extra = hearingBands
                let limit = ownHeadroom ? headroomLimit : nil
                let (bands, master) = await Task.detached(priority: .userInitiated) {
                    Self.curveToSend(next, base: base, extra: extra, trim: trim, limit: limit)
                }.value
                do {
                    do {
                        try await session.setCustomEQ(bands, masterGain: master)
                    } catch BudsError.timeout {
                        // One retry: a single missed answer should not show an error.
                        try await Task.sleep(for: .milliseconds(400))
                        try await session.setCustomEQ(bands, masterGain: master)
                    }
                    if base != nil || next.base == nil { errorMessage = nil }
                } catch BudsError.rejected {
                    // Refused while no audio streams to the buds (their sound processor is idle): not an error,
                    // `audioStarted()` sends it again once something plays.
                } catch {
                    errorMessage = Self.message(for: error)
                }
            }
            isSendingCustom = false
            sendLoop = nil
        }
    }

    private func sendBES(_ eq: CustomEQ) async {
        do {
            try await session.setBESEQ((eq.bands + hearingBands).filter(\.enabled), flat: eq.base == nil)
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    /// While the UI is on screen the battery and case lid are read every few seconds (read-only), so opening or
    /// closing the lid shows up right away. The buds announce lid changes only now and then.
    func setVisible(_ visible: Bool) {
        livePoll?.cancel()
        livePoll = nil
        guard visible else { return }
        livePoll = Task { [weak self] in
            while !Task.isCancelled {
                // Not for buds that never answered the Flycc channel: the requests would only fill the log.
                if let self, self.isReady, !self.isUnsupported { try? await self.session.readBattery() }
                #if os(iOS)
                self?.playback?.check()  // another app's audio may have started meanwhile
                #endif
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    @ObservationIgnored private var livePoll: Task<Void, Never>?

    /// Re-reads battery and settings; without a connection it starts a new connection attempt instead.
    func refresh() {
        Task { await refreshNow() }
    }

    func refreshNow() async {
        guard isReady else {
            errorMessage = nil
            link?.reconnect()
            return
        }
        do {
            try await session.refresh()
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    static func message(for error: Error) -> String {
        switch error as? BudsError {
        case .notConnected: String(localized: "Not connected.")
        case .timeout: String(localized: "The earbuds are not responding. Is the Flycc app still open?")
        case .rejected: String(localized: "The earbuds rejected the command.")
        case .verificationFailed(let what): String(localized: "\(L(what)). Please try again.")
        case .blocked(let reason): String(localized: "Blocked: \(reason)")
        case .unverifiedChip(let chip): String(localized: "Read only: the chip \(chip) has not been tested yet, so FlyEQ sends nothing.")
        case nil:
            if case .invalid(let why)? = error as? PEQError { String(localized: "Invalid EQ: \(why)") }
            else if case .libraryRefused? = error as? PEQError { String(localized: "This EQ curve cannot be calculated.") }
            else { error.localizedDescription }
        }
    }
}

struct IncomingLibrary: Identifiable {
    let id = UUID()
    let library: PresetLibrary
    /// Not opened from "Transfer to another device" (preset import, a QR code someone shared): warn first.
    let warn: Bool
    /// EQs already in the app (skipped).
    let existing: Int
    /// The other device's Personal Tuning, when it can come along (own transfer, differs from the one here).
    var tuning: PresetLibrary.Tuning? = nil
    /// This device has a Personal Tuning of its own, which taking the other one replaces.
    var replacesTuning = false
    var count: Int { library.presets.count }
}

struct IncomingPreset: Identifiable {
    let id = UUID()
    let preset: SharedPreset
    /// What an EQ text import left out or changed, shown in the preview.
    var note: String?
}
