import RaceKit
import SwiftUI

#if os(macOS)

/// Mac only: one serial-port read test for AirPods-style clones without the Airoha channel, in the unknown earbuds
/// report. A Huilian chip and a Bluetrum chip (Pro 3 SE / XiaoBai) can't be told apart from the serial port alone —
/// both use SPP `0x1101` — so instead of making the user pick the right test, a tap probes both: it sends the
/// Bluetrum ASCII queries first and, only if the `EQ?#` handshake doesn't answer, the Huilian `C0` reads, then
/// identifies the chip from whichever replied. Every frame passes its family's guard; the FOT/OTA magic is never
/// sent and nothing is written. The answers and the identified chip go into the report.
struct ClassicReadSection: View {
    let probe: UnknownDevicesProbe
    @State private var devices: [ClassicSPP.Device] = []
    @State private var checked = false
    @State private var running: String?
    @State private var results: [String: Result] = [:]
    @State private var asking: ClassicSPP.Device?
    /// One write at a time: both Bluetrum tests use the same serial port.
    @State private var writing = false

    struct Result {
        /// "xiaobai", "huilian", or nil when neither protocol answered.
        var chip: String?
        var rows: [(String, String)] = []
        var error: String?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Read test over the serial port").font(.app(.headline, weight: .demiBold))
            Text("For earbuds without the Airoha channel — a Huilian or a Bluetrum chip (Pro 3 SE / XiaoBai). FlyEQ can't tell those apart from the serial port alone, so it tries both read protocols, identifies the chip from what answers, and writes nothing. The Bluetrum part is ported from AirReps Studio.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                devices = ClassicSPP.connectedDevices().filter(\.huilianCandidate)
                checked = true
            } label: {
                Label("Find connected earbuds with a serial port", systemImage: "cable.connector")
                    .oneLine().frame(maxWidth: .infinity)
            }
            .glassButton()
            .disabled(running != nil)
            if checked, devices.isEmpty {
                Text("No connected device offers a serial port without the Airoha channel. The earbuds need to be connected to this Mac.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            }
            if devices.count > 1 {
                Label("More than one pair is connected. Each is read on its own — match a result to the earbuds by the name above it, not to whichever pair you meant to test.", systemImage: "exclamationmark.triangle")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(devices) { device in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name).font(.app(.callout, weight: .demiBold))
                            if let chip = results[device.id]?.chip {
                                Text(chip == "xiaobai"
                                     ? String(localized: "Bluetrum (XiaoBai) answered")
                                     : String(localized: "Huilian answered"))
                                    .font(.app(.caption)).foregroundStyle(AppColor.good)
                            } else if results[device.id] != nil {
                                Text("Neither protocol answered")
                                    .font(.app(.caption)).foregroundStyle(.secondary)
                            } else if device.looksLikeHuilian {
                                Text("AirPods emulation found — the chip is identified when you read")
                                    .font(.app(.caption)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if running == device.id {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Read") { asking = device }
                                .glassButton()
                                .disabled(running != nil)
                        }
                    }
                    if let result = results[device.id] {
                        if let error = result.error {
                            Text(error).font(.app(.footnote)).foregroundStyle(.orange)
                        }
                        ForEach(result.rows, id: \.0) { row in
                            LabeledContent(row.0, value: row.1).font(.app(.footnote))
                        }
                    }
                    if results[device.id]?.chip == "xiaobai" {
                        BluetrumAncTest(device: device, probe: probe, writing: $writing)
                        BluetrumEQTest(device: device, probe: probe, writing: $writing)
                    } else if results[device.id]?.chip == "huilian" {
                        HuilianNoiseTest(device: device, probe: probe)
                    }
                }
                .padding(12)
                .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
            }
        }
        .alert("Run the read test?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
               presenting: asking) { device in
            Button("Read") { Task { await run(device) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("FlyEQ opens the serial port of these earbuds briefly and sends only read commands, for both chip families until one answers. Nothing is changed on the earbuds.")
        }
    }

    private func run(_ device: ClassicSPP.Device) async {
        running = device.id
        defer { running = nil }
        var result = Result()
        var entry = UnknownDevice(name: device.name, source: "classic", connected: true, uuids: device.uuids)
        var probeMap: [String: String] = [:]
        do {
            // 1. Bluetrum first: short ASCII queries. `EQ?#` is the handshake; a valid CRC reply identifies the chip,
            //    and then we never send the Huilian `C0` frames to it.
            let bluetrum = try await ClassicSPP.bluetrumReads(device)
            var bluetrumRows: [(String, String)] = []
            for (read, payload) in bluetrum {
                let key = "\(String(decoding: read.frame, as: UTF8.self)) \(read.label)"
                if let payload {
                    let hex = payload.map { String(format: "%02X", $0) }.joined(separator: " ")
                    probeMap[key] = hex
                    bluetrumRows.append((read.label, Bluetrum.describe(read, payload) ?? hex))
                } else {
                    probeMap[key] = "no answer"
                    bluetrumRows.append((read.label, String(localized: "no answer")))
                }
            }
            let eqReply = bluetrum.first { $0.0 == .eqCaps }?.1
            let isBluetrum = eqReply.flatMap(Bluetrum.parseEqCaps) != nil
            if isBluetrum {
                result.chip = "xiaobai"
                entry.guess = "xiaobai"
                result.rows = bluetrumRows
            } else {
                // 2. No Bluetrum handshake — try the Huilian `C0` reads. Huilian ignores the ASCII frames above
                //    (its framing starts with `0xC0`), so sending them first does nothing to a Huilian device.
                var huilianRows: [(String, String)] = []
                let huilian = try await ClassicSPP.huilianReads(device)
                for (read, payload) in huilian {
                    let key = String(format: "C0 %02X %@", read.rawValue, read.label)
                    if let payload {
                        probeMap[key] = ([0xC0, read.rawValue, UInt8(payload.count)] + payload)
                            .map { String(format: "%02X", $0) }.joined(separator: " ")
                        huilianRows.append((Self.huilianTitle(read), Self.huilianDescribe(read, payload)))
                    } else {
                        probeMap[key] = "no answer"
                        huilianRows.append((Self.huilianTitle(read), String(localized: "no answer")))
                    }
                }
                // An answer at all is the strongest hint: other devices ignore `C0` frames.
                if huilian.contains(where: { $0.1 != nil }) {
                    result.chip = "huilian"
                    entry.guess = "huilian"
                }
                result.rows = huilianRows
            }
            entry.probe = probeMap
        } catch {
            result.error = error.localizedDescription
            entry.probe = probeMap.isEmpty ? ["SPP": "could not connect: \(error.localizedDescription)"] : probeMap
        }
        results[device.id] = result
        probe.addClassic(entry)
    }

    static func huilianTitle(_ read: Huilian.Read) -> String {
        switch read {
        case .model: String(localized: "Model")
        case .firmware: String(localized: "Firmware")
        case .battery: String(localized: "Battery")
        case .noiseMode: String(localized: "Noise control")
        }
    }

    static func huilianDescribe(_ read: Huilian.Read, _ payload: [UInt8]) -> String {
        let hex = payload.map { String(format: "%02X", $0) }.joined(separator: " ")
        switch read {
        case .model, .firmware: return Huilian.text(payload) ?? hex
        case .battery: return Huilian.battery(payload).map(CloneStatusText.battery) ?? hex
        case .noiseMode: return Huilian.noiseMode(payload).map(CloneStatusText.noise) ?? hex
        }
    }
}

/// Mac only: "Check for HR build" for connected Airoha buds that FlyEQ can't control (chip AB1562/AB1563, not
/// verified). Sends exactly `AT+CB` on the serial port and shows the status read only.
struct HRCheckRow: View {
    @Environment(AppModel.self) private var model
    @State private var running = false
    @State private var asking = false
    @State private var error: String?
    /// The classic device found by the HR check, reused for the noise-control write test.
    @State private var hrDevice: ClassicSPP.Device?
    @State private var noiseRunning: HRBuild.NoiseSet?
    @State private var noiseAsking: HRBuild.NoiseSet?
    @State private var noiseResults: [HRBuild.NoiseSet: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                asking = true
            } label: {
                HStack {
                    Text("Check for HR build …")
                    if running { Spacer(); ProgressView().controlSize(.small) }
                }
            }
            .disabled(running)
            if let error {
                Text(error).font(.app(.footnote)).foregroundStyle(.orange)
            }
            if let status = model.hrStatus {
                if status.isHR {
                    Label("HR build detected (BullSuper app). FlyEQ shows its status and can set the noise mode (experimental).",
                          systemImage: "info.circle")
                        .font(.app(.footnote))
                        .foregroundStyle(.orange)
                    ForEach(CloneStatusText.rows(status), id: \.0) { row in
                        LabeledContent(row.0, value: row.1).font(.app(.footnote))
                    }
                    if hrDevice != nil, status.hasNoiseSelection != false {
                        hrNoiseTest
                    }
                } else {
                    Text("No HR answer: these are probably not an HR build.")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .alert("Check for HR build?", isPresented: $asking) {
            Button("Check") { Task { await run() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("FlyEQ opens the serial port of the earbuds briefly and sends one read command (AT+CB). Nothing is changed on the earbuds. The answer goes into the diagnostics report, without serial numbers.")
        }
        .alert("Change the noise mode?",
               isPresented: Binding(get: { noiseAsking != nil }, set: { if !$0 { noiseAsking = nil } }),
               presenting: noiseAsking) { mode in
            Button("Set \(mode.label)") { Task { await runNoise(mode) } }
            Button("Cancel", role: .cancel) {}
        } message: { mode in
            Text("FlyEQ sends the approved HR noise write (AT+CE=\(mode.rawValue), \(mode.label)). It changes the live noise mode on the earbuds; nothing is stored permanently.")
        }
    }

    @ViewBuilder private var hrNoiseTest: some View {
        Divider().padding(.vertical, 2)
        Text("Noise control test (this writes to the earbuds)")
            .font(.app(.caption, weight: .demiBold))
            .foregroundStyle(.orange)
        Text("Sends AT+CE and changes the live noise mode, then reads it back. Listen after each — does it switch?")
            .font(.app(.caption))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 8) {
            ForEach(HRBuild.NoiseSet.allCases, id: \.self) { mode in
                Button {
                    noiseAsking = mode
                } label: {
                    if noiseRunning == mode {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(mode.label).font(.app(.caption))
                    }
                }
                .glassButton()
                .disabled(noiseRunning != nil)
            }
        }
        ForEach(HRBuild.NoiseSet.allCases, id: \.self) { mode in
            if let value = noiseResults[mode] {
                LabeledContent(mode.label, value: value).font(.app(.caption))
            }
        }
    }

    private func run() async {
        running = true
        error = nil
        defer { running = false }
        let candidates = ClassicSPP.connectedDevices().filter(\.hrCandidate)
        // FlyEQ talks to the buds over GATT and knows no address; pick the classic device by name, else the only one.
        guard let device = candidates.first(where: { $0.name == model.deviceName }) ?? (candidates.count == 1 ? candidates[0] : nil)
        else {
            error = candidates.isEmpty
                ? String(localized: "No connected earbuds offer a serial port next to the Airoha channel.")
                : String(localized: "Several earbuds are connected. Leave only these connected and check again.")
            return
        }
        do {
            model.hrStatus = try await ClassicSPP.hrStatus(device)
            hrDevice = device
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func runNoise(_ mode: HRBuild.NoiseSet) async {
        guard let device = hrDevice else { return }
        noiseRunning = mode
        defer { noiseRunning = nil }
        let label: String
        do {
            let readBack = try await ClassicSPP.hrSetNoise(device, mode)
            if let code = readBack, let m = HRBuild.noiseMode(code) {
                label = String(localized: "sent · read-back: \(CloneStatusText.noise(m))")
                if var s = model.hrStatus { s.keys["CE"] = "\(code)"; model.hrStatus = s }
            } else {
                label = String(localized: "sent · no read-back")
            }
        } catch {
            label = error.localizedDescription
        }
        noiseResults[mode] = label
        if var s = model.hrStatus { s.keys["CE-write \(mode.rawValue)"] = label; model.hrStatus = s }
    }
}

/// Mac only: the approved Bluetrum noise-control write test, shown once the read identified a Bluetrum chip. Each
/// button sends one approved ANC frame (off / ANC / transparency) after a confirmation, shows the `Y` ACK and records
/// the result in the report. Bluetrum has no mode read-back, so the tester confirms the change by ear and leaves the
/// earbuds on their preferred mode at the end. Ported from AirReps Studio, confirmed on a real Pro 3 SE 2026-12-29.
private struct BluetrumAncTest: View {
    let device: ClassicSPP.Device
    let probe: UnknownDevicesProbe
    @Binding var writing: Bool
    @State private var running: Bluetrum.AncMode?
    @State private var asking: Bluetrum.AncMode?
    @State private var results: [Bluetrum.AncMode: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.vertical, 2)
            Text("Noise control test (this writes to the earbuds)")
                .font(.app(.caption, weight: .demiBold))
                .foregroundStyle(.orange)
            Text("Sends the approved noise-control command and changes the live mode (RAM only, no reboot). Listen after each — does the mode switch? There is no way to read the mode back, so set it to your preferred mode at the end.")
                .font(.app(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(Bluetrum.AncMode.allCases, id: \.self) { mode in
                    Button {
                        asking = mode
                    } label: {
                        if running == mode {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(mode.label).font(.app(.caption))
                        }
                    }
                    .glassButton()
                    .disabled(writing)
                }
            }
            ForEach(Bluetrum.AncMode.allCases, id: \.self) { mode in
                if let value = results[mode] {
                    LabeledContent(mode.label, value: value).font(.app(.caption))
                }
            }
        }
        .alert("Change the noise mode?",
               isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
               presenting: asking) { mode in
            Button("Set \(mode.label)") { Task { await run(mode) } }
            Button("Cancel", role: .cancel) {}
        } message: { mode in
            Text("FlyEQ sends the approved ANC write for \(mode.label). It changes the live noise mode on the earbuds; nothing is stored permanently.")
        }
    }

    private func run(_ mode: Bluetrum.AncMode) async {
        running = mode
        writing = true
        defer { running = nil; writing = false }
        let outcome = await BluetrumWriteOutcome { try await ClassicSPP.bluetrumSetAnc(device, mode) }
        results[mode] = outcome.label
        probe.mergeClassicProbe(name: device.name, ["ANC-write \(mode.rawValue)": outcome.report])
    }
}

/// What a Bluetrum write came back with: the line on screen and the one in the report, which is always English and
/// keeps the raw answer while no ACK was found.
@MainActor
private struct BluetrumWriteOutcome {
    let label: String
    let report: String

    init(_ write: @MainActor () async throws -> (ack: Int?, raw: [UInt8])) async {
        do {
            let (ack, raw) = try await write()
            if let err = ack {
                label = err == 0 ? String(localized: "sent · ACK OK") : String(localized: "sent · ACK error \(err)")
                report = err == 0 ? "sent · ACK OK" : "sent · ACK error \(err)"
            } else {
                label = String(localized: "sent · no ACK")
                let hex = raw.prefix(512).map { String(format: "%02X", $0) }.joined(separator: " ")
                report = "sent · no ACK" + (hex.isEmpty ? " · no bytes" : " · " + hex)
            }
        } catch {
            label = error.localizedDescription
            report = "failed: \((error as NSError).domain) \((error as NSError).code)"
        }
    }
}

/// Mac only: the approved Bluetrum EQ test (2026-12-29), below the noise-control test. Three fixed settings, each sent
/// after a confirmation, then three questions whose answers go into the report: these earbuds can't report the curve
/// that plays, so only the listener knows whether it worked, whether "Neutral" is the original sound and whether the
/// EQ outlasts the case (ten seconds did not clear it, tester report 2026-12-29).
private struct BluetrumEQTest: View {
    let device: ClassicSPP.Device
    let probe: UnknownDevicesProbe
    @Binding var writing: Bool
    @State private var running: Bluetrum.EQTest?
    @State private var asking: Bluetrum.EQTest?
    @State private var results: [Bluetrum.EQTest: String] = [:]
    @State private var bassChanged: Answer?
    @State private var neutralIsOriginal: Answer?
    @State private var keptInCase: Answer?

    enum Answer: String, CaseIterable {
        case yes, no, notSure = "not sure"

        var label: LocalizedStringKey {
            switch self {
            case .yes: "Yes"
            case .no: "No"
            case .notSure: "Not sure"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.vertical, 2)
            Text("EQ test (this writes to the earbuds)")
                .font(.app(.caption, weight: .demiBold))
                .foregroundStyle(.orange)
            note("Play music with some bass at a moderate volume and compare “More Bass” with “Less Bass”. Both play a little quieter than usual. “Neutral” plays a flat EQ and may not be the original sound, which FlyEQ can't read.")
            HStack(spacing: 8) {
                ForEach(Bluetrum.EQTest.allCases, id: \.self) { step in
                    Button {
                        asking = step
                    } label: {
                        if running == step {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(Self.title(step)).font(.app(.caption))
                        }
                    }
                    .glassButton()
                    .disabled(writing)
                }
            }
            ForEach(Bluetrum.EQTest.allCases, id: \.self) { step in
                if let value = results[step] {
                    LabeledContent(Self.title(step), value: value).font(.app(.caption))
                }
            }
            if !results.isEmpty {
                question("Could you hear the bass change?", $bassChanged, key: "EQ-answer bass changed")
                question("Does “Neutral” sound like before the test?", $neutralIsOriginal, key: "EQ-answer neutral like original")
                note("Last step: set “More Bass” once more, leave both earbuds in the closed case for ten minutes, then connect them and play the same music. Set “Neutral” when you are done.")
                question("Is the extra bass still there?", $keptInCase, key: "EQ-answer more bass kept after 10 min in case")
            }
        }
        .animation(.smooth, value: results)
        .alert("Change the EQ for this test?",
               isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
               presenting: asking) { step in
            Button("Set \(Self.title(step))") { Task { await run(step) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("FlyEQ sends one fixed EQ setting. It can stay on after the earbuds were in the case, and FlyEQ can't read the original sound to put it back. The sound changes right away, so keep the volume moderate.")
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.app(.caption))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func question(_ text: LocalizedStringKey, _ answer: Binding<Answer?>, key: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text).font(.app(.caption, weight: .demiBold))
            Picker(text, selection: answer) {
                ForEach(Answer.allCases, id: \.self) { Text($0.label).tag(Answer?.some($0)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .onChange(of: answer.wrappedValue) { _, new in
            if let new { probe.mergeClassicProbe(name: device.name, [key: new.rawValue]) }
        }
    }

    private static func title(_ step: Bluetrum.EQTest) -> String {
        switch step {
        case .moreBass: String(localized: "More Bass")
        case .lessBass: String(localized: "Less Bass")
        case .neutral: String(localized: "Neutral")
        }
    }

    private func run(_ step: Bluetrum.EQTest) async {
        running = step
        writing = true
        defer { running = nil; writing = false }
        let outcome = await BluetrumWriteOutcome { try await ClassicSPP.bluetrumSetEQ(device, step) }
        results[step] = outcome.label
        probe.mergeClassicProbe(name: device.name, ["EQ-write \(step.rawValue)": outcome.report])
    }
}

/// Mac only: the approved Huilian noise-control write test, shown once the read identified a Huilian chip. Each button
/// sends the anti-clone handshake frame (blind) and one approved `C0 69 01 <code>` frame after a confirmation, reads
/// back `C0 59` and records the result. Set codes differ from the read mapping, so the read-back is the confirmation.
/// Ported from AirReps Studio / StarFun; first on-hardware test of a Huilian write.
private struct HuilianNoiseTest: View {
    let device: ClassicSPP.Device
    let probe: UnknownDevicesProbe
    @State private var running: Huilian.NoiseSet?
    @State private var asking: Huilian.NoiseSet?
    @State private var results: [Huilian.NoiseSet: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.vertical, 2)
            Text("Noise control test (this writes to the earbuds)")
                .font(.app(.caption, weight: .demiBold))
                .foregroundStyle(.orange)
            Text("Sends the approved noise-control command and changes the live mode. The app verifies the buds with an anti-clone handshake; FlyEQ sends that frame blind (no decoding). Listen after each — does it switch? The read-back shows what the buds report.")
                .font(.app(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(Huilian.NoiseSet.allCases, id: \.self) { mode in
                    Button {
                        asking = mode
                    } label: {
                        if running == mode {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(mode.label).font(.app(.caption))
                        }
                    }
                    .glassButton()
                    .disabled(running != nil)
                }
            }
            ForEach(Huilian.NoiseSet.allCases, id: \.self) { mode in
                if let value = results[mode] {
                    LabeledContent(mode.label, value: value).font(.app(.caption))
                }
            }
        }
        .alert("Change the noise mode?",
               isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
               presenting: asking) { mode in
            Button("Set \(mode.label)") { Task { await run(mode) } }
            Button("Cancel", role: .cancel) {}
        } message: { mode in
            Text("FlyEQ sends the approved noise write for \(mode.label). It changes the live noise mode on the earbuds; nothing is stored permanently.")
        }
    }

    private func run(_ mode: Huilian.NoiseSet) async {
        running = mode
        defer { running = nil }
        let label: String
        do {
            let readBack = try await ClassicSPP.huilianSetNoise(device, mode)
            if let m = readBack {
                label = String(localized: "sent · read-back: \(CloneStatusText.noise(m))")
            } else {
                label = String(localized: "sent · no read-back")
            }
        } catch {
            label = error.localizedDescription
        }
        results[mode] = label
        probe.mergeClassicProbe(name: device.name, ["noise-write \(mode.rawValue)": label])
    }
}
#endif

/// Readable values for the clone read tests (both platforms, so the strings stay in one place).
enum CloneStatusText {
    static func level(_ l: CloneBatteryLevel) -> String {
        guard let p = l.percent else { return "–" }
        return l.charging ? String(localized: "\(p) % (charging)") : "\(p) %"
    }

    static func battery(_ b: CloneBattery) -> String {
        String(localized: "L \(level(b.left)), R \(level(b.right)), Case \(level(b.case))")
    }

    static func noise(_ m: CloneNoiseMode) -> String {
        switch m {
        case .off: String(localized: "Off")
        case .anc: String(localized: "Noise Cancellation")
        case .transparency: String(localized: "Transparency")
        case .adaptive: String(localized: "Adaptive")
        }
    }

    static func rows(_ s: HRBuild.Status) -> [(String, String)] {
        var rows: [(String, String)] = []
        if let v = s.version { rows.append((String(localized: "Version"), v)) }
        if let b = s.battery { rows.append((String(localized: "Battery"), battery(b))) }
        if let n = s.noiseMode, s.hasNoiseSelection != false { rows.append((String(localized: "Noise control"), noise(n))) }
        if let e = s.eqPreset { rows.append((String(localized: "EQ preset"), HRBuild.eqPresetNames[e])) }
        if let ver = s.keys["VER"] { rows.append((String(localized: "Firmware"), ver)) }
        return rows
    }
}
