import RaceKit
import SwiftUI

/// "Help" for a pair of earbuds: the guides first, then what goes wrong with them, to find by one's own words or in the list.
/// A reference book: it needs no connection and sends nothing. For the Max V3 TB so far (`isShown`).
struct HelpView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var words = ""
    @State private var guide: HelpGuide?
    @State private var searches = false
    /// What the last search was about, for a report.
    @State private var asked = ""
    @State private var topic: HelpTopic?
    @AppStorage(AppStyle.themeKey) private var auraIndex = 0
    @AppStorage(AppStyle.customKey) private var auraCustom = AuraColors.default

    /// Only where the tips were tried or reported: the models with the Max V3 TB's firmware.
    static func isShown(_ model: AppModel) -> Bool { model.hasBassLimiter }

    private var typed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var theme: PresetTheme { AppStyle.auraTheme(index: auraIndex, custom: auraCustom) }

    private static let examples = [String(localized: "One side is quieter"), String(localized: "They won't connect to my iPhone"), String(localized: "The button does nothing")]

    var body: some View {
        Form {
            // The cards stand in the header: as rows they would be boxes in a box.
            Section {} header: {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Step by Step")
                    cards
                    Text("What Is Wrong?").padding(.top, 14)
                    #if os(macOS)
                    wrong
                    #endif
                }
            } footer: {
                #if os(macOS)
                tipsOnly
                #endif
            }
            #if os(iOS)
            // A row of its own here: the list moves everything below along while it opens, and keeps it above the keyboard.
            Section { wrong.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) } footer: { tipsOnly }
            #endif

            ForEach(HelpGroup.allCases) { group in
                Section(group.title) { ForEach(group.topics, id: \.self) { TopicRow(topic: $0) } }.auraRows()
            }

            Section {
                Link(destination: Studio.help.url) { Label("AirReps Studio", systemImage: "arrow.up.forward.square") }
                Button { report() } label: { Label("Report a Problem", systemImage: "exclamationmark.bubble") }
                    #if os(macOS)
                    .buttonStyle(.link)
                    #endif
            } header: {
                Text("If Nothing Helps")
            } footer: {
                Text("AirReps Studio is made by other people and knows more about firmware. Read its warnings before you install anything. A report opens on GitHub in your browser, where you can read it before you send it.")
            }
            .auraRows()
        }
        .formStyle(.grouped)
        .auraPage()
        .navigationTitle("Help")
        .navigationDestination(item: $topic) { HelpTopicView(topic: $0) }
        .onChange(of: topic) {
            guard topic != nil else { return }
            // Found: once the topic's page covers it the card is ready for the next question.
            asked = typed
            Task {
                try? await Task.sleep(for: .seconds(0.7))
                searches = false
                words = ""
            }
        }
        .sheet(item: $guide) { HelpGuideView(guide: $0, color: model.budsColor ?? .silver) }
        #if DEBUG
        // Screenshot hook: `-showGuide reconnect`.
        .onAppear { guide = UserDefaults.standard.string(forKey: "showGuide").flatMap(HelpGuide.init) }
        #endif
    }

    private var wrong: some View {
        WrongCard(words: $words, isOpen: $searches, examples: Self.examples, theme: theme) { topic = $0 }
            .textCase(nil)
            .foregroundStyle(.primary)
    }

    private var tipsOnly: some View { Text("These are tips, not a repair. Some things are a defect no app can fix.") }

    private var cards: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(HelpGuide.allCases) { g in
                    Button { guide = g } label: { GuideCard(guide: g, color: model.budsColor ?? .silver) }
                        .buttonStyle(.plain)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.never)
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
        .textCase(nil)
        .foregroundStyle(.primary)
    }

    private func report() {
        let name = CloneModels.model(id: model.myModel)?.name ?? model.shownChipName ?? "–"
        let firmware = model.isReady ? model.session.chip?.firmware : model.currentProfile?.firmware
        #if os(iOS)
        let system = "iOS"
        #else
        let system = "macOS"
        #endif
        openURL(IssueLink.problem(typed.isEmpty ? asked : typed, earbuds: name, firmware: firmware, app: "\(BudsSettingsView.appVersion), \(system)").url)
    }
}

private struct TopicRow: View {
    let topic: HelpTopic

    var body: some View {
        NavigationLink { HelpTopicView(topic: topic) } label: {
            Label { Text(topic.title) } icon: { Image(systemName: topic.symbol).foregroundStyle(.tint).frame(width: 28) }
        }
    }
}

/// A guide's card: its picture at rest, its name and what it can help with.
private struct GuideCard: View {
    let guide: HelpGuide
    let color: HeadsetColor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .frame(height: 132)
                .overlay { still.offset(y: isClose ? 16 : 0) }
                .clipped()
                // Runs out softly above the text; at the other edges the card itself cuts it off.
                .mask { LinearGradient(stops: [.init(color: .black, location: isClose ? 0.72 : 1), .init(color: isClose ? .clear : .black, location: 1)], startPoint: .top, endPoint: .bottom) }
                .padding([.horizontal, .top], -14)
            Text(guide.title).font(.app(.headline)).lineLimit(2)
            Text(guide.purpose).font(.app(.footnote)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .padding(14)
        .frame(width: 176, height: 246, alignment: .topLeading)
        .background(AppColor.card)
        .clipShape(.rect(cornerRadius: 22))
        .contentShape(.rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// Close up it fills the card and runs over its edges; whole it stays inside.
    private var isClose: Bool { guide == .reset || guide == .pairing }
    private static let side: CGFloat = 206, wholeSide: CGFloat = 138

    @ViewBuilder private var still: some View {
        switch guide {
        case .restart: ScenePicture(.scene(CaseScene(color: color, way: 0.8, alone: 1)), side: Self.wholeSide)
        case .reset, .pairing:
            let scene = GuideScene(color: color, near: 1)
            ZStack {
                ScenePicture(.guide(scene), side: Self.side)
                ForEach(guide == .reset ? [GuideScene.Control.button, .crown] : [.button], id: \.self) { control in
                    let spot = scene.spot(control)
                    HeldGlow(control: control, side: Self.side).position(x: spot.x * Self.side, y: spot.y * Self.side)
                }
            }
            .frame(width: Self.side, height: Self.side)
        case .reconnect:
            HStack(spacing: 10) {
                Image(systemName: "laptopcomputer").font(.system(size: 34, weight: .light))
                Image(systemName: "arrow.left.arrow.right").foregroundStyle(.tint)
                Image(systemName: "iphone").font(.system(size: 34, weight: .light))
            }
        case .fit: ScenePicture(.guide(GuideScene(color: color, slid: 1)), side: Self.wholeSide)
        }
    }
}

/// What can be done about one topic, each with where it comes from.
struct HelpTopicView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    let topic: HelpTopic
    @State private var guide: HelpGuide?
    @State private var compares = false

    var body: some View {
        Form {
            ForEach(topic.tips) { tip in
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tip.text).fixedSize(horizontal: false, vertical: true)
                        HelpOriginLabel(origin: tip.origin)
                    }
                    .padding(.vertical, 2)
                    if let action = tip.action { button(action) }
                }
                .auraRows()
            }
            Section {} footer: {
                Text("If none of this helps, FlyEQ does not know more about it.")
            }
        }
        .formStyle(.grouped)
        .auraPage()
        .navigationTitle(topic.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #else
        // A window made by hand does not get the stack's own back button.
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { dismiss() } label: { Label("Back", systemImage: "chevron.backward") }
                    .keyboardShortcut("[", modifiers: .command)
            }
        }
        #endif
        .sheet(item: $guide) { HelpGuideView(guide: $0, color: model.budsColor ?? .silver) }
        .sheet(isPresented: $compares) { SidesView() }
    }

    @ViewBuilder private func button(_ action: HelpTip.Action) -> some View {
        switch action {
        case .guide(let g): row(g.title, "play.circle.fill") { guide = g }
        case .compare: row("Check Left and Right", "ear.badge.waveform") { compares = true }
        case .describe:
            row("Describe Your Sound", "sparkles") {
                #if os(macOS)
                if let id = model.newCustom() { MenuBarController.shared?.showDescribe(new: id) }
                #else
                model.describeRequest = model.newCustom()
                #endif
            }
        case .cleanBass:
            #if os(macOS)
            row("Open Settings", "gearshape") { MenuBarController.shared?.showSettings(.sound) }
            #else
            NavigationLink { ExperimentalSettingsView() } label: { Label("Experimental Settings", systemImage: "flask.fill") }
            #endif
        case .battery:
            #if os(macOS)
            row("Battery", "battery.75percent") { MenuBarController.shared?.showBattery() }
            #else
            NavigationLink { BatteryView() } label: { Label("Battery", systemImage: "battery.75percent") }
            #endif
        case .studio(let page): row("Open AirReps Studio", "arrow.up.forward.square") { openURL(page.url) }
        }
    }

    private func row(_ title: LocalizedStringKey, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        #if os(macOS)
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        #endif
    }
}

#if os(macOS)
/// The help window: its pages open inside it, with the system's back button.
struct HelpWindow: View {
    var body: some View {
        NavigationStack { HelpView() }.frame(width: 480, height: 700)
    }
}
#endif
