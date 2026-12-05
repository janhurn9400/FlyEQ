#if os(iOS)
import RaceKit
import SwiftUI

/// iPhone / iPad home screen: a native inset-grouped list; toolbar and controls use Liquid Glass.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: UUID?
    @State private var sharing: UUID?
    @State private var importRoute: PresetImportRoute?

    var body: some View {
        TabView {
            Tab("Übersicht", systemImage: "earbuds") { overview }
            Tab("Equalizer", systemImage: "slider.vertical.3") { equalizer }
            Tab("Einstellungen", systemImage: "gearshape") {
                NavigationStack {
                    BudsSettingsView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                NavigationLink { LogView() } label: {
                                    Label("Debug-Log", systemImage: "list.bullet.rectangle")
                                }
                            }
                        }
                }
            }
        }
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

    /// Quick settings: battery, noise control and the most used switches.
    private var overview: some View {
        NavigationStack {
            List {
                statusSections
                if model.isUnsupported {
                    Section { UnsupportedCard().padding(.vertical, 6) }.auraRows()
                } else {
                    if model.offersUnknownReport {
                        Section { UnknownEarbudsCard().padding(.vertical, 6) }.auraRows()
                    }
                    Section("Akku") {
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
            .auraPage()
            .animation(.smooth, value: model.errorMessage)
            .refreshable { await model.refreshNow() }
            .navigationTitle("FlyEQ")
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
                Section("Werks-Equalizer") {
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
                        Label("Eigene Equalizer · Auf den Buds", systemImage: "earbuds")
                    } footer: {
                        Text("Gespeichert auf den Buds (höchstens 4): klingen auch ohne App und nach einem Neustart so.")
                    }
                    .auraRows()
                }

                Section {
                    ForEach(model.appOnlyEQs) { eq in customRow(eq) }
                    Button {
                        editing = model.newCustom()
                    } label: {
                        Label("Neuer EQ", systemImage: "plus.circle.fill")
                            .font(.app(.body, weight: .demiBold))
                            .foregroundStyle(.tint)
                    }
                    .disabled(model.customEQs.count >= 30)
                    Menu {
                        PresetImportItems(route: $importRoute)
                    } label: {
                        Label("Preset importieren", systemImage: "square.and.arrow.down")
                            .font(.app(.body, weight: .demiBold))
                            .foregroundStyle(.tint)
                    }
                    .disabled(model.customEQs.count >= 30)
                } header: {
                    Label(model.budsEQs.isEmpty ? LocalizedStringKey("Eigene Equalizer · Nur in der App") : LocalizedStringKey("Nur in der App"), systemImage: "iphone")
                } footer: {
                    Text("Zum Ausprobieren: nicht auf den Buds gespeichert, laufen nur, solange FlyEQ verbunden ist. Das Symbol rechts holt einen EQ auf die Buds oder tauscht ihn mit einem von dort. Nach links wischen zum Löschen, nach rechts zum Bearbeiten oder Teilen.")
                }
                .auraRows()

            }
            .listStyle(.insetGrouped)
            .auraPage()
            .animation(.smooth, value: model.errorMessage)
            .animation(.smooth, value: model.customEQs)
            .sensoryFeedback(.selection, trigger: model.eqChoice)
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
            Button("Bearbeiten", systemImage: "slider.horizontal.3") { editing = eq.id }
                .labelStyle(.iconOnly)
                .glassButton()
                .buttonBorderShape(.circle)
                .controlSize(.small)
        }
        .swipeActions(edge: .trailing) {
            Button("Löschen", systemImage: "trash", role: .destructive) { model.deleteCustom(eq.id) }
                .tint(.red)
            Button("Duplizieren", systemImage: "plus.square.on.square") { model.duplicateCustom(eq.id) }
                .tint(.indigo)
        }
        .swipeActions(edge: .leading) {
            Button("Bearbeiten", systemImage: "slider.horizontal.3") { editing = eq.id }
                .tint(AppColor.accent)
            Button("Teilen", systemImage: "square.and.arrow.up") { sharing = eq.id }
                .tint(.purple)
        }
        .contextMenu {
            Button("Bearbeiten", systemImage: "slider.horizontal.3") { editing = eq.id }
            Button("Duplizieren", systemImage: "plus.square.on.square") { model.duplicateCustom(eq.id) }
            Button("Teilen …", systemImage: "square.and.arrow.up") { sharing = eq.id }
            WriteToBudsButton(eq: eq)
            Divider()
            Button("Löschen", systemImage: "trash", role: .destructive) { model.deleteCustom(eq.id) }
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
