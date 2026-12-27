#if BES_WRITE_TEST
import Foundation
import RaceKit
import SwiftUI

/// Test builds only (`BES_WRITE_TEST`): the first write to BES2600 earbuds, approved 2026-12-27. The custom EQ is read,
/// backed up, written back exactly as it was and read again. `BES.Guard.checkWriteBack` refuses any other value.
struct BESWriteBackTest: View {
    struct Target {
        /// The name the answers are filed under in the report.
        let name: String?
        let searchName: String?
        let identifiers: [UUID]
        let answers: [String: String]
    }

    enum Sound: String, CaseIterable {
        case same, different, unsure

        var label: String {
            switch self {
            case .same: String(localized: "The Same")
            case .different: String(localized: "Different")
            case .unsure: String(localized: "Not Sure")
            }
        }
    }

    let probe: UnknownDevicesProbe
    let target: Target
    @State private var asking = false
    @State private var running = false
    @State private var outcome: BESReadProbe.WriteBack.Outcome?
    @State private var extra: [String: String] = [:]
    @State private var sound: Sound?
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Text("EQ write test").font(.app(.callout, weight: .demiBold))
                Spacer()
                if running {
                    ProgressView().controlSize(.small)
                } else if outcome == nil {
                    Button("Start") { asking = true }.glassButton()
                }
            }
            Text("Reads the EQ, saves a copy and writes exactly the same values back. Play music while it runs: nothing should change.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let errorText { Text(errorText).font(.app(.footnote)).foregroundStyle(.orange) }
            if let outcome {
                Text(Self.text(outcome))
                    .font(.app(.footnote, weight: .demiBold))
                    .foregroundStyle(outcome == .unchanged ? Color.primary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
                if outcome != .notSent {
                    Text("How does the music sound now?").font(.app(.footnote))
                    HStack(spacing: 8) {
                        ForEach(Sound.allCases, id: \.self) { choice in
                            Button {
                                sound = choice
                                file(["EQ write-back sound": choice.rawValue])
                            } label: {
                                Label(choice.label, systemImage: "checkmark")
                                    .labelStyle(TickedLabel(ticked: sound == choice))
                                    .font(.app(.footnote))
                            }
                            .glassButton()
                        }
                    }
                }
                Text("Now save the report and send it, the result is in it.")
                    .font(.app(.footnote)).foregroundStyle(.secondary)
            }
        }
        .alert("Write the EQ back unchanged?", isPresented: $asking) {
            Button("Write") { Task { await run() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is the first time FlyEQ writes to earbuds with this chip. It sends the command the HBluetooth app uses when you pick an EQ, with the values your earbuds have now. It has not been tried before, so a risk remains. Keep the earbuds connected until it is done.")
        }
    }

    private func run() async {
        running = true
        errorText = nil
        defer { running = false }
        do {
            let result = try await BESReadProbe().writeBackEQ(name: target.searchName, identifiers: target.identifiers) { reply in
                // On the device and in the report before anything is sent.
                let hex = Self.hex(reply)
                UserDefaults.standard.set(hex, forKey: "besEQBackup")
                file(["EQ write-back backup": hex])
                return UserDefaults.standard.string(forKey: "besEQBackup") == hex
            }
            file([
                "EQ write-back result": String(describing: result.outcome),
                "EQ write-back sent": result.sent.map(Self.hex) ?? "nothing",
                "EQ write-back acknowledged": result.accepted.map { $0 ? "yes" : "no" } ?? "unknown",
                "EQ write-back answer": result.answer.map(Self.hex) ?? "no answer",
                "EQ write-back before": result.before.map(Self.hex) ?? "no answer",
                "EQ write-back after": result.after.map(Self.hex) ?? "no answer",
            ])
            outcome = result.outcome
        } catch {
            file(["EQ write-back result": "error: \(error)"])
            errorText = String(localized: "The earbuds could not be reached. Nothing was written.")
        }
    }

    /// Adds to what the read test already put in the report.
    private func file(_ entries: [String: String]) {
        extra.merge(entries) { $1 }
        probe.attachProbe(name: target.name, guess: "bes", probe: target.answers.merging(extra) { $1 })
    }

    private static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02X", $0) }.joined(separator: " ") }

    private static func text(_ outcome: BESReadProbe.WriteBack.Outcome) -> String {
        switch outcome {
        case .notSent: String(localized: "Nothing was written: the EQ could not be read twice in the same way.")
        case .refused: String(localized: "The earbuds refused the command. Their EQ is as before.")
        case .unchanged: String(localized: "Written. The earbuds report the same EQ as before.")
        case .changed: String(localized: "Written, but the earbuds now report a different EQ. Put them in the case for a moment and send the report.")
        case .noReadBack: String(localized: "Written, but the EQ could not be read afterwards. Put the earbuds in the case for a moment and send the report.")
        }
    }
}

private struct TickedLabel: LabelStyle {
    let ticked: Bool
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            if ticked { configuration.icon }
            configuration.title
        }
    }
}
#endif
