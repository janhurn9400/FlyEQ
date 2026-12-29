#if os(iOS)
import RaceKit
import SwiftUI

/// iPhone / iPad home screen: a native inset-grouped list; toolbar and controls use Liquid Glass.
/// Wide screens (iPad, the inner screen of a foldable iPhone) show Overview and Equalizer side by side under one
/// aura instead of stretching each list across the whole width.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var editing: UUID?
    #if DEBUG
    /// Debug launch argument `-showGallery` opens the gallery straight away.
    @State private var showGallery = ProcessInfo.processInfo.arguments.contains("-showGallery")
    #else
    @State private var showGallery = false
    #endif
    /// "New EQ" with the list full: pick an EQ to delete first.
    @State private var makeRoomForNew = false
    @State private var sharing: UUID?
    @State private var importRoute: PresetImportRoute?
    @State private var tab = HomeTab.overview
    /// Experimental Settings, opened from the bass fix note.
    @State private var showExperimental = false
    /// Width of the overview column in the wide layout, so the split lies on the screen's middle (the hinge of a
    /// foldable).
    @Namespace private var zoomSpace
    @State private var hingeSplit: CGFloat = 0
    /// The trailing inset the overview's navigation stack takes in the wide layout, though it doesn't reach that edge.
    @State private var overviewInset: CGFloat = 0

    enum HomeTab: Hashable { case overview, equalizer, settings }

    private var wide: Bool { sizeClass == .regular }

    var body: some View {
        tabs
        .modifier(SharingSheets(sharing: $sharing))
        .environment(\.zoomSpace, zoomSpace)
        .budsDialogs()
        .modifier(LibraryConfirmation())
        // Undo for deleting, replacing on the buds, taking over a collection: above the tab bar.
        .overlay(alignment: .bottom) {
            UndoToast().padding(.bottom, 70).padding(.horizontal, 16)
        }
        .animation(.smooth, value: model.undoOffer?.id)
        // From Files, the camera or Photos: parsed and checked, then shown in the import preview.
        .modifier(PresetImportMenu(route: $importRoute))
    }

    @ViewBuilder private var statusSections: some View {
        Section {
            StatusHeader().liveRow()
            if !model.isUnsupported, model.hint != nil || model.readOnlyNotice != nil || model.experimentalNotice != nil { HintText() }
            // Unverified buds that still answer (battery or settings): the way to unlock them right here, not only in
            // Settings (issue #1: the reporter did not find the export). Which model they are is asked only while that is
            // open, and models with full support need no report; both stay in Settings › About These Earbuds.
            if model.isReady, !model.isUnsupported, !model.session.isSilent, model.session.writeAccess != .verified {
                if let q = model.modelQuestion {
                    ModelPicker(key: q.key, candidates: q.candidates)
                }
                if !model.isConfirmedModel { DiagnosticsExportButton() }
            }
        }
        .auraRows()
        if model.newEarbuds != nil || model.connectedProfile != nil || model.switchOffer != nil {
            Section { ProfileBanner().padding(.vertical, 4).liveRow() }.auraRows()
        }
        if model.suggestsBassFix {
            Section { BassFixSuggestion { showExperimental = true }.padding(.vertical, 6) }.auraRows()
        }
        if model.errorMessage != nil {
            Section { ErrorBanner() }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        }
    }

    /// Phones: one tab each for overview, equalizer and settings. Wide screens: the overview stays on the left and
    /// the tabs switch only the right column (equalizer or settings), so the quick settings stay at hand.
    private var tabs: some View {
        tabView
            // Like Apple's own apps: scrolling down shrinks the tab bar to the selected tab, scrolling up brings it back.
            .minimizingTabBar()
    }

    private var tabView: some View {
        TabView(selection: Binding(get: { wide && tab == .overview ? .equalizer : tab }, set: { tab = $0 })) {
            if !wide {
                Tab("Overview", systemImage: model.budsSymbol, value: HomeTab.overview) { overview }
            }
            Tab("Equalizer", systemImage: "slider.vertical.3", value: HomeTab.equalizer) {
                if wide { sideBySide { equalizer } } else { equalizer }
            }
            Tab("Settings", systemImage: "gearshape", value: HomeTab.settings) {
                if wide { sideBySide { settings } } else { settings }
            }
        }
        // The setup made a new EQ to describe: its editor opens in the equalizer tab.
        .onChange(of: model.describeRequest, initial: true) { _, id in
            if let id { tab = .equalizer; editing = id }
        }
    }

    /// Wide screens: the overview next to `right`, split at the screen's middle so on a foldable it runs along the
    /// hinge; one aura behind both columns.
    private func sideBySide(@ViewBuilder _ right: () -> some View) -> some View {
        HStack(spacing: 0) {
            // Each column is phone-sized: compact list margins, the same on both sides of the hinge.
            // The navigation stack takes the window's whole trailing inset (the foldable's status strip and the tab
            // bar) even though the column ends at the hinge, which pushed the rows and the pull-to-refresh spinner
            // off-centre. So the stack is that inset wider, and the part beyond the hinge is cut off.
            overview
                .environment(\.horizontalSizeClass, .compact)
                .frame(width: hingeSplit > 0 ? hingeSplit + overviewInset : nil)
                .frame(width: hingeSplit > 0 ? hingeSplit : nil, alignment: .leading)
                .frame(maxWidth: hingeSplit > 0 ? nil : .infinity)
                .clipped()
            right()
                .environment(\.horizontalSizeClass, .compact)
                .environment(\.isRightColumn, true)
                .frame(maxWidth: .infinity)
        }
        // The middle of the whole screen, safe areas included (the foldable's status strip and the tab bar sit on
        // the trailing edge).
        .onGeometryChange(for: CGFloat.self) { proxy in
            let frame = proxy.frame(in: .global), insets = proxy.safeAreaInsets
            return (frame.minX - insets.leading + frame.maxX + insets.trailing) / 2 - frame.minX
        } action: { hingeSplit = $0 }
        .auraBackdrop()
    }

    private var settings: some View {
        NavigationStack {
            BudsSettingsView()
                .readableWidth()
                .columnTitleMargin()
        }
    }

    /// Quick settings: battery, noise control and the most used switches.
    private var overview: some View {
        NavigationStack {
            List {
                statusSections
                if model.isUnsupported {
                    Section { UnsupportedCard().padding(.vertical, 6) }.auraRows()
                } else if model.hasNoEarbuds {
                    Section { NoEarbudsCard() }.auraRows()
                    if model.offersUnknownReport {
                        Section { UnknownEarbudsCard().padding(.vertical, 6) }.auraRows()
                    }
                } else if model.newEarbuds == nil, !model.viewsOtherThanConnected {
                    Section("Battery") {
                        BatteryRow(battery: model.battery, headphones: model.isHeadphones, showsLid: !model.isBES, color: model.budsColor)
                            .padding(.vertical, 6)
                            .liveRow()
                        NavigationLink { BatteryView() } label: { BatteryRemainingLabel() }
                    }
                    .auraRows()
                    Section("Noise Control") {
                        NoiseControlPicker()
                            .listRowInsets(EdgeInsets(top: 12, leading: 10, bottom: 12, trailing: 10))
                            // The separator would start where the centred mode name starts.
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                            .liveRow()
                        if model.noiseControl == .anc {
                            OptionPicker(option: .ancFilter, showsDetail: false)
                        }
                        OptionToggle(option: .conversationAwareness, showsDetail: false)
                    }
                    .auraRows()
                    Section {
                        OptionToggle(option: .gameMode, showsDetail: false)
                    }
                    .auraRows()
                }
            }
            .listStyle(.insetGrouped)
            .auraPage()
            .animation(.smooth, value: model.errorMessage)
            .animation(.smooth, value: model.suggestsBassFix)
            .refreshable { await model.refreshNow() }
            .navigationTitle("FlyEQ")
            .navigationDestination(isPresented: $showExperimental) { ExperimentalSettingsView() }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { overviewInset = $0 }
        }
    }

    /// Factory presets and the user's own EQs.
    private var equalizer: some View {
        NavigationStack {
            List {
                if model.errorMessage != nil {
                    Section { ErrorBanner() }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                if model.hasNoEarbuds {
                    Section { NoEarbudsCard() }.auraRows()
                } else if model.newEarbuds != nil {
                    Section { ProfileBanner().padding(.vertical, 4).liveRow() }.auraRows()
                } else {
                Section {
                    ForEach(model.availablePresets) { preset in
                        Button { model.setEQ(preset) } label: {
                            EQRowLabel(title: model.presetName(preset), symbol: preset.symbol,
                                       selected: model.eqChoice == .preset(preset), pending: model.pendingEQ == preset,
                                       curve: model.stockCurves[preset]?.responseDB(at: PEQFit.grid), centered: true)
                        }
                        .disabled(!model.canWrite)
                    }
                } header: {
                    Text("Stock Equalizer")
                } footer: {
                    if let reason = model.eqLockedReason { Text(reason) } else { BESForeignEQNote() }
                }
                .auraRows()

                if !model.budsEQs.isEmpty || !model.unknownSlots.isEmpty {
                    Section {
                        ForEach(model.budsEQs) { eq in customRow(eq) }
                        ForEach(model.unknownSlots) { slot in unknownSlotRow(slot) }
                    } header: {
                        Label("Custom Equalizer · On the Earbuds", systemImage: model.budsSymbol)
                    } footer: {
                        Text("Saved on the earbuds (up to 4): they sound like this without the app and after a restart.")
                    }
                    .auraRows()
                }

                if !model.appOnlyEQs.isEmpty || model.customEQs.isEmpty {
                Section {
                    ForEach(model.appOnlyEQs) { eq in customRow(eq) }
                    if model.customEQs.isEmpty {
                        // First visit: say what the + menu does instead of an empty section.
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Build your own EQ, or let FlyEQ find one by comparing two versions of your music.")
                                .font(.app(.subheadline))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Button("New EQ", systemImage: "plus") { editing = model.newCustom() }
                                    .prominentButton()
                                Button("Find My Sound", systemImage: "music.note.list") {
                                    SoundFinder.open(model, from: "sound.empty")
                                }
                                .glassButton()
                                .disabled(!model.canUseHearing)
                                .zoomSource("sound.empty")
                            }
                        }
                        .padding(.vertical, 6)
                    }
                } header: {
                    Label(model.isBES ? LocalizedStringKey("Custom Equalizer") : model.budsEQs.isEmpty ? LocalizedStringKey("Custom Equalizer · Only in the App") : LocalizedStringKey("Only in the App"), systemImage: "iphone")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if model.isBES {
                            Text("The earbuds keep the EQ you pick, also without the app and after a restart. Swipe left to delete, right to edit or share.")
                        } else {
                        Text("To try out: not saved on the earbuds, they play only while FlyEQ is connected. The icon on the right moves an EQ to the earbuds or swaps it with one there. Swipe left to delete, right to edit or share.")
                        }
                        if !model.canAddEQ { EQLimitNote() }
                    }
                }
                .auraRows()
                }

                Section {
                    Button { showGallery = true } label: {
                        HStack {
                            Label("Preset Gallery", systemImage: "square.grid.2x2")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(.rect)
                    }
                    .foregroundStyle(.primary)
                } footer: {
                    Text("EQs shared by other FlyEQ users: listen, then add the ones you like.")
                }
                .auraRows()
                }
            }
            .listStyle(.insetGrouped)
            .auraPage()
            .animation(.smooth, value: model.errorMessage)
            .animation(.smooth, value: model.customEQs)
            .sensoryFeedback(.selection, trigger: model.eqChoice)
            .readableWidth()
            .columnTitleMargin()
            .navigationTitle("Equalizer")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { addMenu }
            }
            .navigationDestination(isPresented: $showGallery) { GalleryView() }
            .makeRoom($makeRoomForNew) { editing = model.newCustom() }
            .navigationDestination(item: $editing) { id in
                EQEditorView(id: id, onSwitch: { editing = $0 })
                    .id(id)
                    .zoomed(from: id.uuidString)
            }
        }
        // A focused editor: the tab bar goes away while it is open, like Photos' detail view. Driven from the stack by
        // `editing`, not from the zoomed page itself: there it came back late, or not at all, after going back.
        .toolbar(editing == nil ? .automatic : .hidden, for: .tabBar)
        .animation(.smooth, value: editing == nil)
    }

    /// "+" in the toolbar: a new EQ, one found by ear, or one from a file, QR code or link.
    private var addMenu: some View {
        Menu {
            Button("New EQ", systemImage: "plus") {
                if model.canAddEQ { editing = model.newCustom() } else { makeRoomForNew = true }
            }
            Button("Find My Sound", systemImage: "music.note.list") { SoundFinder.open(model, from: "sound.list") }
                .disabled(!model.canUseHearing)
            Menu {
                Button("From the Gallery", systemImage: "square.grid.2x2") { showGallery = true }
                PresetImportItems(route: $importRoute)
            } label: {
                Label("Import Preset", systemImage: "square.and.arrow.down")
            }
        } label: {
            Label("Add EQ", systemImage: "plus")
        }
        // Not disabled when the list is full: each way in asks which EQ makes room (found sounds and imports on their
        // result or preview), so the user learns why instead of finding a dead button.
        .zoomSource("sound.list")
    }

    /// A slot holding a curve this device does not know (saved from another device or app): play it, or take it in.
    private func unknownSlotRow(_ slot: CustomSlot) -> some View {
        HStack {
            Button { model.playSlot(slot.index) } label: {
                EQRowLabel(title: String(localized: "EQ on the Earbuds · Slot \(slot.index + 1)"), symbol: model.budsSymbol,
                           selected: model.eqChoice == .slot(slot.index), pending: model.pendingSlot == slot.index)
            }
            .disabled(!model.canWrite || slot.selection == nil)
            if case .bands = slot.content {
                Button("Add to the App", systemImage: "plus") { editing = model.adoptSlot(slot) }
                    .labelStyle(.iconOnly)
                    .glassButton()
                    .buttonBorderShape(.circle)
                    .controlSize(.small)
                    .disabled(!model.canAddEQ)
            }
        }
        .contextMenu {
            if case .bands = slot.content {
                Button("Add to the App", systemImage: "plus") { editing = model.adoptSlot(slot) }
            }
        }
    }

    private func customRow(_ eq: CustomEQ) -> some View {
        HStack {
            Button { model.applyCustom(eq.id) } label: {
                EQRowLabel(title: eq.name, symbol: eq.rowSymbol,
                           selected: model.eqChoice == .custom(eq.id),
                           pending: (model.isSendingCustom && model.activeCustomID == eq.id)
                               || (model.pendingSlot != nil && model.pendingSlot == model.savedSlot(eq)?.index),
                           curve: AirohaPEQ.responseDB(eq.bands, at: PEQFit.grid), centered: false,
                           subtitle: eq.rowSubtitle)
            }
            .disabled(!model.canWrite)
            BudsStatusButton(eq: eq)
            // Bordered, not glass: the system's long-press lift snapshots the row, and a glass button is drawn
            // outside that snapshot (the row vanished and the button floated on its own).
            Button("Edit", systemImage: "slider.horizontal.3") { editing = eq.id }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .foregroundStyle(.primary)
                .buttonBorderShape(.circle)
                .controlSize(.small)
        }
        .contextMenu {
            Button("Edit", systemImage: "slider.horizontal.3") { editing = eq.id }
            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateCustom(eq.id) }
                .disabled(!model.canAddEQ)
            Button("Share …", systemImage: "square.and.arrow.up") { sharing = eq.id }
            WriteToBudsButton(eq: eq)
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { model.deleteCustom(eq.id) }
        } preview: {
            // Long press: the EQ's curve large, above the menu (like a photo's preview in Photos).
            VStack(alignment: .leading, spacing: 10) {
                Text(eq.name).font(.app(.headline, weight: .bold))
                EQGraph(bands: eq.bands, selected: .constant(-1), showsPoints: false) { _, _ in }
                    .frame(height: 150)
            }
            .padding(18)
            .frame(width: 320)
            .background(.background)
        }
        .zoomSource(eq.id.uuidString)
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive) { model.deleteCustom(eq.id) }
                .tint(.red)
            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateCustom(eq.id) }
                .tint(.indigo)
                .disabled(!model.canAddEQ)
        }
        .swipeActions(edge: .leading) {
            Button("Edit", systemImage: "slider.horizontal.3") { editing = eq.id }
                .tint(AppColor.accent)
            Button("Share", systemImage: "square.and.arrow.up") { sharing = eq.id }
                .tint(.purple)
        }
    }
}

/// Share panel for a custom EQ and the confirmation for a received preset.
private struct SharingSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var sharing: UUID?
    @AppStorage(SetupView.doneKey) private var setupDone = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: Binding(get: { !setupDone || SetupView.forced }, set: { _ in })) {
                SetupView { setupDone = true; SetupView.forced = false }
                    .environment(model)
            }
            .sheet(item: $sharing) { id in
                ShareView(id: id)
                    .presentationDragIndicator(.visible)
                    .presentationBackground { GlassAuraBackground(theme: PresetTheme.at(model.customEQ(id)?.effectiveTheme ?? 0)) }
                    .zoomed(from: id.uuidString)
            }
            .sheet(item: Binding(get: { model.incomingPreset }, set: { model.incomingPreset = $0 })) { incoming in
                ImportView(preset: incoming.preset, note: incoming.note) { model.incomingPreset = nil }
                    .presentationDragIndicator(.visible)
                    .presentationBackground { GlassAuraBackground(theme: PresetTheme.at(incoming.preset.theme)) }
            }
            .hearingTestSheet(model)
            .soundFinderSheet(model)
    }
}

/// One EQ row in the iPhone list: icon, name, and a checkmark or spinner.
private struct EQRowLabel: View {
    let title: String
    let symbol: String
    let selected: Bool
    let pending: Bool
    /// The curve on `PEQFit.grid` (dB), drawn small next to the name; nil: none known.
    var curve: [Double]? = nil
    /// Factory curves are drawn around their mean (their level says little), custom curves around 0 dB.
    var centered = false
    /// A second line under the name; marks an EQ from "Find my sound", whose icon is then always tinted.
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .frame(width: 24)
                // Explicit grey: inside a button `.secondary` resolves to a faint tint, which reads as "selected".
                .foregroundStyle(selected || subtitle != nil ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.app(.body, weight: selected ? .demiBold : .medium))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.app(.caption, weight: .medium))
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                }
            }
            Spacer()
            if let curve {
                MiniCurve(response: curve, centered: centered)
                    .stroke(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.secondary.opacity(0.6)),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    .frame(width: 56, height: 22)
                    .animation(.smooth, value: curve)
            }
            if pending, !selected { ProgressView().controlSize(.small) }
            if selected {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.tint)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .contentShape(.rect)
        .animation(.smooth(duration: 0.25), value: selected)
    }
}
extension EnvironmentValues {
    /// Inside the right column of the wide layout.
    @Entry var isRightColumn = false
}

private extension View {
    /// The navigation bar takes its side margins from the window's edges, so in the right column, which doesn't touch
    /// the leading edge, the large title sat flush on the column's edge, left of the cards. This gives the bar the
    /// list's own inset there.
    func columnTitleMargin() -> some View { background(ColumnTitleMargin()) }
}

private struct ColumnTitleMargin: View {
    @Environment(\.isRightColumn) private var isRightColumn
    var body: some View { if isRightColumn { BarMargins(margin: ReadableWidth.listInset) } }
}

/// Sets the side margins of the enclosing navigation bar.
private struct BarMargins: UIViewControllerRepresentable {
    var margin: CGFloat
    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ probe: Probe, context: Context) {
        probe.margin = margin
        probe.apply()
    }

    final class Probe: UIViewController {
        var margin: CGFloat = 0
        override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); apply() }
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); apply() }
        func apply() {
            guard let bar = navigationController?.navigationBar else { return }
            bar.preservesSuperviewLayoutMargins = false
            bar.directionalLayoutMargins.leading = margin
            bar.directionalLayoutMargins.trailing = margin
        }
    }
}

#endif
