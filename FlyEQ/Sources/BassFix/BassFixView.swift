import RaceKit
import SwiftUI

/// Settings › Sound › Bass Fix (Max V3 TB, experimental): what the headphones hold, the backup, and the way there and
/// back. Writing starts only in `BassFixSheet`, after the risks were typed out.
struct BassFixView: View {
    @Environment(AppModel.self) private var model
    @State private var backup: LimiterBackupDocument?
    @State private var exporting = false
    @State private var asking = false
    @State private var goingBack = false
    @State private var opened: Detail?

    private enum Detail: String, Identifiable { case data, log; var id: String { rawValue } }

    private var fix: BassFix { model.bassFix }

    var body: some View {
        Form {
            stateSection.auraRows()
            if fix.original != nil { backupSection.auraRows() }
            actionSection.auraRows()
            Section("Technical Details") {
                detail("Raw Limiter Data", "number", .data).disabled(!model.isReady)
                detail("Live Log", "list.bullet.rectangle", .log)
                Link(destination: LimiterAnalysis.url) { label("How We Found This", "book") }
            }
            .auraRows()
        }
        .formStyle(.grouped)
        .navigationTitle("Bass Fix")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .animation(.smooth, value: fix.state)
        .task(id: model.isReady) { if fix.reading == nil { await fix.read(model) } }
        .fileExporter(isPresented: $exporting, document: backup, contentType: .plainText,
                      defaultFilename: "FlyEQ-Backup-0xE106") { _ in }
        .sheet(isPresented: $asking) { BassFixSheet(fixed: true) }
        .sheet(isPresented: $goingBack) { BassFixSheet(fixed: false) }
        #if os(macOS)
        .sheet(item: $opened) { which in
            MacSheet(height: 620) { page(which) }
        }
        #endif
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
                    Text(status.title).font(.app(.body, weight: .demiBold))
                    Text(status.text).font(.app(.footnote)).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            if fix.needsRestart {
                Label("Restart your headphones: put them in the case for a moment, then take them out. Until then they play as before.",
                      systemImage: "arrow.clockwise")
                    .font(.app(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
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
        if fix.readFailed { return ("Could Not Read the Data", "Both ear cups have to be on and connected.", "exclamationmark.triangle", AppColor.warn) }
        switch fix.state {
        case nil: return ("Reading …", "Both ear cups are being checked.", "ellipsis.circle", .secondary)
        case .original: return ("Factory Limit", "Loud bass is held back from −5 dB on, and the whole song with it.", "speaker.wave.1", .secondary)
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

    private var backupSection: some View {
        Section {
            Button {
                backup = fix.original.map(LimiterBackupDocument.init)
                exporting = backup != nil
            } label: { label("Save Backup …", "square.and.arrow.down") }
        } footer: {
            Text(fix.state == .original
                 ? "The values your own headphones hold now. FlyEQ also keeps a copy itself before it writes."
                 : "The factory values of your own headphones, not the fix: worked back from what they hold and checked byte for byte.")
        }
    }

    @ViewBuilder private var actionSection: some View {
        if model.isReady, let state = fix.state {
            let canFix = state == .original || state == .mixed
            let canGoBack = state == .fixed || state == .mixed || fix.canRecover(model)
            if canFix || canGoBack {
                Section {
                    if canFix {
                        Button { asking = true } label: {
                            label(state == .mixed ? "Finish the Bass Fix …" : "Turn On Bass Fix …", "wand.and.stars")
                        }
                    }
                    if canGoBack {
                        Button { goingBack = true } label: { label("Back to the Factory Values …", "arrow.uturn.backward") }
                    }
                } footer: {
                    Text("Experimental: tested by ear on one pair of headphones so far.")
                }
            }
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

    @ViewBuilder private func detail(_ title: LocalizedStringKey, _ symbol: String, _ which: Detail) -> some View {
        #if os(iOS)
        NavigationLink { page(which).auraPage() } label: { label(title, symbol) }
        #else
        Button(title) { opened = which }
        #endif
    }

    @ViewBuilder private func page(_ which: Detail) -> some View {
        switch which {
        case .data: LimiterDataView()
        case .log: LimiterLogView()
        }
    }
}

#if os(macOS)
/// A page of this feature as a sheet with "Done" (the Mac's settings window has no navigation).
struct MacSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var height: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 460, height: height)
    }
}
#endif

/// Before writing: what it does, how we know, what can go wrong. Turning the fix on needs the sentence typed out;
/// going back needs only the button. Then the live log and the result.
struct BassFixSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let fixed: Bool
    @State private var typed = ""
    @State private var musicPlays = false
    /// The iPhone itself is nearly empty and not charging: only a warning, the write takes seconds.
    @State private var phoneLow = false
    @FocusState private var focused: Bool

    /// The same in every language, as the maintainer wants it.
    static let sentence = "I UNDERSTAND THESE RISKS"

    private var fix: BassFix { model.bassFix }
    private var confirmed: Bool { !fixed || typed.trimmingCharacters(in: .whitespacesAndNewlines) == Self.sentence }

    /// Too little charge to be sure the write gets through. Without a reading it does not stand in the way.
    private var batteryLow: Bool {
        guard let battery = model.session.battery else { return false }
        // The weaker cup counts; 0 means it reports none.
        return [battery.left.percent, battery.right.percent].contains { $0 > 0 && $0 < 20 }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(fixed ? "Turn On Bass Fix" : "Back to the Factory Values")
                        .font(.app(.title2, weight: .demiBold))
                    if fix.isWriting || fix.outcome != nil {
                        progress
                    } else {
                        explanation
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            buttons.padding(16)
        }
        #if os(macOS)
        .frame(width: 460, height: fixed ? 700 : 420)
        #endif
        .animation(.smooth, value: fix.isWriting)
        .animation(.smooth, value: fix.outcome)
        .interactiveDismissDisabled(fix.isWriting)
        .onAppear { fix.clearOutcome() }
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

    // MARK: Before

    @ViewBuilder private var explanation: some View {
        if fixed {
            point("speaker.wave.3", "What it does", "A limiter in the Max V3 TB holds back loud bass from −5 dB on and pulls the whole song down with it. The fix raises that limit to 0 dB, full level. Clean Bass goes on with it, so your EQs do not distort.")
            point("magnifyingglass", "How we know", "We read the limiter from the firmware, compared it with nine other models and listened to different versions. So far on one pair of headphones.")
            Link(destination: LimiterAnalysis.url) { Label("Read the Whole Analysis", systemImage: "book") }
                .font(.app(.footnote, weight: .demiBold))
                .padding(.leading, 42)
            point("memorychip", "What is written", "16 of 960 bytes in the settings memory of both ear cups, in your headphones' own data. The firmware stays as it is. FlyEQ reads everything back and undoes it if something does not match.")
            point("exclamationmark.triangle", "The risks", "Loud bass reaches the drivers up to 5 dB louder, and nobody knows the long-term effect. If the connection breaks while writing, the ear cups can differ until you repair them here. You do this without any guarantee.")
            point("arrow.uturn.backward", "The way back", "“Back to the Factory Values” on this page puts the original bytes back. FlyEQ keeps them, and you can save them as a file.")
        } else {
            point("arrow.uturn.backward", "What happens", "FlyEQ puts the original 16 bytes back on both ear cups, checks them, and the limiter works as from the factory. Your EQs stay.")
        }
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
        if fixed {
            VStack(alignment: .leading, spacing: 8) {
                Text("Type “\(Self.sentence)” to go on:").font(.app(.subheadline, weight: .demiBold))
                TextField(text: $typed, prompt: Text(verbatim: Self.sentence)) { Text("Confirmation") }
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .focused($focused)
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    .submitLabel(.done)
                    #endif
            }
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

    // MARK: While and after

    @ViewBuilder private var progress: some View {
        switch fix.outcome {
        case nil:
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text("Writing. Leave the headphones on, stay close and keep FlyEQ open.").font(.app(.subheadline, weight: .demiBold))
            }
        case .done:
            point("checkmark.circle.fill", fixed ? "Bass Fix Written" : "Factory Values Restored",
                  "Both ear cups were read back and match. Now restart the headphones: put them in the case for a moment, then take them out.")
            if fixed {
                point("speaker.wave.1", "Start Quietly", "After the restart your EQs can play up to 5 dB louder than before.")
            }
        case .failed(let why):
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").font(.title3).foregroundStyle(AppColor.warn).frame(width: 30)
                Text(why).font(.app(.subheadline)).fixedSize(horizontal: false, vertical: true)
            }
        }
        LogLines(entries: fix.fixLog(model.session), compact: true)
            .padding(12)
            .background(AppColor.card, in: .rect(cornerRadius: 18, style: .continuous))
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if fix.outcome != nil {
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
                    .prominentButton()
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(role: .cancel) { dismiss() } label: { Text("Cancel").frame(maxWidth: .infinity) }
                    .glassButton()
                    .disabled(fix.isWriting)
                Button {
                    focused = false
                    Task { await fix.write(fixed: fixed, model) }
                } label: {
                    Text(fixed ? "Write to Headphones" : "Restore").frame(maxWidth: .infinity)
                }
                .prominentButton()
                .disabled(!confirmed || fix.isWriting || batteryLow || !model.isReady)
            }
        }
        .controlSize(.large)
    }
}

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
                    ContentUnavailableView("Nothing Written Yet", systemImage: "list.bullet.rectangle",
                                           description: Text("The steps show up here while FlyEQ writes."))
                } else {
                    Button {
                        copy(entries.map(LogLines.line).joined(separator: "\n"))
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy Log", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .glassButton()
                    LogLines(entries: entries, compact: false)
                }
            }
            .padding()
        }
        .navigationTitle("Live Log")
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
