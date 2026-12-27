import Foundation
import RaceKit
import SwiftUI

#if !os(macOS)

/// iPhone only: best-effort read test for Huilian earbuds over BLE GATT (`HuilianReadProbe`). The Mac and Android run
/// the same reads over classic SPP, which iOS cannot do; StarFun for iOS very probably uses a GATT channel instead,
/// but which characteristic carries the `C0` frames is unconfirmed. Shown when a Huilian device is in the report. Sends
/// only the four approved getters (`C0 03/05/09/59`), each checked by `Huilian.Guard`; nothing is written. The answers,
/// or "no answer", go into the report. Not yet verified on real Huilian hardware.
struct HuilianBLEReadSection: View {
    let probe: UnknownDevicesProbe
    @State private var running = false
    @State private var asking = false
    @State private var rows: [(String, String)] = []
    @State private var errorText: String?

    private var device: UnknownDevice? { probe.devices.first { $0.guess == "huilian" } }

    var body: some View {
        if let device {
            VStack(alignment: .leading, spacing: 10) {
                Text("Read test over Bluetooth").font(.app(.headline, weight: .demiBold))
                Text("For earbuds without the Airoha channel, e.g. with a Huilian chip (StarFun app). FlyEQ asks for model, firmware, battery and noise control mode, nothing else, and writes nothing. On iPhone this goes over a Bluetooth channel that isn't confirmed for these earbuds yet, so they may simply not answer.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(device.name ?? String(localized: "Huilian earbuds")).font(.app(.callout, weight: .demiBold))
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
                Text("FlyEQ connects to these earbuds briefly and sends four read commands (model, firmware, battery, noise control). Nothing is changed on the earbuds.")
            }
        }
    }

    private func run(_ device: UnknownDevice) async {
        running = true
        errorText = nil
        rows = []
        defer { running = false }
        do {
            let result = try await HuilianReadProbe().read(id: probe.huilianID)
            var map: [String: String] = [:]
            for answer in result.answers {
                // Same key/value shape as the Mac serial-port test, so the report stays identical across platforms.
                let key = String(format: "C0 %02X %@", answer.read.rawValue, answer.read.label)
                guard let payload = answer.payload else {
                    map[key] = "no answer"
                    rows.append((Self.title(answer.read), String(localized: "no answer")))
                    continue
                }
                map[key] = ([0xC0, answer.read.rawValue, UInt8(payload.count)] + payload)
                    .map { String(format: "%02X", $0) }.joined(separator: " ")
                rows.append((Self.title(answer.read), Self.describe(answer.read, payload)))
            }
            // An answer at all is the strongest hint these buds really speak C0 over GATT.
            probe.attachProbe(name: device.name ?? result.deviceName, guess: "huilian", probe: map)
        } catch HuilianReadProbe.ProbeError.notFound {
            errorText = String(localized: "The earbuds didn't answer. Put both in the case, leave the lid open and try again right away.")
        } catch HuilianReadProbe.ProbeError.bluetoothOff {
            errorText = String(localized: "Bluetooth is off.")
        } catch HuilianReadProbe.ProbeError.unauthorized {
            errorText = String(localized: "Allow FlyEQ to use Bluetooth in System Settings under Privacy & Security.")
        } catch {
            errorText = String(localized: "Bluetooth is not available.")
        }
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

#endif
