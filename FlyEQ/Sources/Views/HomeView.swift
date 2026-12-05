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
    @State private var sharing: UUID?
    @State private var importRoute: PresetImportRoute?
    @State private var tab = HomeTab.overview
    /// Width of the overview column in the wide layout, so the split lies on the screen's middle (the hinge of a
    /// foldable).
    @State private var hingeSplit: CGFloat = 0

    enum HomeTab: Hashable { case overview, equalizer, settings }

    private var wide: Bool { sizeClass == .regular }

    var body: some View {
        tabs
        .modifier(SharingSheets(sharing: $sharing))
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
            StatusHeader()
            if !model.isUnsupported, model.hint != nil || model.readOnlyNotice != nil || model.experimentalNotice != nil { HintText() }
            // Unverified buds that still answer (battery or settings): the way to unlock them right here, not only in
            // Settings (issue #1: the reporter did not find the export).
            if model.isReady, !model.isUnsupported, model.session.writeAccess != .verified {
                if let key = CloneModels.key(chipName: model.session.chip?.name) {
                    ModelPicker(key: key, candidates: CloneModels.candidates(chipName: model.session.chip?.name))
                }
                DiagnosticsExportButton()
            }
        }
        .auraRows()
        if model.errorMessage != nil {
            Section { ErrorBanner() }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        }
    }

    /// Phones: one tab each for overview, equalizer and settings. Wide screens: the overview stays on the left and
    /// the tabs switch only the right column (equalizer or settings), so the quick settings stay at hand.
    private var tabs: some View {
        TabView(selection: Binding(get: { wide && tab == .overview ? .equalizer : tab }, set: { tab = $0 })) {
            if !wide {
                Tab("Overview", systemImage: "earbuds", value: HomeTab.overview) { overview }
            }
            Tab("Equalizer", systemImage: "slider.vertical.3", value: HomeTab.equalizer) {
                if wide { sideBySide { equalizer } } else { equalizer }
            }
            Tab("Settings", systemImage: "gearshape", value: HomeTab.settings) {
                if wide { sideBySide { settings } } else { settings }
            }
        }
    }

    /// Wide screens: the overview next to `right`, split at the screen's middle so on a foldable it runs along the
    /// hinge; one aura behind both columns.
    private func sideBySide(@ViewBuilder _ right: () -> some View) -> some View {
        HStack(spacing: 0) {
            // Each column is phone-sized: compact list margins, the same on both sides of the hinge.
            overviewList(title: true)
                .environment(\.horizontalSizeClass, .compact)
                .frame(width: hingeSplit > 0 ? hingeSplit : nil)
                .frame(maxWidth: hingeSplit > 0 ? nil : .infinity)
            right()
                .environment(\.horizontalSizeClass, .compact)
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
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink { LogView() } label: {
                            Label("Debug-Log", systemImage: "list.bullet.rectangle")
                        }
                    }
                }
        }
    }

    /// Quick settings: battery, noise control and the most used switches.
    private var overview: some View {
        NavigationStack {
            overviewList(title: false)
                .navigationTitle("FlyEQ")
        }
    }

    /// The overview's list. In the wide layout it stands without a navigation stack and brings its own title: a
    /// navigation stack hands its page the window's whole trailing inset (the foldable's status strip and the tab
    /// bar) even when the column ends at the hinge, which pushed the rows and the pull-to-refresh spinner off-centre.
    private func overviewList(title: Bool) -> some View {
        List {
            if title {
                // The large title of a navigation bar, which this column doesn't have (see `sideBySide`).
                Section {
                    Text(verbatim: "FlyEQ").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 0))
            }
            statusSections
            if model.isUnsupported {
                Section { UnsupportedCard().padding(.vertical, 6) }.auraRows()
            } else {
                if model.offersUnknownReport {
                    Section { UnknownEarbudsCard().padding(.vertical, 6) }.auraRows()
                }
                Section("Battery") {
                    BatteryRow(battery: model.session.battery)
                        .padding(.vertical, 6)
                }
                .auraRows()
                Section("Noise Control") {
                    NoiseControlPicker()
                        .listRowInsets(EdgeInsets(top: 12, leading: 10, bottom: 12, trailing: 10))
                    if model.session.noiseControl == .anc {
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
        // Without a navigation stack the list loses its trailing margin; the same margins as the column next to it.
        .contentMargins(.horizontal, title ? 20 : nil, for: .scrollContent)
        // The title on the same line as the navigation title of the column next to it, the first card level with
        // that column's first card.
        .contentMargins(.top, title ? 26 : nil, for: .scrollContent)
        .auraPage()
        .animation(.smooth, value: model.errorMessage)
        .refreshable { await model.refreshNow() }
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
                Section("Stock Equalizer") {
                    ForEach(EQPreset.allCases) { preset in
                        Button { model.setEQ(preset) } label: {
                            EQRowLabel(title: model.presetName(preset), symbol: preset.symbol,
                                       selected: model.eqChoice == .preset(preset), pending: model.pendingEQ == preset)
                        }
                        .disabled(!model.canWrite)
                    }
                }
                .auraRows()

                if !model.budsEQs.isEmpty {
                    Section {
                        ForEach(model.budsEQs) { eq in customRow(eq) }
                    } header: {
                        Label("Custom Equalizer · On the Earbuds", systemImage: "earbuds")
                    } footer: {
                        Text("Saved on the earbuds (up to 4): they sound like this without the app and after a restart.")
                    }
                    .auraRows()
                }

                Section {
                    ForEach(model.appOnlyEQs) { eq in customRow(eq) }
                    Button {
                        editing = model.newCustom()
                    } label: {
                        Label("New EQ", systemImage: "plus.circle.fill")
                            .font(.app(.body, weight: .demiBold))
                            .foregroundStyle(.tint)
                    }
                    .disabled(model.customEQs.count >= 30)
                    Menu {
                        PresetImportItems(route: $importRoute)
                    } label: {
                        Label("Import Preset", systemImage: "square.and.arrow.down")
                            .font(.app(.body, weight: .demiBold))
                            .foregroundStyle(.tint)
                    }
                    .disabled(model.customEQs.count >= 30)
                } header: {
                    Label(model.budsEQs.isEmpty ? LocalizedStringKey("Custom Equalizer · Only in the App") : LocalizedStringKey("Only in the App"), systemImage: "iphone")
                } footer: {
                    Text("To try out: not saved on the earbuds, they play only while FlyEQ is connected. The icon on the right moves an EQ to the earbuds or swaps it with one there. Swipe left to delete, right to edit or share.")
                }
                .auraRows()

            }
            .listStyle(.insetGrouped)
            .auraPage()
            .animation(.smooth, value: model.errorMessage)
            .animation(.smooth, value: model.customEQs)
            .sensoryFeedback(.selection, trigger: model.eqChoice)
            .readableWidth()
            .navigationTitle("Equalizer")
            .navigationDestination(item: $editing) { id in EQEditorView(id: id) }
        }
    }

    private func customRow(_ eq: CustomEQ) -> some View {
        HStack {
            Button { model.applyCustom(eq.id) } label: {
                EQRowLabel(title: eq.name, symbol: "waveform.path.ecg",
                           selected: model.eqChoice == .custom(eq.id),
                           pending: (model.isSendingCustom && model.activeCustomID == eq.id)
                               || (model.pendingSlot != nil && model.pendingSlot == model.savedSlot(eq)?.index))
            }
            .disabled(!model.canWrite)
            BudsStatusButton(eq: eq)
            Button("Edit", systemImage: "slider.horizontal.3") { editing = eq.id }
                .labelStyle(.iconOnly)
                .glassButton()
                .buttonBorderShape(.circle)
                .controlSize(.small)
        }
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive) { model.deleteCustom(eq.id) }
                .tint(.red)
            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateCustom(eq.id) }
                .tint(.indigo)
        }
        .swipeActions(edge: .leading) {
            Button("Edit", systemImage: "slider.horizontal.3") { editing = eq.id }
                .tint(AppColor.accent)
            Button("Share", systemImage: "square.and.arrow.up") { sharing = eq.id }
                .tint(.purple)
        }
        .contextMenu {
            Button("Edit", systemImage: "slider.horizontal.3") { editing = eq.id }
            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateCustom(eq.id) }
            Button("Share …", systemImage: "square.and.arrow.up") { sharing = eq.id }
            WriteToBudsButton(eq: eq)
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { model.deleteCustom(eq.id) }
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
            }
            .sheet(item: Binding(get: { model.incomingPreset }, set: { model.incomingPreset = $0 })) { incoming in
                ImportView(preset: incoming.preset) { model.incomingPreset = nil }
                    .presentationDragIndicator(.visible)
                    .presentationBackground { GlassAuraBackground(theme: PresetTheme.at(incoming.preset.theme)) }
            }
    }
}

/// One EQ row in the iPhone list: icon, name, and a checkmark or spinner.
private struct EQRowLabel: View {
    let title: String
    let symbol: String
    let selected: Bool
    let pending: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .frame(width: 24)
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            Text(title)
                .font(.app(.body, weight: selected ? .demiBold : .medium))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
            Spacer()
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
#endif
