#if BES_WRITE_TEST
import Foundation
import Observation
import RaceKit
import SwiftUI

/// Test builds only (`BES_WRITE_TEST`): a freely adjustable EQ on BES2600 earbuds, approved 2026-12-27 for this test
/// (`BESEQTest`). The connection stays open while the page is used. The saved EQ stays on the device until the earbuds
/// report it again, so it can be put back later, also after the app was closed.
@MainActor @Observable
final class BESEQTestModel {
    enum Phase { case closed, connecting, open }
    enum Restart { case waiting, checking, kept, original, other }

    private(set) var phase = Phase.closed
    private(set) var busy = false
    private(set) var status: String?
    private(set) var isWarning = false
    private(set) var restart: Restart?
    /// The earbuds hold an EQ that is neither the saved one nor from this test.
    private(set) var foreign = false
    private(set) var pending = stored() != nil
    var gains = Array(repeating: 0.0, count: GraphicEQ.frequencies.count)

    let probe: UnknownDevicesProbe
    let target: BESEQTestTarget
    @ObservationIgnored private var signal: AsyncStream<Void>.Continuation?
    @ObservationIgnored private var maskKey: UInt8
    @ObservationIgnored private var wantsRestore = false
    @ObservationIgnored private var wantsSendAgain = false
    @ObservationIgnored private var force = false
    @ObservationIgnored private var beforeRestart: [UInt8]?
    @ObservationIgnored private var log: [String: String] = [:]
    @ObservationIgnored private var taken = 0
    @ObservationIgnored private var writes = 0     // on earlier connections
    @ObservationIgnored private var slowest = Duration.zero
    /// The kept EQ was sent once more after the restart.
    private(set) var sentAgain = false

    init(probe: UnknownDevicesProbe, target: BESEQTestTarget) {
        self.probe = probe
        self.target = target
        maskKey = target.maskKey
    }

    // MARK: Actions

    func connect() {
        guard phase == .closed else { return }
        phase = .connecting
        let (stream, signal) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        self.signal = signal
        keepAwake(true)
        Task {
            let link = BESReadProbe(masksCommands: true, maskKey: maskKey)
            do {
                try await link.eqTest(name: target.searchName, identifiers: target.identifiers,
                                      stored: Self.stored(), store: Self.store) { test in
                    await self.run(test, stream)
                }
            } catch {
                file(["EQ test error": "\(error)"])
                say(String(localized: "The earbuds could not be reached."), warning: true)
                if restart == .checking { restart = .waiting }
            }
            maskKey = link.maskKey
            file(BESReadSection.connectionNotes(key: maskKey, received: link.received.suffix(12))
                .reduce(into: [:]) { $0["EQ test " + $1.key.lowercased()] = $1.value })
            self.signal = nil
            phase = .closed
            busy = false
            pending = Self.stored() != nil
            keepAwake(false)
        }
    }

    func disconnect() { signal?.finish() }

    func set(_ index: Int, _ gain: Double) {
        gains[index] = gain
        signal?.yield()
    }

    func sendAgain() {
        wantsSendAgain = true
        signal?.yield()
    }

    func restore(force: Bool = false) {
        gains = gains.map { _ in 0 }
        wantsRestore = true
        self.force = force
        if phase == .open { signal?.yield() } else { connect() }
    }

    /// The user settles for the EQ the earbuds hold: forget the saved one.
    func keepForeign() {
        _ = Self.store(nil)
        foreign = false
        disconnect()
        say(String(localized: "The earbuds keep the EQ they have."))
    }

    /// The restart check: the connection closes, the user restarts the earbuds, then the EQ is read again.
    func startRestartCheck() {
        restart = .waiting
        sentAgain = false
        disconnect()
    }

    func finishRestartCheck() {
        restart = .checking
        connect()
    }

    // MARK: The open connection

    private func run(_ test: BESEQTest, _ signals: AsyncStream<Void>) async {
        busy = true
        let opened = await test.open()
        file(["EQ test opened": "\(opened)", "EQ test backup": test.backup.map { Self.hex($0.original) } ?? "none",
              "EQ test at connect": test.current.map(Self.hex) ?? "no answer"])
        pending = Self.stored() != nil
        foreign = opened == .otherEQ
        if restart == .checking { judgeRestart(test) }
        switch opened {
        case .original, .changed: say(String(localized: "Connected. Move a slider and listen."))
        case .otherEQ:
            say(String(localized: "The earbuds now hold a different EQ than the one FlyEQ saved. Nothing was written."), warning: true)
        case .unreadable: return say(String(localized: "The EQ could not be read. Nothing was written."), warning: true)
        case .unsupported: return say(String(localized: "The EQ on these earbuds does not fit this test. Nothing was written."), warning: true)
        case .notSaved: return say(String(localized: "The EQ could not be saved. Nothing was written."), warning: true)
        }
        phase = .open
        busy = false
        if opened == .original, !wantsRestore { gains = gains.map { _ in 0 } }
        if wantsRestore { signal?.yield() }
        // Only the newest slider positions count: while one EQ is on its way, later moves replace each other.
        for await _ in signals {
            busy = true
            let goOn = wantsRestore ? await putBack(test) : wantsSendAgain ? await repeatHeld(test) : await send(test)
            busy = false
            if !goOn { break }
        }
        beforeRestart = test.current
        writes += test.steps.count
        test.close()
        guard !isWarning, restart != .waiting else { return }
        say(Self.stored() == nil ? String(localized: "Disconnected. Your original EQ is on the earbuds.")
            : String(localized: "Disconnected. The changed EQ is still on the earbuds. Tap Restore EQ to put yours back."))
    }

    /// False ends the connection.
    private func send(_ test: BESEQTest) async -> Bool {
        guard !foreign else { return true }
        let wanted = gains
        let result = await test.apply(GraphicEQ.bands(wanted))
        record(test, wanted, "\(result)")
        pending = test.current != test.backup?.original
        switch result {
        case .applied(let share) where share < 1:
            say(String(localized: "Taken over, but only \(share.formatted(.percent.precision(.fractionLength(0)))) of the change: more would play louder than your EQ did."))
        case .applied: say(String(localized: "Taken over exactly."))
        case .notTaken: say(String(localized: "The earbuds did not take the change."), warning: true)
        case .differs(let restored):
            gains = gains.map { _ in 0 }
            pending = !restored
            say(restored ? String(localized: "The earbuds reported other values than sent. Your EQ is back.")
                : String(localized: "The earbuds reported other values than sent. Tap Restore EQ."), warning: true)
        case .refused: say(String(localized: "This change is outside the limits. Nothing was written."), warning: true)
        case .lost:
            pending = true
            say(String(localized: "The connection was lost. Connect again, your saved EQ is kept."), warning: true)
            return false
        }
        return true
    }

    /// Sends the EQ the earbuds kept over the restart once more, unchanged. False ends the connection.
    private func repeatHeld(_ test: BESEQTest) async -> Bool {
        wantsSendAgain = false
        let result = await test.sendAgain()
        record(test, gains, "sent again: \(result)")
        pending = test.current != test.backup?.original
        guard case .applied = result else {
            say(String(localized: "That did not work. Tap Restore EQ, then save the report."), warning: true)
            return result != .lost
        }
        sentAgain = true
        say(String(localized: "Sent again. Listen once more."))
        return true
    }

    private func putBack(_ test: BESEQTest) async -> Bool {
        let result = await test.restore(force: force)
        wantsRestore = false
        force = false
        record(test, gains, "restore: \(result)")
        pending = result != .restored
        foreign = result == .otherEQ
        switch result {
        case .restored: say(String(localized: "Your EQ is back."))
        case .otherEQ: say(String(localized: "The earbuds now hold a different EQ than the one FlyEQ saved. Nothing was written."), warning: true)
        case .unreadable, .failed:
            say(String(localized: "That did not work. Put the earbuds in the case for a moment, connect them again and tap Restore EQ. Picking your EQ in the HBluetooth app works too."), warning: true)
            return false
        }
        return true
    }

    private func judgeRestart(_ test: BESEQTest) {
        guard let now = test.current else { restart = .waiting; return }
        restart = now == beforeRestart ? .kept : now == test.backup?.original ? .original : .other
        file(["EQ test after restart": "\(restart!)", "EQ test before restart": beforeRestart.map(Self.hex) ?? "unknown",
              "EQ test read after restart": Self.hex(now)])
    }

    // MARK: Report

    /// The counts, the slowest write and the last few writes in full.
    private func record(_ test: BESEQTest, _ gains: [Double], _ result: String) {
        if result.hasPrefix("applied") { taken += 1 }
        var entries = ["EQ test changes taken": "\(taken)", "EQ test writes": "\(writes + test.steps.count)",
                       "EQ test last sliders": gains.map { $0.formatted(.number.locale(Locale(identifier: "en_US_POSIX"))) }.joined(separator: " "),
                       "EQ test last result": result]
        slowest = max(slowest, test.steps.map(\.duration).max() ?? .zero)
        entries["EQ test slowest write"] = "\(slowest)"
        if !result.hasPrefix("applied"), !result.hasPrefix("restore: restored"), !result.hasPrefix("sent again: applied") { entries["EQ test problem"] = result }
        if let step = test.steps.last {
            entries["EQ test last sent"] = Self.hex(step.sent)
            entries["EQ test last acknowledged"] = step.accepted.map { $0 ? "yes" : "no" } ?? "unknown"
            entries["EQ test last answer"] = step.answer.map(Self.hex) ?? "no answer"
            entries["EQ test last read back"] = step.readBack.map(Self.hex) ?? "no answer"
        }
        file(entries)
    }

    func file(_ entries: [String: String]) {
        log.merge(entries) { $1 }
        probe.attachProbe(name: target.name, guess: "bes", probe: target.answers.merging(log) { $1 })
    }

    private func say(_ text: String, warning: Bool = false) { status = text; isWarning = warning }

    private func keepAwake(_ on: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = on
        #endif
    }

    // MARK: Backup on the device

    private static let key = "besEQTestBackup"

    private static func stored() -> BESEQTest.Backup? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(BESEQTest.Backup.self, from: $0) }
    }

    /// True once the backup reads back the same.
    private static func store(_ backup: BESEQTest.Backup?) -> Bool {
        guard let backup else { UserDefaults.standard.removeObject(forKey: key); return true }
        guard let data = try? JSONEncoder().encode(backup) else { return false }
        UserDefaults.standard.set(data, forKey: key)
        return stored() == backup
    }

    private static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02X", $0) }.joined(separator: " ") }
}

struct BESEQTestTarget {
    /// The name the answers are filed under in the report.
    let name: String?
    let searchName: String?
    let identifiers: [UUID]
    let answers: [String: String]
    /// The key the read test found (0 = not masked).
    let maskKey: UInt8
}

struct BESEQTestView: View {
    @State private var model: BESEQTestModel
    @State private var asking = false
    @State private var forcing = false
    /// One answer per moment, see `moment`.
    @State private var heard: [String: Heard] = [:]

    enum Heard: String, CaseIterable {
        case fine = "sounds right", distorted = "distortion or dropouts", wrong = "sounds different than set", nothing = "no change"

        var label: String {
            switch self {
            case .fine: String(localized: "Sounds as Set")
            case .distorted: String(localized: "Distortion or Dropouts")
            case .wrong: String(localized: "Sounds Different Than Set")
            case .nothing: String(localized: "I Heard No Change")
            }
        }
    }

    init(probe: UnknownDevicesProbe, target: BESEQTestTarget) {
        _model = State(initialValue: BESEQTestModel(probe: probe, target: target))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            HStack {
                Text("EQ test").font(.app(.callout, weight: .demiBold))
                Spacer()
                if model.busy || model.phase == .connecting { ProgressView().controlSize(.small) }
                switch model.phase {
                case .closed where model.restart == .waiting: EmptyView()
                case .closed: Button("Connect") { asking = true }.glassButton()
                case .open: Button("Disconnect") { model.disconnect() }.glassButton()
                case .connecting: EmptyView()
                }
            }
            Text("Saves the EQ on your earbuds, then lets you change it with ten sliders. At 0 everything sounds as before. Start with small changes and a low volume.")
                .font(.app(.footnote)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let status = model.status {
                Text(status)
                    .font(.app(.footnote, weight: .demiBold))
                    .foregroundStyle(model.isWarning ? Color.orange : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.foreign, model.phase == .open {
                HStack {
                    Button("Put Saved EQ Back") { forcing = true }.glassButton()
                    Button("Keep This EQ") { model.keepForeign() }.glassButton()
                }
                .font(.app(.footnote))
            } else if model.phase == .open {
                GraphicEQSliders(gains: model.gains) { model.set($0, $1) }
            }
            if model.pending, !model.foreign, model.phase != .connecting {
                Button("Restore EQ") { model.restore() }.glassButton()
            }
            restartCheck
            if model.pending || heard[moment] != nil { questions }
        }
        .onDisappear { model.disconnect() }
        .alert("Change the EQ on the earbuds?", isPresented: $asking) {
            Button("Connect") { model.connect() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("FlyEQ saves your EQ first and only writes EQ values within fixed limits. Lowering the bass and putting the EQ back worked on earbuds with this chip, raising bands is new, so a small risk remains. When you are done, tap Restore EQ before you disconnect.")
        }
        .alert("Put the saved EQ back?", isPresented: $forcing) {
            Button("Put Back") { model.restore(force: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces the EQ the earbuds hold now. Only do this if these are the same earbuds you started the test with.")
        }
    }

    @ViewBuilder private var restartCheck: some View {
        switch model.restart {
        case nil where model.phase == .open && model.pending && !model.foreign:
            Button("Check Restart") { heard = heard.filter { !$0.key.contains("restart") && !$0.key.contains("again") }; model.startRestartCheck() }.glassButton().disabled(model.busy)
            Text("Shows whether the earbuds keep the changed EQ when they are switched off.")
                .font(.app(.footnote)).foregroundStyle(.secondary)
        case .waiting:
            Text("Put both earbuds in the case, close it for 10 seconds, take them out and wait until they are connected. Play the same song, answer the question below, and only then tap Check Now.")
                .font(.app(.footnote)).fixedSize(horizontal: false, vertical: true)
            Button("Check Now") { model.finishRestartCheck() }.glassButton()
                .disabled(model.phase != .closed || heard[moment] == nil)
        case .kept:
            result("The earbuds still hold the changed EQ. Listen again and answer below, then tap Send EQ Again and answer once more.")
            if model.phase == .open, model.pending, !model.sentAgain {
                Button("Send EQ Again") { model.sendAgain() }.glassButton()
                    .disabled(model.busy || heard[moment] == nil)
            }
        case .original: result("After the restart the earbuds hold the original EQ again.")
        case .other: result("After the restart the earbuds hold a different EQ.")
        case nil, .checking: EmptyView()
        }
    }

    private func result(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.app(.footnote)).fixedSize(horizontal: false, vertical: true)
    }

    /// The report keeps the answers apart, so it shows at which step the sound changes.
    private var moment: String {
        switch model.restart {
        case nil: "EQ test heard"
        case .waiting, .checking: "EQ test heard after restart, before connecting"
        default: model.sentAgain ? "EQ test heard after sending again" : "EQ test heard after restart, connected"
        }
    }

    @ViewBuilder private var questions: some View {
        Text("How does it sound?").font(.app(.footnote))
        ForEach(Heard.allCases, id: \.self) { choice in
            Button {
                heard[moment] = choice
                model.file([moment: choice.rawValue])
            } label: {
                HStack(spacing: 6) {
                    Text(choice.label)
                    if heard[moment] == choice { Image(systemName: "checkmark") }
                }
                .font(.app(.footnote))
            }
            .glassButton()
        }
        if model.restart != .waiting {
            Text("Now save the report and send it, the result is in it.")
                .font(.app(.footnote)).foregroundStyle(.secondary)
        }
    }
}
#endif
