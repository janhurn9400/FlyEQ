import Foundation
import Observation
import RaceKit
import SwiftUI

/// Collects the report for earbuds without RACE (read only, see `GATTSurvey`). Every Bluetooth step is started by
/// the user: the connected check and the scan are buttons, and only scanned devices the user picks are inspected.
@MainActor
@Observable
final class UnknownDevicesProbe {
    enum Busy { case connected, scanning, inspecting }

    @ObservationIgnored private let survey = GATTSurvey()
    private(set) var connected: [UnknownDevice] = []
    private(set) var checkedConnected = false
    private(set) var hits: [GATTSurvey.ScanHit] = []
    private(set) var scanned = false
    var picked: Set<UUID> = []
    private(set) var inspected: [UnknownDevice] = []
    private(set) var busy: Busy?
    private(set) var errorMessage: String?
    var earbuds = ""

    func checkConnected() async {
        await run(.connected) {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-demoHuilian") {
                try? await Task.sleep(for: .seconds(1))
                connected = [Self.demoHuilian]
                checkedConnected = true
                return
            }
            #endif
            connected = try await survey.connectedDevices()
            checkedConnected = true
        }
    }

    func scan() async {
        await run(.scanning) {
            hits = try await survey.scan(seconds: 10)
            picked = picked.filter { id in hits.contains { $0.id == id } }
            scanned = true
        }
    }

    func inspectPicked() async {
        let ids = hits.map(\.id).filter(picked.contains)
        await run(.inspecting) {
            inspected = await survey.inspect(ids)
        }
    }

    #if DEBUG
    /// Debug only (`-demoHuilian`): simulated Huilian earbuds as the GATT survey would list them, with the StarFun
    /// service, to check the "Huilian earbuds detected" path without hardware. No Bluetooth involved.
    static var demoHuilian: UnknownDevice {
        var d = UnknownDevice(name: "H3Pro Max3 (Demo)", source: "connected", connected: true)
        d.services = [
            GATTService(uuid: UnknownDevice.normalizedUUID("180A"), primary: true, characteristics: [
                GATTCharacteristic(uuid: UnknownDevice.normalizedUUID("2A29"), properties: ["read"]),
            ]),
            GATTService(uuid: UnknownDevice.normalizedUUID("FFF0"), primary: true, characteristics: [
                GATTCharacteristic(uuid: UnknownDevice.normalizedUUID("FFF1"), properties: ["writeWithoutResponse", "write"]),
                GATTCharacteristic(uuid: UnknownDevice.normalizedUUID("FFF2"), properties: ["read", "notify"]),
                GATTCharacteristic(uuid: UnknownDevice.normalizedUUID("FFF3"), properties: ["notify"]),
            ]),
            GATTService(uuid: UnknownDevice.starFunService, primary: true, characteristics: []),
        ]
        d.deviceInfo = ["manufacturer": "Huilian (Demo)"]
        d.guess = UnknownDevice.gattGuess(services: d.services)
        return d
    }
    #endif

    var devices: [UnknownDevice] { connected + inspected }
    var hasContent: Bool { checkedConnected || !inspected.isEmpty }

    func report() -> Diagnostics {
        var methods: [String] = []
        if checkedConnected { methods.append("connected") }
        if !inspected.isEmpty { methods.append("scan") }
        let note = earbuds.trimmingCharacters(in: .whitespacesAndNewlines)
        let report = UnknownDevicesReport(methods: methods, devices: devices, earbuds: note.isEmpty ? nil : note)
        var diagnostics = Diagnostics(unknownDevices: report, created: Date(), platform: Self.platform)
        if devices.contains(where: { $0.guess == "huilian" }) { diagnostics.model = ModelPicker.report(key: "huilian") }
        return diagnostics
    }

    func document() -> DiagnosticsDocument? {
        let diagnostics = report()
        guard let data = try? diagnostics.jsonData() else { return nil }
        return DiagnosticsDocument(data: data, fileName: diagnostics.fileName)
    }

    static var platform: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        #if os(macOS)
        let os = "macOS"
        #else
        let os = "iOS"
        #endif
        let app = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return "\(os) \(v.majorVersion).\(v.minorVersion).\(v.patchVersion), FlyEQ \(app)"
    }

    private func run(_ kind: Busy, _ work: () async throws -> Void) async {
        guard busy == nil else { return }
        busy = kind
        errorMessage = nil
        do {
            try await work()
        } catch GATTSurvey.SurveyError.bluetoothOff {
            errorMessage = String(localized: "Bluetooth ist aus.")
        } catch GATTSurvey.SurveyError.unauthorized {
            errorMessage = String(localized: "Erlaube FlyEQ den Bluetooth-Zugriff in den Systemeinstellungen unter Datenschutz & Sicherheit.")
        } catch {
            errorMessage = String(localized: "Bluetooth ist nicht verfügbar. Prüfe, ob Bluetooth an ist und FlyEQ darauf zugreifen darf.")
        }
        busy = nil
    }
}

/// Offer shown while no RACE earbuds are found: explains why and opens the report.
struct UnknownEarbudsCard: View {
    var inMenuBar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Earbuds werden nicht gefunden?", systemImage: "questionmark.circle")
                .font(.app(.headline, weight: .demiBold))
            Text("FlyEQ findet nur Earbuds mit Airoha-Steuerkanal. Andere Earbuds (z. B. mit Huilian-Chip) kannst du in einem Bericht erfassen. Das hilft zu klären, ob sie unterstützt werden können.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            UnknownDevicesButton(inMenuBar: inMenuBar)
                .font(.app(.callout, weight: .demiBold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Opens the report: a sheet on iOS and in windows, the menu bar panel opens it in its own window.
struct UnknownDevicesButton: View {
    var prominent = true
    var inMenuBar = false
    @State private var showing = false

    var body: some View {
        let button = Button {
            #if os(macOS)
            if inMenuBar { MenuBarController.shared?.showUnknownDevices(); return }
            #endif
            showing = true
        } label: {
            Label("Unbekannte Earbuds: Bericht erstellen", systemImage: "doc.text.magnifyingglass").oneLine()
        }
        Group {
            if prominent { button.buttonStyle(.glassProminent) } else { button.glassButton() }
        }
        .sheet(isPresented: $showing) { UnknownDevicesView() }
    }
}

/// The report: connected devices, an optional scan, the user's note, then the file to save.
/// "Huilian earbuds detected (StarFun app)": not supported yet, a report helps to unlock them.
struct HuilianNotice: View {
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Huilian-Earbuds erkannt (StarFun-App)").font(.app(.callout, weight: .demiBold))
                    .foregroundStyle(AppColor.warn)
                Text("Dieser Chip wird noch nicht unterstützt. Du kannst helfen, ihn freizuschalten: Erstelle unten einen Bericht und schick ihn als GitHub-Issue.")
                    .font(.app(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(AppColor.warn)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
    }
}

struct UnknownDevicesView: View {
    var onClose: (() -> Void)?
    @State private var probe = UnknownDevicesProbe()
    @State private var document: DiagnosticsDocument?
    @State private var exporting = false
    /// The prefilled issue, waiting for the user to confirm the hint before the browser opens.
    @State private var issue: IssueLink?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Unbekannte Earbuds").font(.app(.headline, weight: .bold))
                Spacer()
                Button("Fertig") { if let onClose { onClose() } else { dismiss() } }
                    .glassButton()
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if probe.devices.contains(where: { $0.guess == "huilian" })
                        || probe.hits.contains(where: { $0.device.guess == "huilian" }) {
                        HuilianNotice()
                    }
                    intro
                    connectedSection
                    scanSection
                    saveSection
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .controlSize(.large)
        .animation(.smooth, value: probe.busy)
        .animation(.smooth, value: probe.devices.count)
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: document?.fileName) { _ in }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("-demoHuilian") { await probe.checkConnected() } }
        #endif
        #if os(macOS)
        .frame(width: 460, height: 640)
        #endif
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FlyEQ hat keine Earbuds mit Airoha-Steuerkanal gefunden. Der Bericht hält fest, welche Bluetooth-Dienste deine Earbuds anbieten. Damit lässt sich später prüfen, ob FlyEQ sie unterstützen kann.")
                .font(.app(.callout))
                .fixedSize(horizontal: false, vertical: true)
            Label("Nur lesen: FlyEQ verbindet sich kurz, listet die Dienste auf und liest nur Hersteller- und Modellangaben. Es schreibt nichts und abonniert nichts. Die Audio-Verbindung bleibt bestehen.", systemImage: "lock.shield")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var connectedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("1. Verbundene Geräte").font(.app(.headline, weight: .demiBold))
            Text("Earbuds aus dem Case nehmen und wie gewohnt mit diesem Gerät verbinden, dann prüfen.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await probe.checkConnected() }
            } label: {
                Label(probe.busy == .connected ? String(localized: "Wird geprüft …") : String(localized: "Verbundene Geräte prüfen"),
                      systemImage: "earbuds").oneLine()
            }
            .buttonStyle(.glassProminent)
            .disabled(probe.busy != nil)
            if probe.checkedConnected {
                if probe.connected.isEmpty {
                    Text("Keine verbundenen Geräte mit bekannten Diensten gefunden. Versuch es mit der Suche unten.")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(Array(probe.connected.enumerated()), id: \.offset) { _, d in deviceRow(d) }
                }
            }
            if let error = probe.errorMessage {
                Text(error).font(.app(.footnote)).foregroundStyle(AppColor.low)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var scanSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("2. In der Nähe suchen (optional)").font(.app(.headline, weight: .demiBold))
            Text("Findet Geräte, die gerade werben, etwa bei offenem Case. Du wählst selbst, welche in den Bericht kommen; nur diese verbindet FlyEQ kurz. Andere Geräte werden nicht gespeichert.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await probe.scan() }
            } label: {
                Label(probe.busy == .scanning ? String(localized: "Sucht 10 Sekunden …") : String(localized: "10 Sekunden suchen"),
                      systemImage: "dot.radiowaves.left.and.right").oneLine()
            }
            .glassButton()
            .disabled(probe.busy != nil)
            if probe.scanned, probe.hits.isEmpty {
                Text("Keine Geräte mit Namen gefunden.").font(.app(.footnote)).foregroundStyle(.secondary)
            }
            ForEach(probe.hits) { hit in
                Toggle(isOn: Binding(
                    get: { probe.picked.contains(hit.id) },
                    set: { on in if on { probe.picked.insert(hit.id) } else { probe.picked.remove(hit.id) } }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(hit.device.name ?? String(localized: "Ohne Namen (wirbt wie AirPods)")).font(.app(.callout, weight: .medium))
                        if let rssi = hit.device.rssi {
                            Text("Signal \(rssi) dBm").font(.app(.caption)).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(probe.busy != nil)
            }
            if !probe.hits.isEmpty {
                Button {
                    Task { await probe.inspectPicked() }
                } label: {
                    Label(probe.busy == .inspecting ? String(localized: "Wird geprüft …") : String(localized: "Ausgewählte prüfen"),
                          systemImage: "magnifyingglass").oneLine()
                }
                .glassButton()
                .disabled(probe.busy != nil || probe.picked.isEmpty)
            }
            ForEach(Array(probe.inspected.enumerated()), id: \.offset) { _, d in deviceRow(d) }
        }
    }

    private var saveSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("3. Bericht speichern").font(.app(.headline, weight: .demiBold))
            if probe.devices.contains(where: { $0.guess == "huilian" }) {
                ModelPicker(key: "huilian", candidates: CloneModels.candidates(guess: "huilian"))
            }
            TextField("Modell und Kaufquelle (optional)", text: $probe.earbuds)
                .textFieldStyle(.plain)
                .padding(12)
                .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
            Text("Der Bericht enthält Gerätenamen, Dienste und deine Angabe, keine Adressen. FlyEQ sendet ihn nicht: Du speicherst ihn oder öffnest ein vorausgefülltes GitHub-Issue, das du dort selbst erstellst.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Button {
                    issue = IssueLink.unknownEarbuds(probe.report())
                } label: {
                    Label("Als GitHub-Issue öffnen", systemImage: "arrow.up.right.square").oneLine().frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(!probe.hasContent || probe.busy != nil)
                Button(action: save) {
                    Label("Bericht speichern …", systemImage: "square.and.arrow.down").oneLine().frame(maxWidth: .infinity)
                }
                .glassButton()
                .disabled(!probe.hasContent || probe.busy != nil)
            }
        }
        .alert("Als GitHub-Issue öffnen?", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } }),
               presenting: issue) { link in
            Button("Im Browser öffnen") { openURL(link.url) }
            if link.shortened {
                Button("Bericht speichern …", action: save)
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { link in
            Text(link.shortened
                 ? String(localized: "Das Issue ist öffentlich: Prüf auf GitHub, was darin steht, bevor du es erstellst. FlyEQ sendet nichts. Der Bericht ist zu lang für den Link und wurde gekürzt; speichere ihn als Datei und häng ihn an das Issue an.")
                 : String(localized: "Das Issue ist öffentlich: Prüf auf GitHub, was darin steht, bevor du es erstellst. FlyEQ sendet nichts, du drückst dort selbst auf „Create“."))
        }
    }

    private func save() {
        document = probe.document()
        exporting = document != nil
    }

    private func deviceRow(_ d: UnknownDevice) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(d.name ?? String(localized: "Ohne Namen")).font(.app(.callout, weight: .demiBold))
                if d.race {
                    Text("Airoha RACE").font(.app(.caption, weight: .demiBold)).foregroundStyle(AppColor.good)
                }
                if d.guess == "huilian" {
                    Text("Huilian · noch nicht unterstützt").font(.app(.caption, weight: .demiBold))
                        .foregroundStyle(AppColor.warn)
                }
            }
            Text(summary(d)).font(.app(.caption)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func summary(_ d: UnknownDevice) -> String {
        if let error = d.error, d.services == nil { return error }
        let services = d.services?.count ?? 0
        let chars = d.services?.reduce(0) { $0 + $1.characteristics.count } ?? 0
        var parts = [String(localized: "\(services) Dienste, \(chars) Characteristics")]
        if let m = d.deviceInfo?["manufacturer"] { parts.append(m) }
        if let m = d.deviceInfo?["model"] { parts.append(m) }
        return parts.joined(separator: " · ")
    }
}
