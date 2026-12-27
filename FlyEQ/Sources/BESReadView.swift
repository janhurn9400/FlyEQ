import Foundation
import RaceKit
import SwiftUI

/// Read-only BES2600 test over BLE GATT (`BESReadProbe`). Shown when a device with a BES chip is found. Works on
/// iPhone and Mac, unlike the serial-port tests (`HuilianReadSection`). Sends only the five getter frames from
/// `BES.Read`, each one checked by `BES.Guard`; nothing is changed on the earbuds. Approved 2026-12-20; all five were answered by a real pair on 2026-12-26 (issue #13).
struct BESReadSection: View {
    let probe: UnknownDevicesProbe
    @State private var running = false
    @State private var asking = false
    @State private var rows: [(String, String)] = []
    @State private var errorText: String?
    #if BES_WRITE_TEST
    /// Set once the custom EQ could be read: only then is the EQ test offered.
    @State private var readable: BESEQTestTarget?
    #endif

    /// The section appears only once a BES device is in the report. Prefer the one that actually exposes the BES
    /// control service (the scanned control GATT, e.g. "CsPro2 Hyb"), not just any BES-guessed device — the connected
    /// classic-audio side is listed first but doesn't answer the control frames.
    private var device: UnknownDevice? {
        let bes = probe.devices.filter { $0.guess == "bes" }
        return bes.first { BES.canProbe(uuids: ($0.services ?? []).map(\.uuid)) } ?? bes.first
    }

    /// Peripherals the survey already discovered (its picked scan hits, and anything it guessed as BES). The BES
    /// control GATT isn't reachable by a service/name scan, so we hand its identifier to the probe directly.
    private var candidateIdentifiers: [UUID] {
        Array(Set(probe.hits.filter { probe.picked.contains($0.id) || $0.device.guess == "bes" }.map(\.id)))
    }

    var body: some View {
        if let device {
            VStack(alignment: .leading, spacing: 10) {
                Text("Read test over Bluetooth").font(.app(.headline, weight: .demiBold))
                Text("For BES2600 earbuds (HBluetooth app). FlyEQ asks for battery, noise mode and the EQ, nothing else, and writes nothing. Close the HBluetooth app completely first, it can scramble the connection. If there is no answer, put the earbuds in the case for a moment, connect them again and tap Read again.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(device.name ?? String(localized: "BES earbuds")).font(.app(.callout, weight: .demiBold))
                    Spacer()
                    if running {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Read") { asking = true }.glassButton()
                    }
                }
                if running {
                    Text("This can take a minute. Leave FlyEQ open.").font(.app(.footnote)).foregroundStyle(.secondary)
                }
                if let errorText {
                    Text(errorText).font(.app(.footnote)).foregroundStyle(.orange)
                }
                ForEach(rows, id: \.0) { row in
                    LabeledContent(row.0, value: row.1).font(.app(.footnote))
                }
                #if BES_WRITE_TEST
                if let readable, !running { BESEQTestView(probe: probe, target: readable) }
                #endif
            }
            .padding(12)
            .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
            .alert("Run the read test?", isPresented: $asking) {
                Button("Read") { Task { await run(device) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("FlyEQ connects to these earbuds briefly and sends five read commands (battery, noise mode, EQ). Nothing is changed on the earbuds.")
            }
        }
    }

    private func run(_ device: UnknownDevice) async {
        running = true
        errorText = nil
        rows = []
        #if BES_WRITE_TEST
        readable = nil
        #endif
        defer { running = false }
        do {
            #if BES_WRITE_TEST
            let reader = BESReadProbe(masksCommands: true)
            #else
            let reader = BESReadProbe()
            #endif
            let result = try await reader.read(name: device.name, identifiers: candidateIdentifiers)
            var map: [String: String] = [:]
            for answer in result.answers {
                let frameHex = answer.read.frame.map { String(format: "%02X", $0) }.joined(separator: " ")
                let key = "\(answer.read.label) [\(frameHex)]"
                guard let bytes = answer.bytes else {
                    map[key] = "no answer"
                    rows.append((answer.read.label, String(localized: "no answer")))
                    continue
                }
                let hex = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
                let crcNote = answer.crcOK.map { $0 ? " (CRC ✓)" : " (CRC ✗)" } ?? ""
                map[key] = hex + crcNote
                rows.append((answer.read.label, (Self.describe(answer.read, bytes) ?? hex) + crcNote))
            }
            map.merge(Self.connectionNotes(key: result.maskKey, received: reader.received)) { $1 }
            // An answer at all is the strongest hint these really are BES buds that speak this protocol.
            probe.attachProbe(name: result.deviceName ?? device.name, guess: "bes", probe: map)
            #if BES_WRITE_TEST
            let custom = result.answers.first { $0.read == .customEq }?.bytes
            readable = custom.flatMap(BES.parseEQ) == nil ? nil : BESEQTestTarget(
                name: result.deviceName ?? device.name, searchName: device.name, identifiers: candidateIdentifiers, answers: map,
                maskKey: result.maskKey)
            #endif
        } catch BESReadProbe.ProbeError.notFound {
            errorText = String(localized: "No connected earbuds with a BES service were found.")
        } catch BESReadProbe.ProbeError.bluetoothOff {
            errorText = String(localized: "Bluetooth is off.")
        } catch BESReadProbe.ProbeError.unauthorized {
            errorText = String(localized: "Allow FlyEQ to use Bluetooth in System Settings under Privacy & Security.")
        } catch {
            errorText = String(localized: "Bluetooth is not available.")
        }
    }

    /// For the report: whether the connection was masked (`BESChannel`) and the raw bytes behind it.
    static func connectionNotes(key: UInt8, received: [[UInt8]]) -> [String: String] {
        ["Connection masked": key == 0 ? "no key seen" : String(format: "yes, key %02X", key),
         "Received": received.map { $0.map { String(format: "%02X", $0) }.joined(separator: " ") }.joined(separator: " | ")]
    }

    /// Decodes the raw reply where we can; otherwise the caller shows the hex. Battery and EQ.
    static func describe(_ read: BES.Read, _ bytes: [UInt8]) -> String? {
        switch read {
        case .battery: return BES.parseBattery(bytes).map(Self.battery)
        case .normalEq, .customEq: return BES.parseEQ(bytes).map(Self.eq)
        default: return nil
        }
    }

    private static func eq(_ eq: BES.EQ) -> String {
        func number(_ v: Float) -> String { Double(v).formatted(.number.precision(.fractionLength(0...1))) }
        return eq.bands.map { "\(number($0.frequency)) Hz \(number($0.gain)) dB" }.joined(separator: "\n")
    }

    private static func battery(_ b: CloneBattery) -> String {
        func part(_ label: String, _ level: CloneBatteryLevel) -> String {
            guard let pct = level.percent else { return "\(label) –" }
            return "\(label) \(pct)%"
        }
        return [part("L", b.left), part("R", b.right), part(String(localized: "Case"), b.case)]
            .joined(separator: " · ")
    }
}
