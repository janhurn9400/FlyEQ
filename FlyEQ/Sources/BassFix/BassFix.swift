import Foundation
import Observation
import RaceKit
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

/// The Max V3 TB bass fix from the app's side: what the headphones hold, the backup, and one write at a time
/// (`BudsSession.setMusicLimiter` does the writing, reads everything back and undoes a failure).
@MainActor
@Observable
final class BassFix {
    enum Outcome: Equatable { case done(fixed: Bool), failed(String) }

    /// Both cups as last read; nil before the first read and after a disconnect.
    private(set) var reading: MusicLimiterReading?
    private(set) var isReading = false
    private(set) var readFailed = false
    /// An answer was missing and is asked for again.
    private(set) var isRetrying = false
    /// Asked for while a read was running, e.g. connected again before the old one gave up.
    @ObservationIgnored private var readAgain = false
    /// A write runs: nothing else is sent meanwhile.
    private(set) var isWriting = false
    private(set) var outcome: Outcome?
    /// Written, but the headphones load the value only when they start.
    private(set) var needsRestart = false
    /// The steps of this session's reads and writes, for the log.
    private(set) var steps: [LogEntry] = []

    var state: MusicLimiterFix.State? { reading?.state }

    // MARK: Backup

    /// The headphones' own factory values. From the data itself: a cup with the fix is turned back by checksum, so the
    /// fix can never end up in the backup.
    var original: MusicLimiterReading? {
        guard let reading, let partner = reading.partner,
              let a = MusicLimiterFix.versions(of: reading.agent), let b = MusicLimiterFix.versions(of: partner) else { return nil }
        return MusicLimiterReading(agent: a.original, partner: b.original)
    }

    private struct Stored: Codable {
        var agent: Data
        var partner: Data
        /// Set while a write is on its way, so data torn by a broken connection can be replaced afterwards.
        var writing = false
        /// The headphones that write went to (`RaceLink.deviceID`, local only).
        var device: String?
    }

    private func stored(_ store: CustomEQStore) -> Stored? {
        store.defaults.data(forKey: store.key("limiterBackup")).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
    }

    private func save(_ value: Stored, _ store: CustomEQStore) throws {
        store.defaults.set(try JSONEncoder().encode(value), forKey: store.key("limiterBackup"))
    }

    /// The factory value to put back when a write of ours broke off and left unreadable data; else nil.
    private func recovery(_ model: AppModel) -> [UInt8]? {
        guard let reading, let s = stored(Self.store(model)), s.writing else { return nil }
        return MusicLimiterFix.recovery(backup: MusicLimiterReading(agent: Array(s.agent), partner: Array(s.partner)),
                                        brokeOffOn: s.device, now: reading, device: model.linkDeviceID)
    }

    /// Unknown data that came from a write of ours: going back is offered.
    func canRecover(_ model: AppModel) -> Bool { state == .unknown && recovery(model) != nil }

    /// Unknown data and a write that broke off, but these do not look like the headphones it broke off on.
    func brokeOffElsewhere(_ model: AppModel) -> Bool {
        state == .unknown && stored(Self.store(model))?.writing == true && recovery(model) == nil
    }

    private static func store(_ model: AppModel) -> CustomEQStore {
        CustomEQStore(profile: model.currentProfileID ?? ProfileStore.unassigned)
    }

    // MARK: Warning

    /// The warning was read and its sentence typed for these earbuds (`BassFixWarning`).
    func isUnlocked(_ model: AppModel) -> Bool {
        let store = Self.store(model)
        return store.defaults.bool(forKey: store.key("bassFixUnlocked"))
    }

    func unlock(_ model: AppModel) {
        let store = Self.store(model)
        store.defaults.set(true, forKey: store.key("bassFixUnlocked"))
    }

    // MARK: Reading

    /// The earbuds are gone. Coming back may be the restart; what counts is read again.
    func disconnected() {
        reading = nil
        readFailed = false
        if !isWriting { needsRestart = false }
        if case .done = outcome { outcome = nil }  // it asked for this restart
    }

    func read(_ model: AppModel) async {
        guard !isWriting, model.isReady else { return }
        if isReading { readAgain = true; return }
        isReading = true
        // On its own: leaving the page does not cut the read off.
        await Task {
            repeat {
                readAgain = false
                await readOnce(model)
            } while readAgain && reading == nil && model.isReady
            isReading = false
        }.value
    }

    private func readOnce(_ model: AppModel) async {
        defer { isRetrying = false }
        note("Reading 0xE106 from both cups")
        do {
            took(try await readData(model), model)
        } catch {
            reading = nil
            readFailed = model.isReady && !readAgain
            note("Not read: \(error)")
        }
    }

    private func readData(_ model: AppModel) async throws -> MusicLimiterReading {
        try await model.readLimiterData { error in
            isRetrying = true
            note("Reading again: \(error.map { "\($0)" } ?? "answer cut short")")
        }
    }

    /// New data from the headphones. Two cups with known data are whole, whatever happened before: only then is a
    /// broken-off write over. Kept any longer, the mark would offer to "repair" what another tool writes later.
    private func took(_ value: MusicLimiterReading, _ model: AppModel) {
        reading = value
        readFailed = false
        note("Read: \(value.agent.count) + \(value.partner?.count ?? 0) bytes, \(value.state)")
        let store = Self.store(model)
        guard original != nil, var kept = stored(store), kept.writing else { return }
        kept.writing = false
        try? save(kept, store)
    }

    // MARK: Writing

    /// The page opens: an old result is no news any more.
    func clearOutcome() { if !isWriting { outcome = nil } }

    func write(fixed: Bool, _ model: AppModel) async {
        guard !isWriting, !isReading, model.hasBassLimiter, model.isReady, isUnlocked(model) else { return }
        isWriting = true
        outcome = nil
        // From here nothing new is sent; what is already on its way (a slot, a live curve) has to be through first.
        for _ in 0..<100 where model.isSendingCommands { try? await Task.sleep(for: .milliseconds(100)) }
        if model.isSendingCommands || !model.isReady {
            isWriting = false
            outcome = .failed(String(localized: "The headphones are busy. Nothing was written. Try again in a moment."))
            return
        }
        await performWrite(fixed: fixed, model)
        isWriting = false
        // Also after a failure: a curve that was held back meanwhile goes out now.
        let written: Bool? = if case .done(let fixed) = outcome { fixed } else { nil }
        await model.limiterWritten(fixed: written)
    }

    private func performWrite(fixed: Bool, _ model: AppModel) async {
        #if os(iOS)
        // The screen stays on, and a glance at another app does not cut the write off.
        UIApplication.shared.isIdleTimerDisabled = true
        // iOS ends an app that keeps such a task past its time, so it is given back then; Bluetooth goes on.
        var task = UIBackgroundTaskIdentifier.invalid
        func endTask() {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask { endTask() }
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
            endTask()
        }
        #endif
        let store = Self.store(model)
        let device = model.linkDeviceID
        note(fixed ? "Bass fix: writing to both ear cups" : "Bass fix: going back to the factory value")
        do {
            let now = try await model.session.setMusicLimiter(fixed: fixed, recovery: recovery(model)) { before in
                try self.keepBackup(before, store, device)
            } progress: { self.note($0.logText) }
            took(now, model)
            needsRestart = true
            outcome = .done(fixed: fixed)
        } catch {
            note("Failed: \(error)")
            outcome = .failed(Self.message(for: error))
            do {
                defer { isRetrying = false }
                took(try await readData(model), model)
            } catch {
                reading = nil
                readFailed = model.isReady
            }
        }
    }

    /// Runs before the first write. A kept backup is never replaced by anything but another complete factory value.
    private func keepBackup(_ before: MusicLimiterReading, _ store: CustomEQStore, _ device: String?) throws {
        if let partner = before.partner, let a = MusicLimiterFix.versions(of: before.agent),
           let b = MusicLimiterFix.versions(of: partner) {
            try save(Stored(agent: Data(a.original), partner: Data(b.original), writing: true, device: device), store)
        } else if var kept = stored(store) {
            kept.writing = true
            kept.device = device
            try save(kept, store)
        }
    }

    private func note(_ text: String) {
        steps.append(LogEntry(date: Date(), direction: .info, text: text, bytes: []))
    }

    private static func message(for error: Error) -> String {
        switch error as? MusicLimiterError {
        case .unknownData: String(localized: "Your headphones hold data FlyEQ does not know. Nothing was written.")
        case .cupMissing: String(localized: "The second ear cup did not answer. Nothing was written.")
        case .undone: String(localized: "It did not work. Both ear cups hold what they held before.")
        case .unfinished: String(localized: "The connection broke while writing. Connect the headphones again and open this page: FlyEQ checks both ear cups and offers to repair them.")
        case nil: AppModel.message(for: error)
        }
    }

    // MARK: Log

    /// Everything about the limiter since the page was first opened: the steps, and the frames that read or
    /// write the headphones' memory.
    func fixLog(_ session: BudsSession) -> [LogEntry] {
        guard let start = steps.first?.date else { return [] }
        let ids: Set<UInt16> = [RaceID.nvkeyRead, RaceID.nvkeyWrite, RaceID.nvkeyPrepare, RaceID.relay, RaceID.targets]
        let frames = session.log.filter { e in
            e.date >= start && (try? RaceFrame.decode(e.bytes)).map { ids.contains($0.id) } == true
        }
        return (steps + frames).sorted { $0.date < $1.date }
    }

    func fullLog(_ session: BudsSession) -> [LogEntry] { (steps + session.log).sorted { $0.date < $1.date } }
}

private extension MusicLimiterStep {
    /// English like the rest of the log: it ends up in reports.
    var logText: String {
        func name(_ cup: Cup) -> String { cup == .connected ? "connected cup" : "other cup" }
        return switch self {
        case .reading: "Reading 0xE106 from both cups"
        case .backedUp: "Backup kept"
        case .alreadyThere(let cup): "Already there: \(name(cup))"
        case .writing(let cup): "Writing 960 bytes: \(name(cup))"
        case .readBack(let cup): "Read back, identical: \(name(cup))"
        case .undoing: "Something failed, putting the previous values back"
        case .undone: "Both cups hold their previous values"
        case .finished: "Both cups checked, done"
        }
    }
}

extension AppModel {
    /// A write to the limiter ended. The headphones use the new limit only after a restart, so EQs keep the level for
    /// the old one until the next connection reads it (`readMusicLimit`): no jump in volume while music plays.
    /// The fix only helps with headroom, so Clean Bass goes on with it, and off with the way back: without the fix it
    /// costs a lot of loudness (its switch stays free). `fixed`: what was written, nil after a failure.
    func limiterWritten(fixed: Bool?) async {
        if musicLimit == nil { await readMusicLimit() }
        if let fixed, fixed != cleanBass { setCleanBass(fixed) } else { applyHearing() }
    }
}

/// The factory values as a text file: no names, no addresses.
struct LimiterBackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    let text: String

    /// `known`: factory values; else whatever these headphones hold, for looking into it.
    init(_ value: MusicLimiterReading, known: Bool = true) {
        func hex(_ v: [UInt8]) -> String { v.map { String(format: "%02X", $0) }.joined() }
        text = """
        FlyEQ \(known ? "backup" : "report"): music limiter, NVKEY 0xE106, Max V3 TB
        \(known ? "Factory values" : "Unknown values as read"), \(value.agent.count) bytes per ear cup, saved \(Date().formatted(.iso8601.year().month().day()))

        Connected cup
        \(hex(value.agent))

        Other cup
        \(hex(value.partner ?? []))

        """
    }

    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
