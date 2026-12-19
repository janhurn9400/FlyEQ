import Foundation
import Observation
import RaceKit

/// The battery log of the connected earbuds: every reading the app sees while connected, kept on this device only
/// (Application Support, one file per device profile; before profiles, per Bluetooth name). `BatteryHistory` turns it into remaining time, the
/// length of a full charge, battery health and charge cycles.
@MainActor
@Observable
final class BatteryLog {
    private(set) var history = BatteryHistory()
    /// The pair the log belongs to; nil until the first connection.
    private(set) var device: String?

    @ObservationIgnored private var lastSave: Date = .distantPast
    @ObservationIgnored private var dirty = false
    /// Rewriting the whole file on every push (about once a minute) is wasteful: at most this often, and when the app
    /// goes to the background.
    private static let saveInterval: TimeInterval = 5 * 60
    private let demo: Bool

    init(demo: Bool = false) {
        self.demo = demo
    }

    /// Switches to the log of `name` (a different pair of earbuds keeps its own history). `legacyName`: the
    /// Bluetooth name the log was kept under before profiles; that file moves over once, to the first profile that
    /// asks for it (two pairs with the same name would otherwise share one history).
    func use(device name: String, legacyName: String? = nil) {
        guard name != device else { return }
        save()
        device = name
        let target = url(for: name)
        if let legacyName, !FileManager.default.fileExists(atPath: target.path) {
            let old = url(for: legacyName)
            if FileManager.default.fileExists(atPath: old.path) { try? FileManager.default.moveItem(at: old, to: target) }
        }
        history = Self.load(url(for: name)) ?? BatteryHistory()
        #if DEBUG
        if demo, history.samples.isEmpty { history = DemoBatteryHistory.make(now: .now) }
        #endif
    }

    func record(_ battery: Battery, noise: NoiseControl?, at date: Date = .now) {
        guard device != nil else { return }
        guard history.record(BatterySample(battery, noise: noise, at: date)) else { return }
        dirty = true
        if date.timeIntervalSince(lastSave) >= Self.saveInterval { save() }
    }

    func save() {
        guard dirty, let device else { return }
        dirty = false
        lastSave = .now
        let url = url(for: device)
        let samples = history.samples
        Task.detached(priority: .utility) {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(samples).write(to: url, options: .atomic)
            } catch {
                // A lost save costs a few minutes of log, nothing else.
            }
        }
    }

    /// Deletes the log of the current earbuds (Settings › Battery).
    func clear() {
        guard let device else { return }
        history = BatteryHistory()
        dirty = false
        try? FileManager.default.removeItem(at: url(for: device))
    }

    /// Deletes the log of a device profile that was deleted.
    func remove(device name: String) {
        if name == device {
            history = BatteryHistory()
            dirty = false
            device = nil
        }
        try? FileManager.default.removeItem(at: url(for: name))
    }

    private func url(for device: String) -> URL {
        // The name may contain anything; a stable hash keeps the file name safe.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in device.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        let base = URL.applicationSupportDirectory.appending(path: demo ? "BatteryLog-Demo" : "BatteryLog")
        return base.appending(path: String(format: "%016llx.json", hash))
    }

    private static func load(_ url: URL) -> BatteryHistory? {
        guard let data = try? Data(contentsOf: url),
              let samples = try? JSONDecoder().decode([BatterySample].self, from: data) else { return nil }
        return BatteryHistory(samples: samples)
    }
}

#if DEBUG
/// Demo mode (`-demo`): five weeks of plausible listening, so the battery page has something to show.
enum DemoBatteryHistory {
    static func make(now: Date) -> BatteryHistory {
        var h = BatteryHistory()
        let day: Double = 24 * 3600
        let end = now.timeIntervalSince1970
        var t = end - 35 * day
        var left = 100, right = 100, caseLevel = 90
        var session = 0
        while t < end - 3600 {
            // A listening session of 1–3 hours, ANC most of the time, a bit faster drain as the weeks go by.
            let age = (t - (end - 35 * day)) / (35 * day)
            let anc = session % 4 != 3
            let pace = (anc ? 4.6 : 5.6) * (1 - 0.08 * age)
            let minutes = 60 + (session * 37) % 120
            let noise: NoiseControl = anc ? .anc : .transparency
            var elapsed = 0.0
            var nextLeft = pace * 60, nextRight = pace * 0.93 * 60
            while elapsed < Double(minutes) * 60, left > 8, right > 8 {
                h.record(BatterySample(time: t + elapsed, left: left, right: right, caseLevel: caseLevel, noise: noise.rawValue))
                elapsed += 60
                if elapsed >= nextLeft { left -= 1; nextLeft += pace * 60 }
                if elapsed >= nextRight { right -= 1; nextRight += pace * 0.93 * 60 }
            }
            t += elapsed + 600
            // Back in the case: charge to 100, the case pays for it.
            while left < 100 || right < 100 {
                left = min(100, left + 2)
                right = min(100, right + 2)
                caseLevel = max(5, caseLevel - 1)
                h.record(BatterySample(time: t, left: left, right: right, caseLevel: caseLevel,
                                       leftCharging: left < 100, rightCharging: right < 100, noise: noise.rawValue))
                t += 120
            }
            if caseLevel < 30 { caseLevel = 100 }
            session += 1
            t += Double(4 + (session * 7) % 18) * 3600
        }
        return h
    }
}
#endif
