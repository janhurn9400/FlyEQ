import RaceKit
import SwiftUI

#if os(macOS)

/// Mac only: the read test for Huilian earbuds over classic SPP, in the unknown earbuds report. Lists the connected
/// devices with SPP but without the Airoha channel; a tap runs the four approved reads (model, firmware, battery,
/// noise mode) and shows what came back. Nothing is written. The answers go into the report.
struct HuilianReadSection: View {
    let probe: UnknownDevicesProbe
    @State private var devices: [ClassicSPP.Device] = []
    @State private var checked = false
    @State private var running: String?
    @State private var results: [String: HuilianResult] = [:]
    @State private var asking: ClassicSPP.Device?

    struct HuilianResult {
        var rows: [(String, String)] = []
        var error: String?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Read test over the serial port").font(.app(.headline, weight: .demiBold))
            Text("For earbuds without the Airoha channel, e.g. with a Huilian chip. FlyEQ asks for model, firmware, battery and noise control mode, nothing else, and writes nothing.")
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
                Text("No connected device offers a serial port without the Airoha channel.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            }
            ForEach(devices) { device in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name).font(.app(.callout, weight: .demiBold))
                            if device.looksLikeHuilian {
                                Text("Probably Huilian (AirPods emulation found)")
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
            Text("FlyEQ opens the serial port of these earbuds briefly and sends four read commands. Nothing is changed on the earbuds.")
        }
    }

    private func run(_ device: ClassicSPP.Device) async {
        running = device.id
        defer { running = nil }
        var result = HuilianResult()
        var entry = UnknownDevice(name: device.name, source: "classic", connected: true, uuids: device.uuids)
        entry.guess = device.looksLikeHuilian ? "huilian" : nil
        do {
            let answers = try await ClassicSPP.huilianReads(device)
            var probeMap: [String: String] = [:]
            for (read, payload) in answers {
                let key = String(format: "C0 %02X %@", read.rawValue, read.label)
                guard let payload else {
                    probeMap[key] = "no answer"
                    result.rows.append((Self.title(read), String(localized: "no answer")))
                    continue
                }
                probeMap[key] = ([0xC0, read.rawValue, UInt8(payload.count)] + payload)
                    .map { String(format: "%02X", $0) }.joined(separator: " ")
                result.rows.append((Self.title(read), Self.describe(read, payload)))
            }
            entry.probe = probeMap
            // An answer at all is the strongest hint: other devices ignore `C0` frames.
            if answers.contains(where: { $0.1 != nil }) { entry.guess = "huilian" }
        } catch {
            result.error = error.localizedDescription
            entry.probe = ["SPP": "could not connect: \(error.localizedDescription)"]
        }
        results[device.id] = result
        probe.addClassic(entry)
    }

    static func title(_ read: Huilian.Read) -> String {
        switch read {
        case .model: String(localized: "Model")
        case .firmware: String(localized: "Firmware")
        case .battery: String(localized: "Battery")
        case .noiseMode: String(localized: "Noise control")
        }
    }

    static func describe(_ read: Huilian.Read, _ payload: [UInt8]) -> String {
        let hex = payload.map { String(format: "%02X", $0) }.joined(separator: " ")
        switch read {
        case .model, .firmware: return Huilian.text(payload) ?? hex
        case .battery: return Huilian.battery(payload).map(CloneStatusText.battery) ?? hex
        case .noiseMode: return Huilian.noiseMode(payload).map(CloneStatusText.noise) ?? hex
        }
    }
}

/// Mac only: the read test for Bluetrum earbuds (Pro 3 SE / XiaoBai, issue #11) over classic SPP, in the unknown
/// earbuds report. Shown when the GATT survey recognised a XiaoBai device. Lists connected devices with SPP but
/// without the Airoha channel; a tap sends the four ASCII read queries (EQ, noise control, DRC, call mic) and shows
/// what came back. The FOT/OTA magic is never sent and nothing is written. The answers go into the report.
struct BluetrumReadSection: View {
    let probe: UnknownDevicesProbe
    @State private var devices: [ClassicSPP.Device] = []
    @State private var checked = false
    @State private var running: String?
    @State private var results: [String: Result] = [:]
    @State private var asking: ClassicSPP.Device?

    struct Result {
        var rows: [(String, String)] = []
        var error: String?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Read test for the Pro 3 SE").font(.app(.headline, weight: .demiBold))
            Text("For Pro 3 SE / XiaoBai earbuds (Bluetrum chip). FlyEQ asks over the serial port what the EQ, noise control, dynamic range and call microphone look like, nothing else, and writes nothing. Ported from AirReps Studio and not yet tested on these earbuds.")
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
                Text("No connected device offers a serial port. The Pro 3 SE needs to be connected to this Mac.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            }
            ForEach(devices) { device in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(device.name).font(.app(.callout, weight: .demiBold))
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
            Text("FlyEQ opens the serial port of these earbuds briefly and sends four read commands. Nothing is changed on the earbuds.")
        }
    }

    private func run(_ device: ClassicSPP.Device) async {
        running = device.id
        defer { running = nil }
        var result = Result()
        var entry = UnknownDevice(name: device.name, source: "classic", connected: true, uuids: device.uuids)
        entry.guess = "xiaobai"
        do {
            let answers = try await ClassicSPP.bluetrumReads(device)
            var probeMap: [String: String] = [:]
            for (read, payload) in answers {
                let query = String(decoding: read.frame, as: UTF8.self)
                let key = "\(query) \(read.label)"
                guard let payload else {
                    probeMap[key] = "no answer"
                    result.rows.append((read.label, String(localized: "no answer")))
                    continue
                }
                probeMap[key] = payload.map { String(format: "%02X", $0) }.joined(separator: " ")
                let hex = probeMap[key]!
                result.rows.append((read.label, Bluetrum.describe(read, payload) ?? hex))
            }
            entry.probe = probeMap
        } catch {
            result.error = error.localizedDescription
            entry.probe = ["SPP": "could not connect: \(error.localizedDescription)"]
        }
        results[device.id] = result
        probe.addClassic(entry)
    }
}

/// Mac only: "Check for HR build" for connected Airoha buds that FlyEQ can't control (chip AB1562/AB1563, not
/// verified). Sends exactly `AT+CB` on the serial port and shows the status read only.
struct HRCheckRow: View {
    @Environment(AppModel.self) private var model
    @State private var running = false
    @State private var asking = false
    @State private var error: String?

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
                    Label("HR build detected (BullSuper app). FlyEQ can only show its status for now.",
                          systemImage: "info.circle")
                        .font(.app(.footnote))
                        .foregroundStyle(.orange)
                    ForEach(CloneStatusText.rows(status), id: \.0) { row in
                        LabeledContent(row.0, value: row.1).font(.app(.footnote))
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
        } catch {
            self.error = error.localizedDescription
        }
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
