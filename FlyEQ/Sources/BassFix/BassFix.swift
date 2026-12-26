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
    /// A write runs: nothing else is sent meanwhile.
    private(set) var isWriting = false
    private(set) var outcome: Outcome?
    /// Written, but the headphones load the value only when they start.
    private(set) var needsRestart = false
    /// The steps of this session's writes, for the live log.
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

    // MARK: Reading

    /// The earbuds are gone. Coming back may be the restart; what counts is read again.
    func disconnected() {
        reading = nil
        readFailed = false
        if !isWriting { needsRestart = false }
    }

    func read(_ model: AppModel) async {
        guard !isReading, !isWriting, model.isReady else { return }
        isReading = true
        defer { isReading = false }
        do {
            reading = try await model.readLimiterData()
            readFailed = false
        } catch {
            reading = nil
            readFailed = true
        }
    }

    // MARK: Writing

    func clearOutcome() { outcome = nil }

    func write(fixed: Bool, _ model: AppModel) async {
        guard !isWriting, model.hasBassLimiter, model.isReady else { return }
        isWriting = true
        outcome = nil
        #if os(iOS)
        // The screen stays on, and a glance at another app does not cut the write off.
        UIApplication.shared.isIdleTimerDisabled = true
        let task = UIApplication.shared.beginBackgroundTask()
        #endif
        defer {
            isWriting = false
            #if os(iOS)
            UIApplication.shared.isIdleTimerDisabled = false
            UIApplication.shared.endBackgroundTask(task)
            #endif
        }
        let store = Self.store(model)
        let device = model.linkDeviceID
        note(fixed ? "Bass fix: writing to both ear cups" : "Bass fix: going back to the factory value")
        do {
            reading = try await model.session.setMusicLimiter(fixed: fixed, recovery: recovery(model)) { before in
                try self.keepBackup(before, store, device)
            } progress: { self.note($0.logText) }
            closeBackup(store)
            needsRestart = true
            outcome = .done(fixed: fixed)
            isWriting = false  // the EQ may go out again
            await model.limiterChanged(fixed: fixed)
        } catch {
            if error as? MusicLimiterError != .unfinished { closeBackup(store) }
            note("Failed: \(error)")
            outcome = .failed(Self.message(for: error))
            reading = try? await model.readLimiterData()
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

    private func closeBackup(_ store: CustomEQStore) {
        guard var kept = stored(store) else { return }
        kept.writing = false
        try? save(kept, store)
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

    /// Everything about the limiter since the first write of this session: the steps, and the frames that read or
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
    /// The limit on the headphones changed: EQs are levelled for the new one. The fix only helps with headroom, so
    /// Clean Bass goes on with it (its switch stays free).
    func limiterChanged(fixed: Bool) async {
        await readMusicLimit()
        if fixed { setCleanBass(true) }
        applyHearing()
    }
}

/// The factory values as a text file: no names, no addresses.
struct LimiterBackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    let text: String

    init(_ value: MusicLimiterReading) {
        func hex(_ v: [UInt8]) -> String { v.map { String(format: "%02X", $0) }.joined() }
        text = """
        FlyEQ backup: music limiter, NVKEY 0xE106, Max V3 TB
        Factory values, 960 bytes per ear cup, saved \(Date().formatted(.iso8601.year().month().day()))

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
