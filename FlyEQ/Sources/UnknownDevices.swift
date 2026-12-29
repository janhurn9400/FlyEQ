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
    /// The Huilian earbuds picked in the search, so their read test reaches the same ones; nil when connected ones were found.
    var huilianID: UUID? { connected.contains { $0.guess == "huilian" } ? nil : inspectedHuilian }
    private var inspectedHuilian: UUID?
    /// Mac: devices read over classic SPP (`ClassicReadSection`), with their answers in `probe`.
    private(set) var classic: [UnknownDevice] = []
    /// BES2600 earbuds read over BLE GATT (`BESReadSection`), with their answers in `probe`. Only used as a fallback
    /// when the device isn't already in `connected`/`inspected`.
    private(set) var besRead: [UnknownDevice] = []
    private(set) var busy: Busy?
    private(set) var errorMessage: String?
    var earbuds = ""
    /// "Are these AirPods-style earbuds?": FlyEQ is made for clones; brand headphones open no issue.
    var clone: UnknownDevicesReport.CloneAnswer?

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
                .union(hits.filter { $0.device.guess == "huilian" }.prefix(1).map(\.id))
            scanned = true
        }
    }

    func inspectPicked() async {
        let ids = hits.map(\.id).filter(picked.contains)
        await run(.inspecting) {
            inspected = await survey.inspect(ids)
            inspectedHuilian = zip(ids, inspected).first { $0.1.guess == "huilian" }?.0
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

    var devices: [UnknownDevice] { connected + inspected + classic + besRead }
    var hasContent: Bool { checkedConnected || !inspected.isEmpty || !classic.isEmpty || !besRead.isEmpty }

    /// Adds or replaces (same name) a device from the serial port read test.
    func addClassic(_ device: UnknownDevice) {
        classic.removeAll { $0.name == device.name }
        classic.append(device)
    }

    /// Merges extra probe entries (e.g. the Bluetrum ANC write-test results) into the matching serial-port device.
    func mergeClassicProbe(name: String, _ extra: [String: String]) {
        guard let i = classic.firstIndex(where: { $0.name == name }) else { return }
        classic[i].probe = (classic[i].probe ?? [:]).merging(extra) { _, new in new }
    }

    /// Attaches a read-test result (BES or Huilian over GATT) to the matching device in place, or keeps it as its own
    /// entry if it isn't listed yet.
    func attachProbe(name: String?, guess: String?, probe map: [String: String]) {
        func patch(_ list: inout [UnknownDevice]) -> Bool {
            guard let i = list.firstIndex(where: { $0.name == name }) else { return false }
            list[i].probe = map
            if let guess { list[i].guess = guess }
            return true
        }
        if patch(&connected) || patch(&inspected) { return }
        besRead.removeAll { $0.name == name }
        var d = UnknownDevice(name: name, source: "connected", connected: true)
        d.guess = guess
        d.probe = map
        besRead.append(d)
    }

    func report() -> Diagnostics {
        var methods: [String] = []
        if checkedConnected { methods.append("connected") }
        if !inspected.isEmpty { methods.append("scan") }
        // Mac serial-port test: labelled by the frames actually sent, which are the keys in the probe map.
        let classicProbes = classic.compactMap(\.probe)
        let sentBluetrum = classicProbes.contains { $0.keys.contains { $0.hasPrefix("EQ?#") } }
        let sentHuilianClassic = classicProbes.contains { $0.keys.contains { $0.hasPrefix("C0 ") } }
        let huilianBLE = devices.contains { $0.guess == "huilian" && $0.probe != nil } // iPhone over BLE GATT
        if sentHuilianClassic || huilianBLE { methods.append("huilian-read") }
        if sentBluetrum { methods.append("bluetrum-read") }
        if classicProbes.contains(where: { $0.keys.contains { $0.hasPrefix("ANC-write") } }) { methods.append("bluetrum-anc-test") }
        if classicProbes.contains(where: { $0.keys.contains { $0.hasPrefix("EQ-write") } }) { methods.append("bluetrum-eq-test") }
        if classicProbes.contains(where: { $0.keys.contains { $0.hasPrefix("noise-write") } }) { methods.append("huilian-noise-test") }
        if devices.contains(where: { $0.guess == "bes" && $0.probe != nil }) { methods.append("bes-read") }
        let note = earbuds.trimmingCharacters(in: .whitespacesAndNewlines)
        let report = UnknownDevicesReport(methods: methods, devices: devices, earbuds: note.isEmpty ? nil : note,
                                          clone: clone?.rawValue)
        var diagnostics = Diagnostics(unknownDevices: report, created: Date(), platform: Self.platform)
        if devices.contains(where: { $0.guess == "huilian" }) { diagnostics.model = ModelPicker.report(key: "huilian") }
        else if devices.contains(where: { $0.guess == "xiaobai" }) { diagnostics.model = CloneModels.report(id: "jenny-pro3-se") }
        else if let m = devices.lazy.compactMap(CloneModels.detect).first { diagnostics.model = CloneModels.report(id: m.id) }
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
            errorMessage = String(localized: "Bluetooth is off.")
        } catch GATTSurvey.SurveyError.unauthorized {
            errorMessage = String(localized: "Allow FlyEQ to use Bluetooth in System Settings under Privacy & Security.")
        } catch {
            errorMessage = String(localized: "Bluetooth is not available. Check that Bluetooth is on and FlyEQ may use it.")
        }
        busy = nil
    }
}

/// Offer shown while no RACE earbuds are found: explains why and opens the report.
struct UnknownEarbudsCard: View {
    var inMenuBar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Earbuds not found?", systemImage: "questionmark.circle")
                .font(.app(.headline, weight: .demiBold))
            Text("FlyEQ only finds earbuds with the Airoha control channel. Other AirPods-style clones (e.g. with a Huilian chip) can be recorded in a report, which helps to decide whether they can be supported. Brand headphones aren't supported.")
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
            Label("Unknown earbuds: create report", systemImage: "doc.text.magnifyingglass").oneLine()
        }
        Group {
            if prominent { button.prominentButton() } else { button.glassButton() }
        }
        .zoomSource("unknown")
        .sheet(isPresented: $showing) { UnknownDevicesView().zoomed(from: "unknown") }
    }
}

/// The report: connected devices, an optional scan, the user's note, then the file to save.
/// "Huilian earbuds detected (StarFun app)": not supported yet, a report helps to unlock them.
struct HuilianNotice: View {
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Huilian earbuds detected (StarFun app)").font(.app(.callout, weight: .demiBold))
                    .foregroundStyle(AppColor.warn)
                Text("This chip is not supported yet. You can help to make it work: create a report below and send it as a GitHub issue.")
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

/// Brand headphones with a Qualcomm chip (e.g. SOUNDPEATS H3): FlyEQ can't control them, no issue is opened.
struct QualcommNotice: View {
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Qualcomm chip detected").font(.app(.callout, weight: .demiBold))
                    .foregroundStyle(AppColor.warn)
                Text("These headphones use a Qualcomm chip. FlyEQ only controls Airoha chips, so it can't control them, and a report isn't needed.")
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

/// XiaoBai earbuds (Jenny Pro 3 SE): a Bluetrum chip, no Airoha channel. Controlled only over a serial port (SPP),
/// which the Mac and Android can reach but the iPhone cannot.
struct XiaoBaiNotice: View {
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Probably XiaoBai earbuds (e.g. Pro 3 SE)").font(.app(.callout, weight: .demiBold))
                    .foregroundStyle(AppColor.warn)
                #if os(macOS)
                Text("These have a Bluetrum chip, not Airoha. They talk over a serial port instead. FlyEQ can't control them yet, but there's a read test below.")
                    .font(.app(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
                #else
                Text("These have a Bluetrum chip, not Airoha. They can only be reached over a serial port, which the iPhone doesn't allow — so FlyEQ can't talk to them here. On a Mac or on Android there's a read test. Your report still helps.")
                    .font(.app(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
                #endif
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
    /// Devices an issue was already opened for (`UnknownDevicesReport.reportKeys`), so the report isn't sent twice.
    @State private var reported = Set(UserDefaults.standard.stringArray(forKey: Self.reportedKey) ?? [])
    private static let reportedKey = "reportedUnknownEarbuds"

    private var gate: UnknownDevicesReport.Gate {
        UnknownDevicesReport.gate(devices: probe.devices, clone: probe.clone, reported: reported)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Unknown earbuds").font(.app(.headline, weight: .bold))
                Spacer()
                Button("Done") { if let onClose { onClose() } else { dismiss() } }
                    .glassButton()
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if case .otherChip = gate {
                        QualcommNotice()
                    } else if probe.devices.contains(where: { $0.guess == "huilian" })
                        || probe.hits.contains(where: { $0.device.guess == "huilian" }) {
                        HuilianNotice()
                    } else if probe.devices.contains(where: { $0.guess == "xiaobai" })
                        || probe.hits.contains(where: { $0.device.guess == "xiaobai" }) {
                        XiaoBaiNotice()
                    }
                    intro
                    connectedSection
                    scanSection
                    BESReadSection(probe: probe)
                    #if os(macOS)
                    ClassicReadSection(probe: probe)
                    #else
                    HuilianBLEReadSection(probe: probe)
                    #endif
                    summarySection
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
            Text("FlyEQ is made for AirPods-style clones with an Airoha chip. Brand headphones (e.g. Soundpeats, Tracer, Sony, JBL) use other chips and won't be supported; a report doesn't change that.")
                .font(.app(.callout, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            Text("FlyEQ found no earbuds with the Airoha control channel. The report records which Bluetooth services your earbuds offer, so it can be checked later whether FlyEQ can support them.")
                .font(.app(.callout))
                .fixedSize(horizontal: false, vertical: true)
            Label("Read only: FlyEQ connects briefly, lists the services and reads only manufacturer and model details. It writes nothing and subscribes to nothing. The audio connection stays as it is.", systemImage: "lock.shield")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var connectedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("1. Connected devices").font(.app(.headline, weight: .demiBold))
            Text("Take the earbuds out of the case and connect them to this device as usual, then check.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await probe.checkConnected() }
            } label: {
                Label(probe.busy == .connected ? String(localized: "Checking …") : String(localized: "Check connected devices"),
                      systemImage: "earbuds").oneLine()
            }
            .prominentButton()
            .disabled(probe.busy != nil)
            if probe.checkedConnected {
                if probe.connected.isEmpty {
                    Text("No connected devices with known services found. Try the search below.")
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
            Text("2. Search nearby (optional)").font(.app(.headline, weight: .demiBold))
            Text("Finds devices that are advertising right now, e.g. with the case open. You choose which ones go into the report; only those are connected briefly. Other devices are not saved.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Earbuds with a Huilian chip show up as “StarFun BLE”. Put both in the case and leave the lid open.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await probe.scan() }
            } label: {
                Label(probe.busy == .scanning ? String(localized: "Searching for 10 seconds …") : String(localized: "Search for 10 seconds"),
                      systemImage: "dot.radiowaves.left.and.right").oneLine()
            }
            .glassButton()
            .disabled(probe.busy != nil)
            if probe.scanned, probe.hits.isEmpty {
                Text("No named devices found.").font(.app(.footnote)).foregroundStyle(.secondary)
            }
            ForEach(probe.hits) { hit in
                Toggle(isOn: Binding(
                    get: { probe.picked.contains(hit.id) },
                    set: { on in if on { probe.picked.insert(hit.id) } else { probe.picked.remove(hit.id) } }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(hit.device.name ?? String(localized: "No name (advertises like AirPods)")).font(.app(.callout, weight: .medium))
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
                    Label(probe.busy == .inspecting ? String(localized: "Checking …") : String(localized: "Check selected"),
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
            Text("3. Save the report").font(.app(.headline, weight: .demiBold))
            if probe.devices.contains(where: { $0.guess == "huilian" }) {
                ModelPicker(key: "huilian", candidates: CloneModels.candidates(guess: "huilian"))
            }
            TextField("Model and where bought (optional)", text: $probe.earbuds)
                .textFieldStyle(.plain)
                .padding(12)
                .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
            Text("The report contains device names, services and your note, no addresses. FlyEQ does not send it: you save it or open a prefilled GitHub issue that you create there yourself.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if probe.hasContent, !otherChip { cloneQuestion }
            switch gate {
            case .notAClone:
                gateNote("Then FlyEQ can't help with them, and a GitHub issue isn't needed. You can still save the report.")
            case .alreadyReported:
                gateNote("You already opened an issue for these earbuds. If something changed, add it as a comment to that issue on GitHub.")
            default:
                EmptyView()
            }
            VStack(spacing: 10) {
                if gate == .open {
                    Button {
                        issue = IssueLink.unknownEarbuds(probe.report())
                    } label: {
                        Label("Open as GitHub issue", systemImage: "arrow.up.right.square").oneLine().frame(maxWidth: .infinity)
                    }
                    .prominentButton()
                    .disabled(!probe.hasContent || probe.busy != nil || probe.clone == nil)
                }
                Button(action: save) {
                    Label("Save report …", systemImage: "square.and.arrow.down").oneLine().frame(maxWidth: .infinity)
                }
                .glassButton()
                .disabled(!probe.hasContent || probe.busy != nil)
            }
        }
        .alert("Open as GitHub issue?", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } }),
               presenting: issue) { link in
            Button("Open in browser") {
                // Remembered, so the same earbuds aren't reported twice (issues #7 and #8).
                reported.formUnion(UnknownDevicesReport.reportKeys(probe.devices))
                UserDefaults.standard.set(Array(reported), forKey: Self.reportedKey)
                openURL(link.url)
            }
            if link.shortened {
                Button("Save report …", action: save)
            }
            Button("Cancel", role: .cancel) {}
        } message: { link in
            Text(link.shortened
                 ? String(localized: "The issue is public: check on GitHub what it contains before you create it. FlyEQ sends nothing. The report is too long for the link and was shortened; save it as a file and attach it to the issue.")
                 : String(localized: "The issue is public: check on GitHub what it contains before you create it. FlyEQ sends nothing, you press “Create” there yourself."))
        }
    }

    private var otherChip: Bool {
        if case .otherChip = gate { true } else { false }
    }

    /// "Are these AirPods-style earbuds?" as a radio group: three choices, one answer.
    private var cloneQuestion: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Are these AirPods-style earbuds?").font(.app(.callout, weight: .demiBold))
            ForEach([(UnknownDevicesReport.CloneAnswer.yes, LocalizedStringKey("Yes, a clone or lookalike")),
                     (.no, "No, other headphones"), (.unsure, "Not sure")], id: \.0) { value, label in
                Button { probe.clone = value } label: {
                    Label {
                        Text(label).foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: probe.clone == value ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(probe.clone == value ? AppColor.accent : .secondary)
                    }
                    .font(.app(.callout))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(probe.clone == value ? [.isSelected] : [])
            }
        }
        .animation(.smooth(duration: 0.2), value: probe.clone)
    }

    private func gateNote(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.app(.footnote)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// Per-device identification, so a read answer stays tied to the earbuds it came from — and a warning when more
    /// than one pair is connected (issue #13: a co-connected pair answered while the target did not). Mirrors the
    /// "Devices read" block in the GitHub issue body (`UnknownDevicesReport.deviceSummaryMarkdown`).
    @ViewBuilder private var summarySection: some View {
        let report = UnknownDevicesReport(methods: [], devices: probe.devices)
        let summaries = report.focusSummaries()
        if summaries.contains(where: { $0.answered || $0.chip != nil }) {
            VStack(alignment: .leading, spacing: 10) {
                Text("What answered").font(.app(.headline, weight: .demiBold))
                ForEach(Array(summaries.enumerated()), id: \.offset) { _, s in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: s.confirmedByRead ? "checkmark.circle.fill"
                              : (s.chip != nil ? "questionmark.circle" : "minus.circle"))
                            .foregroundStyle(s.confirmedByRead ? AppColor.good : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.name).font(.app(.callout, weight: .medium))
                            summaryDetail(s).font(.app(.caption)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                }
                if report.focusSpansMultipleDevices {
                    Label("More than one pair is connected. Each result belongs to the earbuds named above it — not necessarily the pair you mean to report.", systemImage: "exclamationmark.triangle")
                        .font(.app(.footnote)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private func summaryDetail(_ s: UnknownDevicesReport.FocusSummary) -> some View {
        let chip = UnknownDevicesReport.chipLabel(s.chip)
        switch (s.answered, chip) {
        case (true, .some(let c)): Text("\(c), confirmed by read")
        case (true, nil): Text("Answered a read (chip not identified)")
        case (false, .some(let c)): Text("\(c) — guessed from the Bluetooth fingerprint, no read answer")
        case (false, nil): Text("No read answer")
        }
    }

    private func save() {
        document = probe.document()
        exporting = document != nil
    }

    private func deviceRow(_ d: UnknownDevice) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(d.name ?? String(localized: "No name")).font(.app(.callout, weight: .demiBold))
                if d.race {
                    Text("Airoha RACE").font(.app(.caption, weight: .demiBold)).foregroundStyle(AppColor.good)
                }
                if d.guess == "huilian" {
                    Text("Huilian · not supported yet").font(.app(.caption, weight: .demiBold))
                        .foregroundStyle(AppColor.warn)
                } else if d.guess == "xiaobai" {
                    Text("XiaoBai · not supported").font(.app(.caption, weight: .demiBold))
                        .foregroundStyle(AppColor.warn)
                } else if d.guess == "qualcomm" {
                    Text("Qualcomm · not supported").font(.app(.caption, weight: .demiBold))
                        .foregroundStyle(AppColor.warn)
                }
            }
            if let model = CloneModels.detect(d) {
                Text(verbatim: model.name).font(.app(.caption, weight: .demiBold)).foregroundStyle(.secondary)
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
        var parts = [String(localized: "\(services) services, \(chars) characteristics")]
        if let m = d.deviceInfo?["manufacturer"] { parts.append(m) }
        if let m = d.deviceInfo?["model"] { parts.append(m) }
        return parts.joined(separator: " · ")
    }
}
