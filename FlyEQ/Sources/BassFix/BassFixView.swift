import RaceKit
import SwiftUI

/// The Bass Fix page (Max V3 TB, experimental), behind `BassFixWarning`: everything in one place and in
/// the order it is used. What the headphones hold (read when the page opens), its bytes before and after, the backup,
/// the button that writes (two taps), the log, then Clean Bass.
struct BassFixView: View {
    @Environment(AppModel.self) private var model
    @State private var backup: LimiterBackupDocument?
    @State private var exporting = false
    @State private var rereads = false
    #if os(macOS)
    @State private var showsLog = false
    #endif
    @State private var musicPlays = false
    /// The iPhone itself is nearly empty and not charging: only a warning, the write takes seconds.
    @State private var phoneLow = false

    /// What was written last, while the way through the restart is shown for it.
    @State private var restart: Restart?

    private struct Restart: Identifiable {
        let fixed: Bool
        var id: Bool { fixed }
    }

    private var fix: BassFix { model.bassFix }

    var body: some View {
        Form {
            stateSection.auraRows()
            if model.isReady, let reading = fix.reading {
                Section("What Your Headphones Hold") { LimiterDataPanel(reading: reading).liveRow() }.auraRows()
                backupSection(reading).auraRows()
            }
            flashSection.auraRows()
            logSection.auraRows()
            CleanBassSection().auraRows()
            Section {
                Link(destination: LimiterAnalysis.url) { label("How We Found This", "book") }
                Button { rereads = true } label: { label("Read the Warning Again", "exclamationmark.triangle") }
            }
            .auraRows()
        }
        .formStyle(.grouped)
        .navigationTitle("Bass Fix")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(fix.isWriting)
        #endif
        .animation(.smooth, value: fix.state)
        .animation(.smooth, value: fix.isWriting)
        .animation(.smooth, value: fix.outcome)
        .animation(.smooth, value: [model.isReady, fix.isRetrying, fix.readFailed, fix.needsRestart, musicPlays, phoneLow, batteryLow])
        .animation(.smooth, value: model.slotsWithOldTuning.count)
        .onAppear { fix.clearOutcome() }
        .onChange(of: fix.outcome) { _, new in if case .done(let fixed) = new { restart = Restart(fixed: fixed) } }
        .sheet(item: $restart) { RestartGuideSheet(fixed: $0.fixed, connected: model.isReady) }
        .task(id: model.isReady) { if fix.reading == nil { await fix.read(model) } }
        .fileExporter(isPresented: $exporting, document: backup, contentType: .plainText,
                      defaultFilename: "FlyEQ-Backup-0xE106") { _ in }
        .sheet(isPresented: $rereads) { BassFixWarning() }
        #if os(macOS)
        .sheet(isPresented: $showsLog) { MacSheet(height: 620) { LimiterLogView() } }
        #endif
        .task {
            #if os(iOS)
            let device = UIDevice.current
            let wasMonitoring = device.isBatteryMonitoringEnabled
            device.isBatteryMonitoringEnabled = true
            defer { device.isBatteryMonitoringEnabled = wasMonitoring }
            #endif
            while !Task.isCancelled {
                musicPlays = PlaybackWatcher.isPlaying
                #if os(iOS)
                // The level is -1 while unknown.
                phoneLow = device.batteryState == .unplugged && (0..<0.2).contains(device.batteryLevel)
                #endif
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: Sections

    private var stateSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: status.symbol)
                    .font(.title2)
                    .foregroundStyle(status.color)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(status.title).font(.app(.body, weight: .demiBold)).contentTransition(.numericText())
                    Text(status.text).font(.app(.footnote)).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .liveRow()
            if fix.needsRestart, fix.outcome == nil {
                Label("Restart your headphones: put them in the case for a moment, then take them out. Until then they play as before.",
                      systemImage: "arrow.clockwise")
                    .font(.app(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
                restartButton
            }
            if fix.readFailed, model.isReady {
                Button("Try Again") { Task { await fix.read(model) } }
            }
        }
    }

    private var status: (title: LocalizedStringKey, text: LocalizedStringKey, symbol: String, color: Color) {
        guard model.isReady else {
            return ("Not Connected", "Connect your headphones to see what they hold.", "headphones", .secondary)
        }
        if fix.isWriting { return ("Writing …", "Leave the headphones on, stay close and keep FlyEQ open.", "bolt.fill", AppColor.warn) }
        if fix.readFailed { return ("Could Not Read the Data", "Both ear cups have to be on and connected.", "exclamationmark.triangle", AppColor.warn) }
        switch fix.state {
        case nil where fix.isRetrying:
            return ("Reading Again …", "An answer was missing. This can take a moment.", "arrow.clockwise", .secondary)
        case nil: return ("Reading …", "Both ear cups are being checked.", "ellipsis.circle", .secondary)
        case .original: return ("Bass Fix Is Off", "Factory limit: loud bass is held back from −5 dB on, and the whole song with it.", "speaker.wave.1", .secondary)
        case .fixed: return ("Bass Fix Is On", "Both ear cups hold back only at full level.", "checkmark.circle.fill", AppColor.good)
        case .mixed: return ("Only One Ear Cup Has the Fix", "An earlier write did not finish. Finish it or go back.", "exclamationmark.triangle.fill", AppColor.warn)
        case .oneCupMissing: return ("Second Ear Cup Missing", "It did not answer. Nothing can be written like this.", "exclamationmark.triangle", AppColor.warn)
        case .unknown where fix.brokeOffElsewhere(model):
            return ("Unknown Data", "A write broke off earlier, but FlyEQ cannot tell that it was on these headphones, so it changes nothing. If it was, connect them the same way as back then.", "questionmark.circle", AppColor.warn)
        case .unknown:
            return fix.canRecover(model)
                ? ("Damaged Data", "A write broke off. FlyEQ can put your factory values back.", "exclamationmark.triangle.fill", AppColor.warn)
                : ("Unknown Data", "Your headphones hold other values than the ones we know, so FlyEQ changes nothing.", "questionmark.circle", .secondary)
        }
    }

    @ViewBuilder private func backupSection(_ reading: MusicLimiterReading) -> some View {
        if let original = fix.original {
            Section {
                export(LimiterBackupDocument(original), "Save Backup …")
            } footer: {
                Text(fix.state == .original
                     ? "The values your own headphones hold now. FlyEQ also keeps a copy itself before it writes."
                     : "The factory values of your own headphones, not the fix: worked back from what they hold and checked byte for byte.")
            }
        } else if fix.state == .unknown {
            Section {
                export(LimiterBackupDocument(reading, known: false), "Save This Data …")
            } footer: {
                Text("Send us this file, so we can look into what your headphones hold. It contains no names or addresses.")
            }
        }
    }

    private func export(_ document: LimiterBackupDocument, _ title: LocalizedStringKey) -> some View {
        Button {
            backup = document
            exporting = true
        } label: { label(title, "square.and.arrow.down") }
            .disabled(fix.isWriting)
    }

    // MARK: Flashing

    /// Too little charge to be sure the write gets through. Without a reading it does not stand in the way.
    private var batteryLow: Bool {
        guard let battery = model.session.battery else { return false }
        // The weaker cup counts; 0 means it reports none.
        return [battery.left.percent, battery.right.percent].contains { $0 > 0 && $0 < 20 }
    }

    @ViewBuilder private var flashSection: some View {
        let canFix = fix.state == .original || fix.state == .mixed
        let canGoBack = fix.state == .fixed || fix.state == .mixed || fix.canRecover(model)
        if fix.isWriting || fix.outcome != nil || model.isReady && (canFix || canGoBack) {
            Section {
                result
                // After a write the headphones restart first; the next buttons come with the new connection.
                if model.isReady, !fix.isWriting, !isDone, canFix || canGoBack {
                    precautions
                    if canFix {
                        FlashButton(title: fix.state == .mixed ? "Finish the Fix" : "Flash the Fix",
                                    confirm: "I Accept: Flash Now",
                                    note: "Writes the 16 bytes to both ear cups, checks them and turns on Clean Bass.",
                                    symbol: "bolt.fill", color: Color(red: 0.80, green: 0.14, blue: 0.15)) { write(true) }
                            .disabled(batteryLow)
                    }
                    if canGoBack {
                        FlashButton(title: "Restore the Factory Values", confirm: "Restore Now",
                                    note: "Puts the original 16 bytes back on both ear cups, checks them and turns off Clean Bass: your EQs play louder then. They stay as they are.",
                                    symbol: "arrow.uturn.backward", color: AppColor.accent) { write(false) }
                            .disabled(batteryLow)
                    }
                }
            } footer: {
                Text("Experimental: tested by ear on one pair of headphones so far.")
            }
        }
    }

    private var isDone: Bool { if case .done = fix.outcome { true } else { false } }

    private func write(_ fixed: Bool) { Task { await fix.write(fixed: fixed, model) } }

    private var precautions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Keep the headphones on and near, with both ear cups connected.", systemImage: "headphones")
            Label("Keep FlyEQ open until it is done.", systemImage: "app.badge.checkmark")
            if phoneLow {
                Label("Your iPhone is below 20 %: plug it in first.", systemImage: "battery.25percent").foregroundStyle(AppColor.warn)
            }
            if musicPlays {
                Label("Something is playing: pause it first, or an ear cup may go silent for a moment.", systemImage: "pause.circle").foregroundStyle(AppColor.warn)
            }
            if batteryLow {
                Label("Charge the headphones to at least 20 % first.", systemImage: "battery.25percent").foregroundStyle(AppColor.warn)
            }
        }
        .font(.app(.footnote))
        .foregroundStyle(.secondary)
        .padding(.vertical, 4)
    }

    @ViewBuilder private var result: some View {
        if fix.isWriting {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text("Writing …").font(.app(.subheadline, weight: .demiBold))
            }
        }
        switch fix.outcome {
        case nil: EmptyView()
        case .done(let fixed):
            point("checkmark.circle.fill", fixed ? "Bass Fix Written" : "Factory Values Restored",
                  "Both ear cups were read back and match. Now restart the headphones: put them in the case for a moment, then take them out.")
            if fixed {
                point("speaker.wave.1", "Start Quietly", "After the restart your EQs can play up to 5 dB louder than before.")
            }
            restartButton
        case .failed(let why):
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(AppColor.warn).frame(width: 30)
                Text(why).font(.app(.subheadline)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The way through the restart opens by itself after a write; here it can be opened again.
    @ViewBuilder private var restartButton: some View {
        if let state = fix.state, state == .fixed || state == .original {
            Button("Restart Them Now …") { restart = Restart(fixed: state == .fixed) }
        }
    }

    private func point(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.app(.subheadline, weight: .demiBold))
                Text(text).font(.app(.footnote)).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Log

    private var logSection: some View {
        let entries = fix.fixLog(model.session)
        return Section("Debug Log") {
            ScrollView {
                LogLines(entries: entries, compact: true)
                    .padding(10)
            }
            .defaultScrollAnchor(.bottom)
            .frame(height: 130)
            .background(AppColor.card, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay {
                if entries.isEmpty {
                    Text("The steps show up here.").font(.app(.footnote)).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            #if os(iOS)
            NavigationLink { LimiterLogView().auraPage() } label: { label("Full Log and Copy", "list.bullet.rectangle") }
            #else
            Button("Full Log and Copy …") { showsLog = true }
            #endif
        }
    }

    // MARK: Rows

    @ViewBuilder private func label(_ title: LocalizedStringKey, _ symbol: String) -> some View {
        #if os(iOS)
        SettingsIconLabel(title: title, symbol: symbol)
        #else
        Text(title)
        #endif
    }
}

#if os(macOS)
/// A page of this feature as a sheet with "Done" (the Mac's settings window has no navigation).
struct MacSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var height: CGFloat
    /// A write runs: the page stays until it is through.
    var blocked = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).disabled(blocked)
            }
            .padding(14)
        }
        .frame(width: 520, height: height)
        .interactiveDismissDisabled(blocked)
    }
}
#endif

/// The fix's own steps and frames, or everything FlyEQ sent and received, to read along and copy.
struct LimiterLogView: View {
    @Environment(AppModel.self) private var model
    @State private var everything = false
    @State private var copied = false

    private var entries: [LogEntry] {
        everything ? model.bassFix.fullLog(model.session) : model.bassFix.fixLog(model.session)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Log", selection: $everything) {
                    Text("Only the Fix").tag(false)
                    Text("Everything").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if entries.isEmpty {
                    ContentUnavailableView("Nothing Logged Yet", systemImage: "list.bullet.rectangle",
                                           description: Text("The steps show up here."))
                } else {
                    Button {
                        copy(entries.map(LogLines.line).joined(separator: "\n"))
                        copied = true
                    } label: {
                        Label {
                            Text(copied ? "Copied" : "Copy Log").contentTransition(.numericText())
                        } icon: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
                        }
                        .animation(.smooth, value: copied)
                    }
                    .glassButton()
                    LogLines(entries: entries, compact: false)
                }
            }
            .padding()
        }
        .navigationTitle("Debug Log")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: everything) { copied = false }
        .onChange(of: entries.count) { copied = false }
    }
}

private func copy(_ text: String) {
    #if os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #else
    UIPasteboard.general.string = text
    #endif
}

struct LogLines: View {
    let entries: [LogEntry]
    /// One line per entry (while writing); else the bytes in full.
    let compact: Bool

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 5) {
            ForEach(entries) { e in
                Text(verbatim: compact ? "\(Self.time(e))  \(e.text)" : Self.line(e))
                    .foregroundStyle(e.direction == .info ? .primary : .secondary)
                    .lineLimit(compact ? 2 : nil)
                    .textSelection(.enabled)
            }
        }
        .font(.system(.caption2, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func time(_ e: LogEntry) -> String {
        e.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second())
    }

    static func line(_ e: LogEntry) -> String {
        "\(time(e)) \(e.direction.rawValue) \(e.text)" + (e.bytes.isEmpty ? "" : "\n    " + hexString(e.bytes))
    }
}
