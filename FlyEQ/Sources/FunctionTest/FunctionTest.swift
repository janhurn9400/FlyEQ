import Foundation
import Observation
import RaceKit

/// Guided function test for earbuds that are not verified yet. Each step is started by the user. Writes only use
/// the commands the app sends anyway (allowlisted, read back), and only on experimental chips; read-only chips get
/// the steps that just watch what the buds report. The state is saved first and set back at the end.
@MainActor
@Observable
final class FunctionTest {
    enum Kind: Hashable {
        case battery, touchNoise, caseLid
        case noise(NoiseControl)
        case preset(EQPreset)
        case customEQ
        case options
    }

    enum Outcome: String {
        case pending, running, ok, notApplied, rejected, noAnswer, blocked, observed, notObserved, skipped, info
    }

    enum Answer: String { case yes, no, unsure }

    struct Step: Identifiable {
        let kind: Kind
        var outcome = Outcome.pending
        var answer: Answer?
        var detail: String?
        var id: String {
            switch kind {
            case .battery: "battery"
            case .touchNoise: "touchNoise"
            case .caseLid: "caseLid"
            case .noise(let n): "noise.\(n.rawValue)"
            case .preset(let p): "preset.\(p.rawValue)"
            case .customEQ: "customEQ"
            case .options: "options"
            }
        }
    }

    let model: AppModel
    let writes: Bool
    private(set) var steps: [Step]
    private(set) var index = 0
    private(set) var restored = true
    var earbuds = ""
    var comment = ""

    private var backup: DeviceSettings?
    private var backupCustom: UUID?
    private var wrote = false

    /// How long the watching steps wait for the buds to report something.
    static let watchSeconds = 20

    init(model: AppModel) {
        self.model = model
        writes = model.session.writeAccess == .experimental || model.session.writeAccess == .verified
        var kinds: [Kind] = [.battery, .touchNoise, .caseLid]
        if writes {
            let current = model.session.noiseControl
            kinds += NoiseControl.allCases.filter { $0 != current }.map(Kind.noise)
            let preset: EQPreset = model.session.eqPreset == .ultraBass ? .slEQ : .ultraBass
            kinds += [.preset(preset), .customEQ, .options]
        }
        steps = kinds.map { Step(kind: $0) }
    }

    var current: Step? { steps.indices.contains(index) ? steps[index] : nil }
    var isFinished: Bool { index >= steps.count }
    var isRunning: Bool { current?.outcome == .running }

    // MARK: Texts

    func title(_ kind: Kind) -> String {
        switch kind {
        case .battery: String(localized: "Akkustand")
        case .touchNoise: String(localized: "Modus am Earbud wechseln")
        case .caseLid: String(localized: "Case öffnen und schließen")
        case .noise(let n): String(localized: "Noise Control: \(L(n.displayName))")
        case .preset(let p): String(localized: "EQ-Preset: \(model.presetName(p))")
        case .customEQ: String(localized: "Eigener EQ")
        case .options: String(localized: "Weitere Einstellungen")
        }
    }

    func instruction(_ kind: Kind) -> String {
        switch kind {
        case .battery:
            String(localized: "Vergleiche die Werte mit dem, was du erwartest (z. B. frisch geladen = fast voll).")
        case .touchNoise:
            String(localized: "Tippe auf „Beobachten“ und wechsle dann am Earbud selbst den Noise-Modus (z. B. lang drücken). FlyEQ wartet \(Self.watchSeconds) Sekunden, ob die Earbuds das melden.")
        case .caseLid:
            String(localized: "Lege einen Earbud ins Case, tippe auf „Beobachten“, öffne und schließe den Deckel. FlyEQ wartet \(Self.watchSeconds) Sekunden auf eine Meldung.")
        case .noise:
            String(localized: "Setz die Earbuds auf und spiel am besten etwas ab. FlyEQ schaltet um und liest zurück, ob es übernommen wurde.")
        case .preset:
            String(localized: "Spiel Musik ab. FlyEQ wechselt das Preset und liest zurück.")
        case .customEQ:
            String(localized: "Spiel Musik ab. FlyEQ sendet einen deutlichen Bass-Boost (+9 dB um 80 Hz). Am Ende wird dein EQ wiederhergestellt.")
        case .options:
            String(localized: "FlyEQ schaltet jede freigegebene Einstellung kurz um, liest zurück und stellt sie sofort zurück. Hier musst du nichts hören.")
        }
    }

    func actionTitle(_ kind: Kind) -> String {
        switch kind {
        case .battery: String(localized: "Lesen")
        case .touchNoise, .caseLid: String(localized: "Beobachten")
        case .options: String(localized: "Prüfen")
        default: String(localized: "Senden")
        }
    }

    /// The question the user answers by tap, nil where the result is automatic.
    func question(_ kind: Kind) -> String? {
        switch kind {
        case .battery: String(localized: "Stimmen die Werte ungefähr?")
        case .touchNoise, .caseLid, .options: nil
        case .noise(let n): String(localized: "Hörst du den Wechsel zu „\(L(n.displayName))“?")
        case .preset: String(localized: "Klingt es anders als vorher?")
        case .customEQ: String(localized: "Hörst du deutlich mehr Bass?")
        }
    }

    // MARK: Running

    func run() async {
        guard let step = current, step.outcome != .running else { return }
        if backup == nil, writes {
            // Save the state before the first change (read, then write, then read back).
            backup = try? await model.session.readSettings()
            backupCustom = model.activeCustomID
        }
        set(.running, nil)
        switch step.kind {
        case .battery:
            try? await model.session.readBattery()
            if let b = model.session.battery {
                set(.info, "L \(b.left.percent) % · R \(b.right.percent) % · Case \(b.caseLevel.percent) %")
            } else {
                set(.noAnswer, nil)
            }
        case .touchNoise:
            await watch { if case .noiseControlChanged = $0 { true } else { false } }
        case .caseLid:
            await watch { _ in true }
        case .noise(let n):
            await write { try await self.model.session.setNoiseControl(n) }
        case .preset(let p):
            await write { try await self.model.session.setEQPreset(p) }
        case .customEQ:
            await write {
                try await self.model.session.setCustomEQ([PEQBand(frequency: 80, gain: 9, q: 0.8)], masterGain: -6)
            }
        case .options:
            await testOptions()
        }
    }

    func answer(_ a: Answer) {
        guard steps.indices.contains(index) else { return }
        steps[index].answer = a
    }

    func next() {
        if steps.indices.contains(index), steps[index].outcome == .pending { steps[index].outcome = .skipped }
        index += 1
    }

    /// Sets back what the test changed. Called at the end and when the test is cancelled.
    func restore() async {
        guard wrote else { return }
        wrote = false
        var ok = true
        let session = model.session
        if let n = backup?.noiseControl, session.noiseControl != n {
            do { try await session.setNoiseControl(n) } catch { ok = false }
        }
        if let id = backupCustom {
            model.applyCustom(id)
        } else if let p = backup?.eqPreset, session.customEQ != nil || session.eqPreset != p {
            do { try await session.setEQPreset(p) } catch { ok = false }
        }
        restored = ok
    }

    var report: FunctionTestReport {
        FunctionTestReport(
            steps: steps.map {
                .init(id: $0.id, title: title($0.kind), result: $0.outcome.rawValue, answer: $0.answer?.rawValue,
                      detail: $0.detail)
            },
            earbuds: earbuds.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            comment: comment.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            restored: restored)
    }

    // MARK: Helpers

    private func set(_ outcome: Outcome, _ detail: String?) {
        guard steps.indices.contains(index) else { return }
        steps[index].outcome = outcome
        steps[index].detail = detail
    }

    private func write(_ action: @escaping () async throws -> Void) async {
        wrote = true
        do {
            try await action()
            set(.ok, nil)
        } catch {
            set(Self.outcome(for: error), AppModel.message(for: error))
        }
    }

    /// Waits for a message the buds send on their own; records every such message in the detail.
    private func watch(_ match: (FlyccMessage) -> Bool) async {
        let start = Date()
        let deadline = start.addingTimeInterval(TimeInterval(Self.watchSeconds))
        while Date() < deadline, !Task.isCancelled {
            let seen = model.session.unsolicited.filter { $0.date >= start }
            if seen.contains(where: { match($0.message) }) {
                // Give the buds a moment for follow-up messages (state pushes after the change).
                try? await Task.sleep(for: .milliseconds(800))
                let all = model.session.unsolicited.filter { $0.date >= start }.map(\.message)
                set(.observed, all.map(Self.describe).joined(separator: "\n"))
                return
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        let other = model.session.unsolicited.filter { $0.date >= start }.map(\.message)
        set(.notObserved, other.isEmpty ? nil : other.map(Self.describe).joined(separator: "\n"))
    }

    private func testOptions() async {
        let session = model.session
        var lines: [String] = []
        var failed = false
        for option in BudsOption.allCases where OutgoingGuard.isApproved(option) {
            guard let old = session.settings?.value(option),
                  let other = option.choices.first(where: { $0.value != old })?.value else {
                lines.append("\(option.title): " + String(localized: "nicht lesbar"))
                continue
            }
            wrote = true
            do {
                try await session.setOption(option, value: other)
                try await session.setOption(option, value: old)
                lines.append("\(option.title): OK")
            } catch {
                failed = true
                lines.append("\(option.title): \(Self.outcome(for: error).rawValue)")
                try? await session.setOption(option, value: old)
            }
        }
        set(failed ? .notApplied : .ok, lines.joined(separator: "\n"))
    }

    static func outcome(for error: Error) -> Outcome {
        switch error as? BudsError {
        case .verificationFailed: .notApplied
        case .rejected: .rejected
        case .timeout, .notConnected: .noAnswer
        case .blocked, .unverifiedChip: .blocked
        case nil: .rejected
        }
    }

    static func describe(_ m: FlyccMessage) -> String {
        switch m {
        case .battery(let b): "Akku L \(b.left.percent) R \(b.right.percent) Case \(b.caseLevel.percent)"
        case .settings: "Einstellungen"
        case .setAck(let s, let ok): String(format: "Setzen 0x%02X %@", s, ok ? "OK" : "abgelehnt")
        case .noiseControlChanged(let n): "Noise Control → \(n.displayName)"
        case .gameModeChanged(let on): "Gaming-Modus \(on ? "an" : "aus")"
        case .statusEvent(let e): String(format: "Status-Event 0x%02X", e)
        case .info: "Geräteinfo"
        case .nvkeyValue: "NVKEY-Wert"
        case .peqAck(let ok): "Custom EQ \(ok ? "OK" : "abgelehnt")"
        case .other(let p): String(format: "Paket 0x%04X: %@", p.id, p.payload.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " "))
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
