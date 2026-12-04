#if os(iOS)
import RaceKit
import SwiftUI

/// iPhone / iPad home screen: a native inset-grouped list; toolbar and controls use Liquid Glass.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: UUID?
    @State private var sharing: UUID?
    @AppStorage(AppStyle.styleKey) private var style: AppStyle = .standard
    @AppStorage(AppStyle.themeKey) private var auraIndex = 0
    @AppStorage(AppStyle.customKey) private var auraCustom = AuraColors.default

    var body: some View {
        NavigationStack {
            List {
                Section {
                    StatusHeader()
                    if !model.isUnsupported, model.hint != nil || model.readOnlyNotice != nil || model.experimentalNotice != nil { HintText() }
                }

                if model.errorMessage != nil {
                    Section { ErrorBanner() }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }

                if model.isUnsupported {
                    Section { UnsupportedCard().padding(.vertical, 6) }
                } else {
                    Section("Akku") {
                        BatteryRow(battery: model.session.battery)
                            .padding(.vertical, 6)
                    }

                    Section("Noise Control") {
                        NoiseControlPicker()
                            .listRowInsets(EdgeInsets(top: 12, leading: 10, bottom: 12, trailing: 10))
                        if model.session.noiseControl == .anc {
                            OptionPicker(option: .ancFilter, showsDetail: false)
                        }
                        OptionToggle(option: .conversationAwareness, showsDetail: false)
                    }

                    Section {
                        OptionToggle(option: .gameMode, showsDetail: false)
                        NavigationLink {
                            BudsSettingsView()
                        } label: {
                            Label("Weitere Einstellungen", systemImage: "gearshape")
                        }
                    }

                    Section("Equalizer") {
                        ForEach(EQPreset.allCases) { preset in
                            Button { model.setEQ(preset) } label: {
                                EQRowLabel(title: model.presetName(preset), symbol: preset.symbol,
                                           selected: model.eqChoice == .preset(preset), pending: model.pendingEQ == preset)
                            }
                            .disabled(!model.canWrite)
                        }
                    }

                    Section {
                        ForEach(model.customEQs) { eq in
                            customRow(eq)
                        }
                        Button {
                            editing = model.newCustom()
                        } label: {
                            Label("Neuer EQ", systemImage: "plus.circle.fill")
                                .font(.app(.body, weight: .demiBold))
                                .foregroundStyle(AppColor.accent)
                        }
                        .disabled(model.customEQs.count >= 30)
                    } header: {
                        Text("Eigene EQs")
                    } footer: {
                        Text("Nach links wischen zum Löschen, nach rechts zum Bearbeiten oder Teilen. Geteilte Presets öffnen sich per QR-Code mit der Kamera.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .modifier(AuraListBackground(theme: style == .aura ? AppStyle.auraTheme(index: auraIndex, custom: auraCustom) : nil))
            .animation(.smooth, value: model.errorMessage)
            .animation(.smooth, value: model.customEQs)
            .sensoryFeedback(.selection, trigger: model.eqChoice)
            .refreshable { await model.refreshNow() }
            .navigationTitle("FlyEQ")
            .navigationDestination(item: $editing) { id in EQEditorView(id: id) }
            .modifier(SharingSheets(sharing: $sharing))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        LogView()
                    } label: {
                        Label("Debug-Log", systemImage: "list.bullet.rectangle")
                    }
                }
            }
        }
    }

    private func customRow(_ eq: CustomEQ) -> some View {
        HStack {
            Button { model.applyCustom(eq.id) } label: {
                EQRowLabel(title: eq.name, symbol: "waveform.path.ecg",
                           selected: model.eqChoice == .custom(eq.id),
                           pending: model.isSendingCustom && model.activeCustomID == eq.id)
            }
            .disabled(!model.canWrite)
            Button("Bearbeiten", systemImage: "slider.horizontal.3") { editing = eq.id }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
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
            Divider()
            Button("Löschen", systemImage: "trash", role: .destructive) { model.deleteCustom(eq.id) }
        }
    }
}

/// Aura look: the list floats over dark glass with drifting colour blobs; rows become translucent.
private struct AuraListBackground: ViewModifier {
    let theme: PresetTheme?

    func body(content: Content) -> some View {
        if let theme {
            content
                .scrollContentBackground(.hidden)
                .background { GlassAuraBackground(theme: theme, intensity: 0.75) }
                .environment(\.colorScheme, .dark)
        } else {
            content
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
                    .environment(\.colorScheme, .dark)
            }
            .sheet(item: Binding(get: { model.incomingPreset }, set: { model.incomingPreset = $0 })) { incoming in
                ImportView(preset: incoming.preset) { model.incomingPreset = nil }
                    .presentationDragIndicator(.visible)
                    .presentationBackground { GlassAuraBackground(theme: PresetTheme.at(incoming.preset.theme)) }
                    .environment(\.colorScheme, .dark)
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
                .foregroundStyle(selected ? AppColor.accent : .secondary)
            Text(title)
                .font(.app(.body, weight: selected ? .demiBold : .medium))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
            Spacer()
            if selected {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(AppColor.accent)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .contentShape(.rect)
        .animation(.smooth(duration: 0.25), value: selected)
    }
}
#endif
