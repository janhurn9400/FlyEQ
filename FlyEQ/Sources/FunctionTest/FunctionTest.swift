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
        case eqGroups
        case slotSave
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
            case .eqGroups: "eqGroups"
            case .slotSave: "slotSave"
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
    /// What played, also when it came from a slot on the earbuds.
    private var backupChoice: AppModel.EQChoice?
    private var wrote = false
    /// The EQ group step switched with `0x0900`; the settings byte may not show it, so the preset is set again.
    private var switchedGroup = false
    /// The save trial's backup while slot 1 holds the test curve; undone in `restore()`.
    private var oldTrial: BudsSession.OldLayoutTrial?

    /// How long the watching steps wait for the buds to report something.
    static let watchSeconds = 20

    init(model: AppModel) {
        self.model = model
        writes = model.session.writeAccess == .experimental || model.session.writeAccess == .verified
        var kinds: [Kind] = [.battery, .touchNoise, .caseLid]
        if writes {
            let current = model.session.noiseControl
            kinds += model.noiseModes.filter { $0 != current }.map(Kind.noise)
            // A preset the buds have that is not playing (the Max V3 TB has only 3).
            let count = model.session.settings?.eqPresetCount ?? EQPreset.allCases.count
            let preset: EQPreset = model.session.eqPreset == .ultraBass ? .slEQ
                : count >= 5 ? .ultraBass : (model.session.eqPreset == .slEQ ? EQPreset.allCases[1] : .slEQ)
            kinds += [.preset(preset)]
            if model.session.allowsCustomEQ { kinds += [.customEQ] }
            // Chips without verified slots but with a live EQ (the Max V3 TB): how the EQ groups are numbered, the
            // first step towards saving EQs there.
            let oldLayout = model.session.allowsCustomEQ && model.session.writeAccess == .experimental
            if oldLayout { kinds += [.eqGroups] }
            kinds += [.options]
            // Last, the save trial (approved 2026-12-15): writes slot 1 on the headphones, undone at the end. After
            // "More Settings", because with the slot playing the settings EQ byte may point past the presets.
            if oldLayout { kinds += [.slotSave] }
        }
        steps = kinds.map { Step(kind: $0) }
    }

    var current: Step? { steps.indices.contains(index) ? steps[index] : nil }
    var isFinished: Bool { index >= steps.count }
    var isRunning: Bool { current?.outcome == .running }

    // MARK: Texts

    func title(_ kind: Kind) -> String {
        switch kind {
        case .battery: String(localized: "Battery level")
        case .touchNoise: String(localized: "Switch the mode by hand")
        case .caseLid: String(localized: "Open and close the case")
        case .noise(let n): String(localized: "Noise Control: \(L(n.displayName))")
        case .preset(let p): String(localized: "EQ preset: \(model.presetName(p))")
        case .customEQ: String(localized: "Custom EQ")
        case .eqGroups: String(localized: "EQ groups")
        case .slotSave: String(localized: "Save to the headphones")
        case .options: String(localized: "More Settings")
        }
    }

    func instruction(_ kind: Kind) -> String {
        switch kind {
        case .battery:
            String(localized: "Compare the values with what you expect (e.g. freshly charged = nearly full).")
        case .touchNoise:
            String(localized: "Tap “Watch”, then switch the noise mode on the earbuds or headphones themselves (e.g. long press or the noise button). FlyEQ waits \(Self.watchSeconds) seconds for them to report it.")
        case .caseLid:
            String(localized: "Put one earbud in the case, tap “Watch”, open and close the lid. FlyEQ waits \(Self.watchSeconds) seconds for a report. Headphones without a case lid: tap “Skip”.")
        case .noise:
            String(localized: "Put the earbuds in or the headphones on and ideally play something. FlyEQ switches and reads back whether it was applied.")
        case .preset:
            String(localized: "Play music. FlyEQ switches the preset and reads it back.")
        case .customEQ:
            String(localized: "Turn the volume down first, then play music. FlyEQ sends a clear bass boost (+9 dB around 80 Hz). Your EQ is restored at the end.")
        case .slotSave:
            String(localized: "Turn the volume down first, then play music. FlyEQ saves a clear bass boost (+9 dB around 80 Hz) into the headphones' first custom slot and switches to it. At the end of the test the slot is emptied again and your preset comes back.")
        case .eqGroups:
            String(localized: "Play music. FlyEQ switches through the presets once and reads which EQ group each one is. Then it goes back and switches to another preset the way a saved EQ would be switched. Listen for that last switch.")
        case .options:
            String(localized: "FlyEQ briefly switches each approved setting, reads it back and sets it back right away. Nothing to listen for here.")
        }
    }

    func actionTitle(_ kind: Kind) -> String {
        switch kind {
        case .battery: String(localized: "Read")
        case .touchNoise, .caseLid: String(localized: "Watch")
        case .options: String(localized: "Check")
        default: String(localized: "Send")
        }
    }

    /// The question the user answers by tap, nil where the result is automatic.
    func question(_ kind: Kind) -> String? {
        switch kind {
        case .battery: String(localized: "Are the values about right?")
        case .touchNoise, .caseLid, .options: nil
        case .noise(let n): String(localized: "Can you hear the switch to “\(L(n.displayName))”?")
        case .preset: String(localized: "Does it sound different than before?")
        case .customEQ: String(localized: "Can you hear clearly more bass?")
        case .eqGroups: String(localized: "Did the last switch change the sound?")
        case .slotSave: String(localized: "Can you hear clearly more bass?")
        }
    }

    // MARK: Running

    func run() async {
        guard let step = current, step.outcome != .running else { return }
        if backup == nil, writes {
            // Save the state before the first change (read, then write, then read back).
            backup = try? await model.session.readSettings()
            backupCustom = model.activeCustomID
            backupChoice = model.eqChoice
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
            // Only a lid event or a battery push with the other lid state counts: these buds also push the battery
            // every 30 s and a status event after each settings read, which said nothing about the lid.
            let lidBefore = model.session.battery?.lidOpen
            await watch {
                switch $0 {
                case .statusEvent(BudsSession.caseEvent): true
                case .battery(let b): lidBefore != nil && b.lidOpen != lidBefore
                default: false
                }
            }
        case .noise(let n):
            await write { try await self.model.session.setNoiseControl(n) }
        case .preset(let p):
            await write { try await self.model.session.setEQPreset(p) }
        case .customEQ:
            await write {
                try await self.model.session.setCustomEQ(Self.trialBands, masterGain: -6)
            }
        case .eqGroups:
            await testGroups()
        case .slotSave:
            await testSlotSave()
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
        // The save trial first: back to the old group, then the group list and slot 1 as they were.
        if let trial = oldTrial, let i = steps.firstIndex(where: { $0.kind == .slotSave }) {
            var detail = steps[i].detail.map { [$0] } ?? []
            do {
                try await session.undoOldLayoutTrial(trial)
                detail.append("Undone: group list and slot 1 as before, read back")
                oldTrial = nil
            } catch {
                ok = false
                detail.append("Undo failed: \(AppModel.message(for: error))")
            }
            steps[i].detail = detail.joined(separator: "\n")
            switchedGroup = true
        }
        if let n = backup?.noiseControl, session.noiseControl != n {
            do { try await session.setNoiseControl(n) } catch { ok = false }
        }
        if let id = backupCustom {
            model.applyCustom(id)
        } else if let choice = backupChoice, choice.isOwn {
            if model.eqChoice != choice {
                model.restore(choice)  // it played from its slot
            }
        } else if let p = backup?.eqPreset, switchedGroup || session.customEQ != nil || session.eqPreset != p {
            do { try await session.setEQPreset(p) } catch { ok = false }
        }
        switchedGroup = false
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

    /// Waits for a message the buds send on their own. The detail lists every such message with its raw bytes and
    /// the settings bytes that changed meanwhile (read before and after), so a report shows what the buds did even
    /// when FlyEQ cannot decode it yet.
    private func watch(_ match: (FlyccMessage) -> Bool) async {
        let before = try? await model.session.readSettings()
        let start = Date()
        let deadline = start.addingTimeInterval(TimeInterval(Self.watchSeconds))
        var matched = false
        while Date() < deadline, !Task.isCancelled {
            if model.session.unsolicited.contains(where: { $0.date >= start && match($0.message) }) {
                matched = true
                // Give the buds a moment for follow-up messages (state pushes after the change).
                try? await Task.sleep(for: .milliseconds(800))
                break
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        let seen = model.session.unsolicited.filter { $0.date >= start }
        var lines = seen.map { "\(Self.describe($0.message)) | \(hexString($0.bytes))" }
        if let before, let after = try? await model.session.readSettings() {
            let changed = before.diff(to: after)
            lines.append(changed.isEmpty ? "Settings unchanged"
                         : "Settings changed: " + changed.map { String(format: "[%d] %02X→%02X", $0.index, $0.before, $0.after) }.joined(separator: ", "))
        }
        set(matched ? .observed : .notObserved, lines.isEmpty ? nil : lines.joined(separator: "\n"))
    }

    /// Reads the `0x0901` group of every announced preset, then switches to another one with `0x0900`. Sends
    /// `0x0900` only when the presets map to the groups 1…n one to one, so nothing but a factory curve is picked.
    private func testGroups() async {
        let session = model.session
        let count = session.settings?.eqPresetCount ?? 0
        guard count >= 2 else { set(.skipped, "Settings announce \(count) presets"); return }
        wrote = true
        var lines: [String] = []
        do {
            lines.append("At start: group \(try await session.readEQGroup().map(String.init) ?? "–")")
            var groups: [EQPreset: Int] = [:]
            for p in EQPreset.allCases.prefix(count) {
                try await session.setEQPreset(p)
                let g = try await session.readEQGroup()
                lines.append("\(model.presetName(p)) → group \(g.map(String.init) ?? "–")")
                groups[p] = g
            }
            let start = backup?.eqPreset.flatMap { groups[$0] != nil ? $0 : nil } ?? EQPreset.allCases[0]
            let expected = Set(1...count)
            guard Set(groups.values) == expected, groups.count == count,
                  let target = EQPreset.allCases.prefix(count).first(where: { $0 != start }), let group = groups[target] else {
                lines.append("Groups don't match the presets one to one: 0x0900 not sent")
                set(.notApplied, lines.joined(separator: "\n"))
                return
            }
            try await session.setEQPreset(start)
            try await Task.sleep(for: .seconds(2))
            switchedGroup = true
            try await session.selectFactoryGroup(group)
            let now = try await session.readEQGroup()
            let shown = session.settings?.eqPreset.map(model.presetName) ?? "–"
            lines.append("0x0900 → group \(group) (\(model.presetName(target))): read back \(now.map(String.init) ?? "–"), settings show \(shown)")
            set(.ok, lines.joined(separator: "\n"))
        } catch {
            lines.append(AppModel.message(for: error))
            set(Self.outcome(for: error), lines.joined(separator: "\n"))
        }
    }

    /// Saves the trial bass boost to custom slot 1 on the old layout and switches to it; `restore()` undoes it.
    /// Only after the EQ groups step passed in this test.
    private func testSlotSave() async {
        guard steps.contains(where: { $0.kind == .eqGroups && $0.outcome == .ok }) else {
            set(.skipped, "Needs the EQ groups step to pass first")
            return
        }
        let session = model.session
        wrote = true
        var lines: [String] = []
        do {
            let trial = try await session.prepareOldLayoutTrial()
            oldTrial = trial
            lines.append("Backup: group list \(PEQSlots.parseGroupList(trial.groupList)?.count ?? 0) groups, slot 1 \(hexString(trial.coef)), group \(trial.previousGroup.map(String.init) ?? "–")")
            switchedGroup = true
            try await session.oldLayoutTrialSave(trial, bands: Self.trialBands, masterGain: -6)
            let now = try await session.readEQGroup()
            let byte = session.settings.flatMap { $0.raw.count > 10 ? String(format: "%02X", $0.raw[10]) : nil } ?? "–"
            lines.append("Saved to 0xF27C, group list → \(trial.group) groups, 0x0900 → group \(trial.group): read back \(now.map(String.init) ?? "–"), settings EQ byte \(byte)")
            set(.ok, lines.joined(separator: "\n"))
        } catch {
            lines.append(AppModel.message(for: error))
            set(Self.outcome(for: error), lines.joined(separator: "\n"))
        }
    }

    private func testOptions() async {
        let session = model.session
        var lines: [String] = []
        var failed = false
        for option in BudsOption.allCases where OutgoingGuard.isApproved(option) && model.optionShown(option) {
            guard let old = session.settings?.value(option), option.choices.contains(where: { $0.value == old }),
                  let other = option.choices.first(where: { $0.value != old })?.value else {
                lines.append("\(option.title): " + String(localized: "not readable"))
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
        case .battery(let b): "Battery L \(b.left.percent) R \(b.right.percent) Case \(b.caseLevel.percent)"
        case .settings: "Settings"
        case .setAck(let s, let ok): String(format: "Set 0x%02X %@", s, ok ? "OK" : "rejected")
        case .noiseControlChanged(let n): "Noise Control → \(n.displayName)"
        case .gameModeChanged(let on): "Gaming mode \(on ? "on" : "off")"
        case .statusEvent(let e): String(format: "Status-Event 0x%02X", e)
        case .info: "Device info"
        case .nvkeyValue: "NVKEY value"
        case .peqAck(let ok): "Custom EQ \(ok ? "OK" : "rejected")"
        case .other(let p): String(format: "Packet 0x%04X: %@", p.id, p.payload.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " "))
        }
    }
}

extension FunctionTest {
    /// The bass boost (+9 dB around 80 Hz) padded with flat bands to the full 10, so the step sends a frame as long as
    /// a real custom EQ: the 1-band frame passed on the Max V3 TB while 10-band EQs went unanswered.
    static let trialBands: [PEQBand] = [PEQBand(frequency: 80, gain: 9, q: 0.8)]
        + [250, 500, 1000, 2000, 3000, 4000, 6000, 8000, 12000].map { PEQBand(frequency: Double($0), gain: 0, q: 1.4) }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
