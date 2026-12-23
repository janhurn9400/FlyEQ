import Foundation
import RaceKit
import SwiftUI

/// Read-only BES2600 test over BLE GATT (`BESReadProbe`). Shown when a device with a BES chip is found. Works on
/// iPhone and Mac, unlike the serial-port tests (`HuilianReadSection`). Sends only the five getter frames from
/// `BES.Read`, each one checked by `BES.Guard`; nothing is changed on the earbuds. Approved 2026-12-20.
struct BESReadSection: View {
    let probe: UnknownDevicesProbe
    @State private var running = false
    @State private var asking = false
    @State private var rows: [(String, String)] = []
    @State private var errorText: String?

    /// The section appears only once a BES device is in the report.
    private var device: UnknownDevice? { probe.devices.first { $0.guess == "bes" } }

    var body: some View {
        if let device {
            VStack(alignment: .leading, spacing: 10) {
                Text("Read test over Bluetooth").font(.app(.headline, weight: .demiBold))
                Text("For BES2600 earbuds (HBluetooth app). FlyEQ asks for battery, noise mode and the EQ, nothing else, and writes nothing. These commands are not yet confirmed on real BES earbuds, so the earbuds may simply not answer.")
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
                if let errorText {
                    Text(errorText).font(.app(.footnote)).foregroundStyle(.orange)
                }
                ForEach(rows, id: \.0) { row in
                    LabeledContent(row.0, value: row.1).font(.app(.footnote))
                }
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
        defer { running = false }
        do {
            let result = try await BESReadProbe().read(name: device.name)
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
            // An answer at all is the strongest hint these really are BES buds that speak this protocol.
            probe.attachProbe(name: result.deviceName ?? device.name, guess: "bes", probe: map)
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

    /// Decodes the raw reply where we can; otherwise the caller shows the hex. Battery only, and unverified.
    static func describe(_ read: BES.Read, _ bytes: [UInt8]) -> String? {
        switch read {
        case .battery: return BES.parseBattery(bytes).map(Self.battery)
        default: return nil
        }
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
