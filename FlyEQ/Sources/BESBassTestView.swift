#if BES_WRITE_TEST
import Foundation
import RaceKit
import SwiftUI

/// Test builds only (`BES_WRITE_TEST`): the first audible EQ change on BES2600 earbuds, approved 2026-12-27. Lowers 60
/// and 100 Hz for ten seconds and puts the saved EQ back (`BESBassTest`). The backup stays on the device until the
/// earbuds report it again, so an interrupted test can be undone later, also after the app was closed.
struct BESBassTestView: View {
    struct Target {
        /// The name the answers are filed under in the report.
        let name: String?
        let searchName: String?
        let identifiers: [UUID]
        let answers: [String: String]
    }

    enum Heard: String, CaseIterable {
        case goneAndBack = "gone and back", goneNotBack = "gone, not back", noChange = "no change", unsure

        var label: String {
            switch self {
            case .goneAndBack: String(localized: "Bass Went Away and Came Back")
            case .goneNotBack: String(localized: "Bass Went Away and Stayed Away")
            case .noChange: String(localized: "I Heard No Change")
            case .unsure: String(localized: "Not Sure")
            }
        }
    }

    enum Phase { case idle, preparing, low, restoring }
    enum Outcome { case notSent, done, valuesDiffer, notRestored, otherEQ }

    let probe: UnknownDevicesProbe
    let target: Target
    @State private var asking = false
    @State private var phase = Phase.idle
    @State private var outcome: Outcome?
    @State private var extra: [String: String] = [:]
    @State private var heard: Heard?
    @State private var errorText: String?
    /// The EQ to put back, as long as the earbuds have not reported it again.
    @AppStorage("besBassTestPending") private var pending = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Text("EQ bass test").font(.app(.callout, weight: .demiBold))
                Spacer()
                if phase != .idle {
                    ProgressView().controlSize(.small)
                } else if !pending.isEmpty {
                    Button("Restore EQ") { Task { await restore() } }.glassButton()
                } else if outcome == nil || outcome == .notSent {
                    Button("Start") { asking = true }.glassButton()
                }
            }
            Text("Saves the EQ, lowers the bass for about 10 seconds and then puts the saved EQ back. Play music with clear bass while it runs.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let status {
                Text(status)
                    .font(.app(.footnote, weight: .demiBold))
                    .foregroundStyle(isWarning ? Color.orange : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let errorText {
                Text(errorText).font(.app(.footnote)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if phase == .idle, let outcome, outcome != .notSent {
                Text("What did you hear?").font(.app(.footnote))
                ForEach(Heard.allCases, id: \.self) { choice in
                    Button {
                        heard = choice
                        file(["EQ bass test heard": choice.rawValue])
                    } label: {
                        HStack(spacing: 6) {
                            Text(choice.label)
                            if heard == choice { Image(systemName: "checkmark") }
                        }
                        .font(.app(.footnote))
                    }
                    .glassButton()
                }
                Text("Now save the report and send it, the result is in it.")
                    .font(.app(.footnote)).foregroundStyle(.secondary)
            }
        }
        .alert("Lower the bass for a moment?", isPresented: $asking) {
            Button("Start") { Task { await run() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("FlyEQ lowers 60 and 100 Hz to −11 dB and puts your EQ back after about 10 seconds. Writing the EQ unchanged already worked on earbuds with this chip, but these are the first changed values, so a small risk remains. Keep FlyEQ open and the earbuds in your ears until it is done.")
        }
    }

    private var status: String? {
        switch phase {
        case .preparing: return String(localized: "Reading and saving the EQ …")
        case .low: return String(localized: "The bass should be low now. Listen!")
        case .restoring: return String(localized: "Putting your EQ back …")
        case .idle: break
        }
        if !pending.isEmpty {
            return String(localized: "Your EQ is not back yet. Connect the earbuds and tap Restore EQ.")
        }
        switch outcome {
        case .notSent: return String(localized: "Nothing was written: the EQ could not be read reliably or does not fit the test.")
        case .done: return String(localized: "Done. The earbuds took the change, and your EQ is back.")
        case .valuesDiffer: return String(localized: "Your EQ is back. The earbuds did not report the lower bass as sent.")
        case .otherEQ: return String(localized: "The earbuds now hold a different EQ. FlyEQ left it as it is.")
        case .notRestored, nil: return nil
        }
    }

    private var isWarning: Bool { phase == .idle && (!pending.isEmpty || outcome != .done) }

    private func run() async {
        guard pending.isEmpty, phase == .idle else { return }
        phase = .preparing
        errorText = nil
        keepAwake(true)
        defer { phase = .idle; keepAwake(false) }
        do {
            let result = try await BESReadProbe().bassTest(name: target.searchName, identifiers: target.identifiers) { reply in
                // On the device and in the report before anything is sent.
                pending = Self.hex(reply)
                file(["EQ bass test backup": Self.hex(reply)])
                return UserDefaults.standard.string(forKey: "besBassTestPending") == Self.hex(reply)
            } lowered: {
                phase = .low
            }
            file([
                "EQ bass test sent": result.sent.map(Self.hex) ?? "nothing",
                "EQ bass test acknowledged": result.accepted.map { $0 ? "yes" : "no" } ?? "unknown",
                "EQ bass test answer": result.answer.map(Self.hex) ?? "no answer",
                "EQ bass test before": result.before.map(Self.hex) ?? "no answer",
                "EQ bass test during": result.during.map(Self.hex) ?? "no answer",
                "EQ bass test restore answer": result.restoreAnswer.map(Self.hex) ?? "no answer",
                "EQ bass test after": result.after.map(Self.hex) ?? "no answer",
                "EQ bass test took values": result.tookValues ? "yes" : "no",
                "EQ bass test restored": result.restored ? "yes" : "no",
            ])
            if result.sent == nil {
                pending = ""
                outcome = .notSent
            } else if result.restored {
                pending = ""
                outcome = result.tookValues ? .done : .valuesDiffer
            } else {
                outcome = .notRestored
                await putBack()   // one more try, on a new connection
                if pending.isEmpty, outcome == .notRestored { outcome = result.tookValues ? .done : .valuesDiffer }
            }
        } catch {
            file(["EQ bass test error": "\(error)"])
            errorText = String(localized: "The earbuds could not be reached.")
        }
    }

    private func restore() async {
        guard phase == .idle else { return }
        errorText = nil
        keepAwake(true)
        defer { phase = .idle; keepAwake(false) }
        await putBack()
        if pending.isEmpty, outcome == nil || outcome == .notRestored { outcome = .valuesDiffer }
    }

    /// Clears `pending` once the earbuds report the saved EQ, or hold one that is not from this test.
    private func putBack() async {
        phase = .restoring
        guard let backup = Self.bytes(pending) else { return }
        do {
            let result = try await BESReadProbe().restoreEQ(name: target.searchName, identifiers: target.identifiers, to: backup)
            file(["EQ bass test restore again": String(describing: result)])
            switch result {
            case .restored: pending = ""
            case .otherEQ: pending = ""; outcome = .otherEQ
            case .unreadable, .failed: errorText = String(localized: "That did not work. Put the earbuds in the case for a moment, connect them again and tap Restore EQ. Picking your EQ in the HBluetooth app works too.")
            }
        } catch {
            file(["EQ bass test restore again": "error: \(error)"])
            errorText = String(localized: "The earbuds could not be reached.")
        }
    }

    /// Adds to what the read test already put in the report.
    private func file(_ entries: [String: String]) {
        extra.merge(entries) { $1 }
        probe.attachProbe(name: target.name, guess: "bes", probe: target.answers.merging(extra) { $1 })
    }

    private func keepAwake(_ on: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = on
        #endif
    }

    private static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02X", $0) }.joined(separator: " ") }

    private static func bytes(_ hex: String) -> [UInt8]? {
        let parts = hex.split(separator: " ")
        let bytes = parts.compactMap { UInt8($0, radix: 16) }
        return bytes.isEmpty || bytes.count != parts.count ? nil : bytes
    }
}
#endif
