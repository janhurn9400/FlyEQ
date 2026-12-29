import Foundation
import RaceKit
import SwiftUI

/// A local-only log of the plain-language wishes typed into the EQ Tuner and what it recognised. It never leaves the
/// device: it powers the "Describe Your Sound" settings page (review what you asked, and optionally share the wishes
/// FlyEQ *couldn't* read so the word list can improve — always a manual share, never an automatic upload).
enum TunerHistory {
    struct Entry: Codable, Identifiable {
        var id = UUID()
        var date = Date()
        var text: String
        /// A compact, human-readable account of the recognised changes ("+ Bass · − Höhen"), or empty when not understood.
        var summary: String
        var understood: Bool
    }

    private static let historyKey = "describe.history.v1"
    private static let keepKey = "describe.keepHistory"
    private static let maxEntries = 60

    /// Whether to keep a history at all (default on). Read directly so `record` can bail without a view.
    static var keeps: Bool {
        UserDefaults.standard.object(forKey: keepKey) as? Bool ?? true
    }

    static func all() -> [Entry] {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let list = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return list
    }

    /// Record one interpreted wish (newest first, capped). No-op while history is off.
    static func record(text: String, intent: EQTuner.Intent) {
        guard keeps else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let (summary, understood) = describe(intent)
        var list = all()
        list.insert(Entry(text: trimmed, summary: summary, understood: understood), at: 0)
        if list.count > maxEntries { list = Array(list.prefix(maxEntries)) }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: historyKey)
    }

    /// A compact summary of the recognised changes + whether anything was understood (edits or holds).
    private static func describe(_ intent: EQTuner.Intent) -> (String, Bool) {
        var parts = intent.edits.map { "\($0.direction == .reduce ? "−" : "+") \($0.target.label)" }
        parts += intent.holds.map { "= \($0.target.label)" }
        return (parts.joined(separator: " · "), !parts.isEmpty)
    }

    /// All wishes FlyEQ could not read as one prefilled GitHub issue (newest first); the user creates it there.
    static func issue(_ entries: [Entry]) -> IssueLink {
        IssueLink.unreadWishes(entries.filter { !$0.understood }.map(\.text), app: "\(BudsSettingsView.appVersion), \(platform)")
    }

    #if os(macOS)
    private static let platform = "macOS"
    #else
    private static let platform = "iOS"
    #endif

    /// Plain text of the wishes FlyEQ could not read, for a manual share (one per line).
    static func notUnderstoodExport(_ entries: [Entry]) -> String {
        let lines = entries.filter { !$0.understood }.map { $0.text }
        return (["FlyEQ — wishes the EQ Tuner couldn't read:", ""] + lines).joined(separator: "\n")
    }
}

/// Settings subpage for the "Describe your sound" feature: replay the intro, review past descriptions, and share the
/// ones that weren't understood so the word list can grow. All local; sharing is always user-initiated.
struct DescribeTunerSection: View {
    @AppStorage("describe.alwaysShowIntro") private var alwaysIntro = false
    @AppStorage("describe.keepHistory") private var keepHistory = true
    @State private var entries: [TunerHistory.Entry] = []
    @State private var showsHistory = false
    @Environment(\.openURL) private var openURL

    private var notUnderstood: [TunerHistory.Entry] { entries.filter { !$0.understood } }

    var body: some View {
        Group {
            Section {
                Toggle(isOn: $keepHistory.animation(.smooth)) {
                    Label("Keep a history", systemImage: "clock.arrow.circlepath")
                }
                if keepHistory {
                    if entries.isEmpty {
                        Text("Nothing yet — the sounds you describe will show up here.")
                            .foregroundStyle(.secondary)
                    } else {
                        #if os(macOS)
                        // Folded: the settings window is as tall as its content, and the list can be long.
                        DisclosureGroup(isExpanded: $showsHistory) { historyRows } label: {
                            LabeledContent("History", value: entries.count, format: .number)
                                // The system only reacts to the small arrow; the whole row should.
                                .contentShape(.rect)
                                .onTapGesture { withAnimation { showsHistory.toggle() } }
                        }
                        #else
                        historyRows
                        #endif
                    }
                }
            } header: {
                Text("Your Descriptions")
            } footer: {
                Text("To describe a sound, open one of your EQs and tap “Describe your sound”. The history is kept only on this device.")
            }

            if keepHistory, !notUnderstood.isEmpty {
                Section {
                    Button { openURL(TunerHistory.issue(entries).url) } label: {
                        Label("Report All on GitHub", systemImage: "exclamationmark.bubble")
                    }
                    ShareLink(item: TunerHistory.notUnderstoodExport(entries)) {
                        Label("Share the ones we couldn't read", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text("These are wishes FlyEQ didn't understand. Reporting them helps improve the word list: GitHub opens with all of them filled in (needs a free account), and you create the public issue there yourself. Nothing is ever sent automatically.")
                }
            }

            Section {
                Toggle(isOn: $alwaysIntro) {
                    Label("Show the intro every time", systemImage: "sparkles")
                }
            } header: {
                Text("Introduction")
            } footer: {
                Text("The short welcome the first time you describe a sound. Turn this on to enjoy it on every open.")
            }
        }
        .onAppear { entries = TunerHistory.all() }
    }

    @ViewBuilder private var historyRows: some View {
        ForEach(entries) { entry in historyRow(entry) }
        Button(role: .destructive) {
            TunerHistory.clear()
            withAnimation(.smooth) { entries = [] }
        } label: {
            Label("Clear History", systemImage: "trash")
        }
    }

    private func historyRow(_ entry: TunerHistory.Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: entry.understood ? "checkmark.circle.fill" : "questionmark.circle")
                .foregroundStyle(entry.understood ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(entry.understood ? entry.summary : String(localized: "Not understood"))
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}
