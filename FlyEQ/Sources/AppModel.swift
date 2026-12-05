import Foundation
import Observation
import RaceKit

/// Owns the Bluetooth link and the session; UI actions go through here.
@MainActor
@Observable
final class AppModel {
    let session: BudsSession
    private let transport: RaceTransport
    private let link: CoreBluetoothLink?

    private(set) var linkState: CoreBluetoothLink.State = .idle
    private(set) var pendingNoise: NoiseControl?
    private(set) var pendingEQ: EQPreset?
    private(set) var pendingOption: BudsOption?
    var errorMessage: String?

    // Custom EQ
    private let store = CustomEQStore()
    var customEQs: [CustomEQ] { didSet { store.save(customEQs) } }
    /// The user's choice: a custom curve (nil = Flycc preset). Re-sent on every connect (the buds keep it in RAM only).
    private(set) var activeCustomID: UUID? { didSet { store.activeID = activeCustomID } }
    private(set) var isSendingCustom = false
    @ObservationIgnored private var queuedCurve: CustomEQ?
    /// Factory tuning per preset, read from the buds (NVKEY, read only) and cached.
    private(set) var stockCurves: [EQPreset: StockCurve] { didSet { store.saveStock(stockCurves) } }
    @ObservationIgnored private var lastFit: [PEQBand]?
    @ObservationIgnored private var sendLoop: Task<Void, Never>?

    init() {
        let list = store.load()
        customEQs = list
        activeCustomID = store.activeID.flatMap { id in list.contains { $0.id == id } ? id : nil }
        stockCurves = store.loadStock()
        #if DEBUG
        if DemoBuds.isRequested {
            let demo = DemoBuds()
            transport = demo
            link = nil
            session = BudsSession(transport: demo)
            session.onConnected = { [weak self] in self?.connected() }
            return
        }
        #endif
        let link = CoreBluetoothLink(restoreIdentifier: "io.github.janhurn9400.FlyEQ.central")
        self.link = link
        transport = link
        session = BudsSession(transport: link)
        session.onConnected = { [weak self] in self?.connected() }
        link.onStateChange = { [weak self] in self?.linkChanged($0) }
    }

    /// Still no RACE buds some seconds after the search began: the UI offers the report for unknown earbuds.
    private(set) var searchingLong = false
    @ObservationIgnored private var searchTimer: Task<Void, Never>?

    private func linkChanged(_ state: CoreBluetoothLink.State) {
        linkState = state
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

    /// No RACE earbuds found for a while: offer "Unknown earbuds: create report".
    var offersUnknownReport: Bool { searchingLong && !isReady }

    func start() {
        if let link {
            link.start()
        } else {
            linkState = .ready("Demo-Buds")
            transport.onReady?()
        }
    }

    var isReady: Bool { session.isReady && transport.isReady }

    /// Connected, and the chip is verified or speaks the Flycc channel (experimental). Everything else is read only.
    var canWrite: Bool { isReady && session.writeAccess != .readOnly }

    /// Explains the read-only mode for buds whose chip could not be matched.
    var readOnlyNotice: String? {
        guard isReady else { return nil }
        if session.chipUnknown {
            return String(localized: "Der Chip dieser Earbuds ließ sich nicht lesen. FlyEQ zeigt nur an und sendet keine Einstellungen.")
        }
        if let chip = session.chip, session.writeAccess == .readOnly {
            return String(localized: "Diese Earbuds (\(chip.shortName)) antworten nicht wie Flycc-Earbuds. FlyEQ zeigt nur an und sendet keine Einstellungen. Ein Diagnose-Export hilft, sie freizuschalten.")
        }
        return nil
    }

    /// Connected, read only, and the Flycc channel gave neither battery nor settings: the controls would all be
    /// empty, so the UI shows only the chip and the way to a diagnostics export.
    var isUnsupported: Bool {
        isReady && session.writeAccess == .readOnly && session.battery == nil && session.settings == nil
            && (session.chip != nil || session.chipUnknown)
    }

    /// Shown for other chips that speak the Flycc channel: writes are allowed and read back.
    var experimentalNotice: String? {
        guard isReady, session.writeAccess == .experimental, let chip = session.chip else { return nil }
        return String(localized: "Experimentell: \(chip.shortName) ist nicht getestet. Jede Änderung wird zurückgelesen; nicht unterstützte Funktionen meldet FlyEQ als nicht übernommen.")
    }

    /// Preset name: the Flycc table for the tested AB157x buds, neutral numbers for other chips
    /// (Flycc picks one of several name tables per product, see docs/protocol.md).
    func presetName(_ preset: EQPreset) -> String {
        session.chip?.isVerified == true ? preset.displayName : String(localized: "Preset \(Int(preset.rawValue) + 1)")
    }

    /// Diagnostic report (read only) as a JSON document for export.
    func makeDiagnostics(functionTest: FunctionTestReport? = nil) async -> DiagnosticsDocument? {
        guard isReady else { return nil }
        var report = await session.collectDiagnostics()
        report.functionTest = functionTest
        if !CloneModels.candidates(chipName: session.chip?.name).isEmpty {
            report.model = ModelPicker.report(key: CloneModels.key(chipName: session.chip?.name))
        }
        guard let data = try? report.jsonData() else { return nil }
        return DiagnosticsDocument(data: data, fileName: report.fileName)
    }

    var deviceName: String {
        switch linkState {
        case .connecting(let n), .ready(let n): n
        default: "Earbuds"
        }
    }

    var statusText: String {
        switch linkState {
        case .idle: String(localized: "Startet …")
        case .bluetoothOff: String(localized: "Bluetooth ist aus")
        case .unauthorized: String(localized: "Keine Bluetooth-Berechtigung")
        case .unsupported: String(localized: "Bluetooth wird nicht unterstützt")
        case .searching: String(localized: "Suche Earbuds …")
        case .connecting: String(localized: "Verbinde …")
        case .ready: session.chip.map { String(localized: "Verbunden · \($0.shortName)") } ?? String(localized: "Verbunden")
        case .disconnected: String(localized: "Getrennt, verbinde neu …")
        }
    }

    /// Shown under the status when not connected.
    var hint: String? {
        switch linkState {
        case .unauthorized:
            String(localized: "Erlaube FlyEQ den Bluetooth-Zugriff in den Systemeinstellungen unter Datenschutz & Sicherheit.")
        case .searching, .disconnected:
            String(localized: "Earbuds aus dem Case nehmen und mit diesem Gerät verbinden. Die Flycc-App darf nicht gleichzeitig offen sein.")
        default:
            nil
        }
    }

    func setNoise(_ value: NoiseControl) {
        guard pendingNoise == nil, value != session.noiseControl else { return }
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

    /// A further setting can be changed: buds writable and the command approved (tested with the CLI).
    func optionWritable(_ option: BudsOption) -> Bool { canWrite && OutgoingGuard.isApproved(option) }

    /// Further settings that are shown but cannot be changed yet.
    var unapprovedOptions: [BudsOption] { BudsOption.allCases.filter { !OutgoingGuard.isApproved($0) } }

    func setOption(_ option: BudsOption, _ value: UInt8) {
        guard pendingOption == nil, session.settings?.value(option) != value else { return }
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

    func setEQ(_ value: EQPreset) {
        guard pendingEQ == nil, value != session.eqPreset || activeCustomID != nil || activeSlot != nil else { return }
        pendingEQ = value
        Task {
            defer { pendingEQ = nil }
            do {
                // A custom curve still on its way would land after the preset and override it: drop the queued one
                // and let the one in flight finish first.
                queuedCurve = nil
                await sendLoop?.value
                try await session.setEQPreset(value)
                activeCustomID = nil
                errorMessage = nil
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    // MARK: - Custom EQ

    enum EQChoice: Hashable {
        case preset(EQPreset)
        case custom(UUID)
        /// A custom slot on the buds that no EQ in the app matches (saved by another app).
        case slot(Int)
    }

    /// What the EQ list shows as selected.
    var eqChoice: EQChoice? {
        if let p = pendingEQ { return .preset(p) }
        if let id = activeCustomID { return .custom(id) }
        if let slot = activeSlot { return slotOwner(slot).map { .custom($0.id) } ?? .slot(slot.index) }
        return session.eqPreset.map(EQChoice.preset)
    }

    func customEQ(_ id: UUID) -> CustomEQ? { customEQs.first { $0.id == id } }

    /// Makes a custom curve the active EQ and sends it.
    func applyCustom(_ id: UUID) {
        guard let eq = customEQ(id), pendingEQ == nil else { return }
        if case .saved(let slot) = budsState(eq), canUseSlots {
            selectSlot(slot)  // stored on the buds: just switch there, nothing is written
            return
        }
        activeCustomID = id
        send(eq)
    }

    /// Stores an edited curve; sends it right away when it is the active one (coalesced while dragging).
    func updateCustom(_ eq: CustomEQ) {
        let clean = eq.sanitized
        guard let i = customEQs.firstIndex(where: { $0.id == clean.id }) else { return }
        customEQs[i] = clean
        // Also when it plays from its slot: edits are heard live (the slot is updated with the buds icon).
        if activeCustomID == clean.id || (activeCustomID == nil && eqChoice == .custom(clean.id)) {
            activeCustomID = clean.id
            send(clean)
        }
    }

    @discardableResult
    func newCustom() -> UUID {
        var n = customEQs.count + 1
        while customEQs.contains(where: { $0.name == String(localized: "Mein EQ \(n)") }) { n += 1 }
        // Same starting point as what plays now: the active custom EQ's base, else the preset the buds report.
        let base = activeCustomID.flatMap { customEQ($0)?.base } ?? session.eqPreset ?? .slEQ
        var eq = CustomEQ.new(named: String(localized: "Mein EQ \(n)"), base: base)
        customEQs.append(eq)
        return eq.id
    }

    /// Name or theme only: stored, not re-sent (the curve is unchanged).
    func renameCustom(_ id: UUID, to name: String) {
        guard let i = customEQs.firstIndex(where: { $0.id == id }) else { return }
        customEQs[i].name = name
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

    static let undoSeconds = 30.0
    private(set) var undoOffer: UndoOffer?

    func offerUndo(_ title: String, undo: @escaping @MainActor () -> Void, commit: (@MainActor () -> Void)? = nil) {
        undoOffer?.commit?()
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
        offer.undo()
    }

    func dismissUndo() {
        guard let offer = undoOffer else { return }
        undoOffer = nil
        offer.commit?()
    }

    // MARK: Shared presets

    /// A preset received by link, QR code or file, waiting for confirmation (`ImportView`).
    var incomingPreset: IncomingPreset?

    /// A collection of EQs from another device (`.flyeqlib` or `flyeq://library`), waiting for confirmation.
    var incomingLibrary: IncomingLibrary?

    /// `flyeq://preset?d=…`, a `.flyeq` file, or a whole collection (`flyeq://library?d=…`, `.flyeqlib`).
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
                incomingPreset = IncomingPreset(preset: try SharedPreset(fileData: data))
            } else if PresetLibrary.isLibraryLink(url) {
                receive(try PresetLibrary(link: url), transfer: transfer)
            } else {
                if transfer { throw .notAPreset }
                incomingPreset = IncomingPreset(preset: try SharedPreset(link: url))
            }
        } catch {
            errorMessage = transfer && error == .notAPreset
                ? String(localized: "Das ist keine FlyEQ-Übertragung. Einzelne Presets importierst du unter Equalizer › Preset importieren.")
                : SharedPreset.message(for: error)
        }
    }

    private func receive(_ library: PresetLibrary, transfer: Bool) {
        let existing = library.presets.filter(hasEQ).count
        incomingLibrary = IncomingLibrary(library: library, warn: !transfer, existing: existing)
    }

    /// All own EQs for another device; nil without any.
    var libraryForTransfer: PresetLibrary? {
        customEQs.isEmpty ? nil : PresetLibrary(presets: customEQs.prefix(PresetLibrary.maxCount).map { $0.shared(author: nil) })
    }

    /// An EQ with this name and curve is already in the app.
    private func hasEQ(_ preset: SharedPreset) -> Bool {
        let eq = CustomEQ(preset)
        return customEQs.contains { $0.name == eq.name && $0.bands == eq.bands && $0.base == eq.base && $0.mode == eq.mode }
    }

    /// Adds the EQs that are not in the app yet. Nothing is written to the buds: EQs already there are recognised.
    func importLibrary(_ library: PresetLibrary) {
        incomingLibrary = nil
        var added: [UUID] = []
        for preset in library.presets where !hasEQ(preset) && customEQs.count < 30 {
            var eq = CustomEQ(preset)
            var name = eq.name, n = 2
            while customEQs.contains(where: { $0.name == name }) { name = "\(eq.name) \(n)"; n += 1 }
            eq.name = name
            customEQs.append(eq)
            added.append(eq.id)
        }
        guard !added.isEmpty else { return }
        Task { await matchSlotsByCurve() }
        offerUndo(String(localized: "\(added.count) EQs übernommen")) { [weak self] in
            guard let self else { return }
            if let active = self.activeCustomID, added.contains(active) { self.activeCustomID = nil }
            self.customEQs.removeAll { added.contains($0.id) }
        }
    }

    /// Stores a confirmed preset as a new custom EQ (name made unique).
    @discardableResult
    func importPreset(_ preset: SharedPreset) -> UUID {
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
        guard let eq = customEQ(id) else { return }
        var copy = CustomEQ(name: String(localized: "\(eq.name) Kopie"), bands: eq.bands, mode: eq.mode, tone: eq.tone, base: eq.base)
        copy.theme = eq.theme
        customEQs.append(copy)
    }

    /// Deletes a curve; undoable for a while. Its slot on the buds is freed (flat curve) only when that time is up.
    /// If it was playing, the buds go back to the preset they report.
    func deleteCustom(_ id: UUID) {
        guard let index = customEQs.firstIndex(where: { $0.id == id }) else { return }
        let eq = customEQs[index]
        let playing = eqChoice == .custom(id)
        let slot = canUseSlots ? savedSlot(eq) : nil
        customEQs.remove(at: index)
        if playing, canWrite {
            setEQ(session.eqPreset ?? .slEQ)
        } else if activeCustomID == id {
            activeCustomID = nil  // not connected: the live curve was RAM only
        }
        offerUndo(String(localized: "„\(eq.name)“ gelöscht")) { [weak self] in
            guard let self, !self.customEQs.contains(where: { $0.id == id }) else { return }
            self.customEQs.insert(eq, at: min(index, self.customEQs.count))
            if playing { self.applyCustom(id) }
        } commit: { [weak self] in
            guard let self, let slot, self.canUseSlots,
                  // still holding the deleted EQ's curve (not replaced meanwhile)
                  self.slots.first(where: { $0.index == slot.index })?.content == slot.content,
                  self.slotOwner(slot) == nil else { return }
            self.freeSlot(slot.index)
        }
    }

    /// Writes a flat curve: the slot counts as free again (the buds cannot delete a slot).
    private func freeSlot(_ index: Int) {
        guard pendingSlot == nil else { return }
        pendingSlot = index
        Task {
            defer { pendingSlot = nil }
            do {
                await sendLoop?.value
                try await session.resetSlot(index)
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    private func connected() {
        Task {
            await readStockCurves()
            if let id = activeCustomID, let eq = customEQ(id) { send(eq) }
            await readSlots()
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
    private(set) var pendingSlot: Int?
    @ObservationIgnored private var savingEQ: UUID?

    /// The four custom slots, empty until read (only on a verified chip: the layout is known for AB157x only).
    var slots: [CustomSlot] { session.customSlots ?? [] }

    var canUseSlots: Bool { canWrite && session.chip?.isVerified == true && !slots.isEmpty && pendingSlot == nil }

    /// The slot the buds play from (selected and not overridden by a live curve).
    var activeSlot: CustomSlot? {
        guard session.customEQ == nil, let sel = session.eqSelection else { return nil }
        return slots.first { $0.selection == sel }
    }

    /// The app's EQ whose curve is on this slot: the one FlyEQ saved there, or, for an EQ without factory base,
    /// identical values (a curve another app wrote with exactly these bands counts as this EQ too).
    func slotOwner(_ slot: CustomSlot) -> CustomEQ? {
        guard case .bands(let bands) = slot.content else { return nil }
        return customEQs.first { $0.slotBands == bands }
            ?? customEQs.first { $0.base == nil && PEQSlots.decodeUI(PEQSlots.uiData($0.bands)) == bands }
    }

    func savedSlot(_ eq: CustomEQ) -> CustomSlot? {
        slots.first { slotOwner($0)?.id == eq.id }
    }

    func budsState(_ eq: CustomEQ) -> BudsState {
        if savingEQ == eq.id { return .saving }
        guard session.chip?.isVerified == true, session.customSlots != nil else { return .unknown }
        guard let slot = savedSlot(eq) else { return .appOnly }
        let current = eq.slotBands == nil || (eq.slotSource == eq.bands && eq.slotBase == eq.base)
        return current ? .saved(slot.index) : .outdated(slot.index)
    }

    /// Own EQs in the "On the buds" block (at most four), and the rest ("Only in the app", for trying out).
    /// Without a connection the last known state is used.
    var budsEQs: [CustomEQ] { customEQs.filter(isOnBuds) }
    var appOnlyEQs: [CustomEQ] { customEQs.filter { !isOnBuds($0) } }

    func isOnBuds(_ eq: CustomEQ) -> Bool {
        switch budsState(eq) {
        case .saved, .outdated: true
        case .unknown, .saving: eq.slotBands != nil
        case .appOnly: false
        }
    }

    /// All four slots hold something: writing one more swaps it with one already there.
    var slotsFull: Bool { !slots.isEmpty && !slots.contains { $0.content.isFree } }

    func readSlots() async {
        guard session.chip?.isVerified == true else { return }
        for _ in 0..<2 where session.customSlots == nil { _ = try? await session.readSlots() }
        await matchSlotsByCurve()
    }

    /// Recognises slots that hold an EQ of this app that FlyEQ saved on another device (or before a reinstall):
    /// the curve on the buds is recomputed from the EQ and the factory tuning, the same way it was saved. Nothing is
    /// written; a match only marks the EQ as "on the buds".
    func matchSlotsByCurve() async {
        let open = slots.compactMap { slot -> [PEQBand]? in
            guard slotOwner(slot) == nil, case .bands(let b) = slot.content else { return nil }
            return b
        }
        guard !open.isEmpty else { return }
        for eq in customEQs where eq.slotBands == nil {
            guard let base = eq.base, let curve = stockCurves[base] else { continue }
            let stored = await Task.detached(priority: .utility) {
                PEQSlots.decodeUI(PEQSlots.uiData(Self.curveToSend(eq, base: curve, warmStart: nil).bands))
            }.value
            guard let stored, open.contains(stored), slots.allSatisfy({ slotOwner($0) == nil || $0.content != .bands(stored) }),
                  let i = customEQs.firstIndex(where: { $0.id == eq.id }) else { continue }
            customEQs[i].slotBands = stored
            customEQs[i].slotSource = eq.bands
            customEQs[i].slotBase = eq.base
        }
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
        if let owner = slotOwner(slot) { return String(localized: "Gegen „\(owner.name)“ tauschen") }
        return String(localized: "Platz \(n) (EQ einer anderen App) ersetzen")
    }

    /// Stores the curve the app also sends live (factory base + own bands, fitted) on the buds and activates it.
    func saveToSlot(_ id: UUID, _ index: Int) {
        guard let eq = customEQ(id), pendingSlot == nil else { return }
        let replaced = slots.first { $0.index == index }.flatMap(slotOwner).flatMap { $0.id == id ? nil : $0 }
        pendingSlot = index
        savingEQ = id
        Task {
            defer { pendingSlot = nil; savingEQ = nil }
            do {
                queuedCurve = nil
                await sendLoop?.value
                let base = eq.base.flatMap { stockCurves[$0] }
                let (fitted, master) = await Task.detached(priority: .userInitiated) {
                    Self.curveToSend(eq, base: base, warmStart: nil)
                }.value
                // Exactly what the buds will hold (two decimals), so the slot can be matched to this EQ later.
                guard let stored = PEQSlots.decodeUI(PEQSlots.uiData(fitted)) else { throw BudsError.rejected }
                try await session.saveSlot(index, bands: stored, masterGain: master)
                for i in customEQs.indices where customEQs[i].slotBands == stored && customEQs[i].id != id {
                    customEQs[i].slotBands = nil
                }
                if let i = customEQs.firstIndex(where: { $0.id == id }) {
                    customEQs[i].slotBands = stored
                    customEQs[i].slotSource = eq.bands
                    customEQs[i].slotBase = eq.base
                }
                activeCustomID = nil
                errorMessage = nil
                if let replaced {
                    offerUndo(String(localized: "„\(replaced.name)“ auf den Buds ersetzt")) { [weak self] in
                        self?.saveToSlot(replaced.id, index)
                    }
                }
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    /// Plays a slot (stored on the buds, stays after a restart).
    private func selectSlot(_ index: Int) {
        guard pendingSlot == nil else { return }
        pendingSlot = index
        Task {
            defer { pendingSlot = nil }
            do {
                queuedCurve = nil
                await sendLoop?.value
                try await session.selectSlot(index)
                activeCustomID = nil
                errorMessage = nil
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    /// Reads the factory tuning of every preset the app does not know yet (NVKEY `0xE410 + n`, read only).
    private func readStockCurves() async {
        guard let chip = session.chip, chip.isVerified else { return }  // NVKEY layout only known for AB157x
        // The cached curves belong to one pair of buds: other buds (or new firmware) may be tuned differently.
        let owner = "\(chip.name) \(chip.firmware ?? "?")"
        if store.stockOwner != owner {
            stockCurves = [:]
            store.stockOwner = owner
        }
        for preset in EQPreset.allCases where stockCurves[preset] == nil {
            for _ in 0..<2 where stockCurves[preset] == nil {
                if let curve = try? await session.readStockCurve(preset) { stockCurves[preset] = curve }
            }
        }
    }

    /// What is actually sent: the factory tuning plus the user's curve, fitted into ≤ 10 bands, and the master
    /// gain that keeps it at the level of the factory tuning (unchanged custom EQ = same loudness as the preset).
    /// Without a base (or before its curve is known) the user's bands alone, levelled around 0 dB.
    nonisolated private static func curveToSend(_ eq: CustomEQ, base: StockCurve?,
                                                warmStart: [PEQBand]?) -> (bands: [PEQBand], master: Double) {
        let bands = base.map { PEQFit.tuned(base: $0, user: eq.bands, warmStart: warmStart) } ?? eq.bands
        let master = PEQFit.levelMatchedMaster(bands, targetDB: PEQFit.targetDB(base: base, user: eq.bands))
        return (bands, master)
    }

    /// Sends the newest curve; while one is in flight only the latest waiting curve is kept.
    private func send(_ eq: CustomEQ) {
        guard canWrite else { return }  // re-sent by connected()
        queuedCurve = eq
        guard sendLoop == nil else { return }
        isSendingCustom = true
        sendLoop = Task {
            while let next = queuedCurve {
                queuedCurve = nil
                let base = next.base.flatMap { stockCurves[$0] }
                if next.base != nil, base == nil {
                    errorMessage = session.chip?.isVerified == true
                        ? String(localized: "Die Werks-Abstimmung ist noch nicht gelesen. Gesendet wird nur deine Kurve.")
                        : String(localized: "Die Werks-Abstimmungen dieser Earbuds sind nicht bekannt. Gesendet wird nur deine Kurve (wie „Flach“).")
                }
                let warm = lastFit
                let (bands, master) = await Task.detached(priority: .userInitiated) {
                    Self.curveToSend(next, base: base, warmStart: warm)
                }.value
                if base != nil { lastFit = bands }
                do {
                    do {
                        try await session.setCustomEQ(bands, masterGain: master)
                    } catch BudsError.timeout {
                        // One retry: a single missed answer should not show an error.
                        try await Task.sleep(for: .milliseconds(400))
                        try await session.setCustomEQ(bands, masterGain: master)
                    }
                    if base != nil || next.base == nil { errorMessage = nil }
                } catch {
                    errorMessage = Self.message(for: error)
                }
            }
            isSendingCustom = false
            sendLoop = nil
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
        case .notConnected: String(localized: "Nicht verbunden.")
        case .timeout: String(localized: "Die Earbuds antworten nicht. Ist die Flycc-App noch offen?")
        case .rejected: String(localized: "Die Earbuds haben den Befehl abgelehnt.")
        case .verificationFailed(let what): String(localized: "\(L(what)). Bitte erneut versuchen.")
        case .blocked(let reason): String(localized: "Blockiert: \(reason)")
        case .unverifiedChip(let chip): String(localized: "Nur lesen: Der Chip \(chip) ist noch nicht getestet, FlyEQ sendet deshalb nichts.")
        case nil:
            if case .invalid(let why)? = error as? PEQError { String(localized: "EQ ungültig: \(why)") }
            else if case .libraryRefused? = error as? PEQError { String(localized: "Diese EQ-Kurve lässt sich nicht berechnen.") }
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
    var count: Int { library.presets.count }
}

struct IncomingPreset: Identifiable {
    let id = UUID()
    let preset: SharedPreset
}
