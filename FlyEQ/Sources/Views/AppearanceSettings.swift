import SwiftUI

/// App look: native (follows the system) or "Aura" (dark glass with drifting colour blobs, colour selectable).
enum AppStyle: String, CaseIterable, Identifiable {
    case standard, aura
    var id: String { rawValue }
    var title: String { self == .standard ? String(localized: "Standard") : String(localized: "Aura") }

    static let styleKey = "appearance.style"
    static let themeKey = "appearance.auraTheme"
    static let customKey = "appearance.auraCustom"
    /// How much of the aura shows through cards and panels, 0 (calm, dark) to 1 (vivid, clear).
    static let glowKey = "appearance.auraGlow"
    static let defaultGlow = 0.6

    /// Mac menu panel in the Aura look: how opaque the dark base behind the blobs is, and how strongly the blobs
    /// glow. Shared by the menu and the preview next to the "Durchsicht" slider, so both look the same.
    /// The base falls off steeply towards the right end (down to 35 %), so the desktop really shows through there;
    /// the default glow (0.6) keeps the familiar look (base about 0.86, intensity 0.7).
    static func menuBaseOpacity(_ glow: Double) -> Double { 1 - 0.65 * pow(glow, 3) }
    static func menuIntensity(_ glow: Double) -> Double { 0.4 + 0.5 * glow }

    /// Mac menu panel in the standard look: 0 = solid white (or dark), like the iPhone app; 1 = clear Liquid Glass
    /// with the desktop shining through.
    static let menuGlassKey = "appearance.menuGlass"
    static let defaultMenuGlass = 0.0
    /// Opacity of the solid base behind the standard glass. Falls off faster towards the clear end, so the middle of
    /// the slider already shows the desktop.
    static func standardBaseOpacity(_ glass: Double) -> Double { pow(1 - glass, 1.6) }
    /// The solid base of the standard look: white in light mode, the iPhone's dark grey in dark mode.
    static func standardBase(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(white: 0.11) : .white }
    /// Theme index for the user's own colours.
    static let customIndex = -1

    /// The aura theme for a stored selection: one of the built-in themes or the custom colours.
    static func auraTheme(index: Int, custom: String) -> PresetTheme {
        index == customIndex ? PresetTheme.custom(AuraColors(custom)) : PresetTheme.at(index)
    }
}

/// The user's own aura colours: two or three vivid colours, each hue + saturation (brightness stays high, so the
/// blobs glow on the dark glass). Stored as "h,s;h,s;h,s".
struct AuraColors: Equatable {
    struct Entry: Equatable {
        var hue: Double
        var saturation: Double
        var color: Color { Color(hue: hue, saturation: saturation, brightness: 0.95) }
    }

    var entries: [Entry]

    static let `default` = "0.62,0.80;0.83,0.70;0.50,0.75"
    static let range = 2...3

    init(_ stored: String) {
        let parsed = stored.split(separator: ";").compactMap { part -> Entry? in
            let v = part.split(separator: ",").compactMap { Double($0) }
            guard v.count == 2, (0...1).contains(v[0]), (0...1).contains(v[1]) else { return nil }
            return Entry(hue: v[0], saturation: v[1])
        }
        entries = Self.range.contains(parsed.count) ? parsed : AuraColors(Self.default).entries
    }

    private init(entries: [Entry]) { self.entries = entries }

    var stored: String {
        entries.map { String(format: "%.3f,%.3f", $0.hue, $0.saturation) }.joined(separator: ";")
    }
}

extension PresetTheme {
    /// A theme from the user's colours. The blobs use the even slots, so these cycle through the colours.
    static func custom(_ c: AuraColors) -> PresetTheme {
        let colors = c.entries.map(\.color)
        return PresetTheme(name: String(localized: "Custom"), colors: (0..<9).map { colors[($0 / 2 + $0 % 2) % colors.count] },
                           ink: .black)
    }
}

/// Settings section "Darstellung".
/// Light or dark: follow the system, or fixed. Applies to the whole app (widgets follow the system).
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, dark, light

    static let key = "appearance.mode"
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .dark: "Dark"
        case .light: "Light"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .dark: .dark
        case .light: .light
        }
    }

    #if os(macOS)
    /// The menu panel and its windows are AppKit: the app's appearance drives them.
    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .dark: NSAppearance(named: .darkAqua)
        case .light: NSAppearance(named: .aqua)
        }
    }
    #endif
}

struct AppearanceSection: View {
    @AppStorage(AppearanceMode.key) private var mode: AppearanceMode = .system
    @AppStorage(AppStyle.styleKey) private var style: AppStyle = .standard
    @AppStorage(AppStyle.themeKey) private var theme = 0
    @AppStorage(AppStyle.customKey) private var custom = AuraColors.default
    @AppStorage(AppStyle.glowKey) private var glow = AppStyle.defaultGlow
    @AppStorage(AppStyle.menuGlassKey) private var menuGlass = AppStyle.defaultMenuGlass
    #if DEBUG
    /// Screenshot hook: `-previewGlow` shows the slider's preview without dragging.
    @State private var previewing = ProcessInfo.processInfo.arguments.contains("-previewGlow")
    #else
    @State private var previewing = false
    #endif
    @State private var dragging = false
    @State private var hideTask: Task<Void, Never>?

    /// Hides the slider preview 1.5 s after the last change, unless the slider is still held.
    private func hidePreviewSoon() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled, !dragging { previewing = false }
        }
    }

    var body: some View {
        Section {
            Picker("Appearance", selection: $style.animation(.smooth)) {
                ForEach(AppStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Mode", selection: $mode) {
                ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
            }
            #if os(macOS)
            .onChange(of: mode, initial: false) { _, m in m.apply() }
            #endif
            if style == .aura {
                LabeledContent("Colour") {
                    HStack(spacing: 6) {
                        AuraThemePicker(selection: $theme)
                        CustomAuraButton(selection: $theme, stored: $custom)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    #if os(iOS)
                    // The Mac form shows the slider's own label; iOS hides it.
                    Text("See-through")
                    #endif
                    Slider(value: $glow, in: 0...1) {
                        Text("See-through")
                    } minimumValueLabel: {
                        Image(systemName: "circle.fill").font(.caption2).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Image(systemName: "sparkles").font(.caption).foregroundStyle(.secondary)
                    } onEditingChanged: { editing in
                        dragging = editing
                        if editing { previewing = true } else { hidePreviewSoon() }
                    }
                    #if os(macOS)
                    // The settings window covers the menu, so a small copy of it shows the result while dragging,
                    // and stays a moment after the last change (also for arrow keys).
                    .onChange(of: glow) { previewing = true; hidePreviewSoon() }
                    .popover(isPresented: $previewing, arrowEdge: .bottom) {
                        MenuAuraPreview(theme: AppStyle.auraTheme(index: theme, custom: custom), glow: glow)
                    }
                    #endif
                }
            }
            #if os(macOS)
            if style == .standard {
                Slider(value: $menuGlass, in: 0...1) {
                    Text("See-through")
                } minimumValueLabel: {
                    Image(systemName: "circle.fill").font(.caption2).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Image(systemName: "sparkles").font(.caption).foregroundStyle(.secondary)
                } onEditingChanged: { editing in
                    dragging = editing
                    if editing { previewing = true } else { hidePreviewSoon() }
                }
                .onChange(of: menuGlass) { previewing = true; hidePreviewSoon() }
                .popover(isPresented: $previewing, arrowEdge: .bottom) {
                    MenuAuraPreview(theme: nil, glow: menuGlass)
                }
            }
            #endif
        } header: {
            Text("Appearance")
        } footer: {
            Text(style == .aura
                 ? String(localized: "Dark glass with moving colours. With “Reduce Motion” the aura stands still.")
                 : String(localized: "Native look, light or dark like the system."))
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
        }
    }
}

/// Row of colour dots, one per theme (also used in the share popup).
struct AuraThemePicker: View {
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(PresetTheme.all.indices, id: \.self) { i in
                let t = PresetTheme.at(i)
                Button {
                    selection = i
                } label: {
                    Circle()
                        .fill(AngularGradient(colors: [t.colors[0], t.colors[2], t.colors[4], t.colors[8], t.colors[0]], center: .center))
                        .frame(width: 20, height: 20)
                        .padding(3)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.8), lineWidth: i == selection ? 2 : 0))
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.name)
                .accessibilityAddTraits(i == selection ? .isSelected : [])
                #if os(macOS)
                .help(t.name)
                #endif
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// The extra dot after the themes: selects the user's own colours and opens their editor.
struct CustomAuraButton: View {
    @Binding var selection: Int
    @Binding var stored: String
    @State private var editing = false

    var body: some View {
        let selected = selection == AppStyle.customIndex
        let colors = AuraColors(stored).entries.map(\.color)
        Button {
            selection = AppStyle.customIndex
            editing = true
        } label: {
            Circle()
                .fill(AngularGradient(colors: colors + [colors[0]], center: .center))
                .overlay {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 1)
                }
                .frame(width: 20, height: 20)
                .padding(3)
                .overlay(Circle().strokeBorder(.primary.opacity(0.8), lineWidth: selected ? 2 : 0))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Custom colours")
        .accessibilityAddTraits(selected ? .isSelected : [])
        #if os(macOS)
        .help("Custom colours")
        #endif
        .popover(isPresented: $editing, arrowEdge: .bottom) {
            AuraColorEditor(stored: $stored)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// Popup for the custom aura: live preview on top, two or three colours, each with hue and saturation.
struct AuraColorEditor: View {
    @Binding var stored: String
    @State private var active = 0

    var body: some View {
        let colors = AuraColors(stored)
        VStack(alignment: .leading, spacing: 14) {
            Text("Custom aura")
                .font(.app(.headline, weight: .bold))

            AuraBlobs(theme: .custom(colors))
                .frame(height: 110)
                .clipShape(.rect(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
                .environment(\.colorScheme, .dark)

            HStack(spacing: 10) {
                ForEach(colors.entries.indices, id: \.self) { i in
                    Button { active = i } label: {
                        Circle()
                            .fill(colors.entries[i].color)
                            .frame(width: 30, height: 30)
                            .padding(3)
                            .overlay(Circle().strokeBorder(.primary.opacity(0.8), lineWidth: i == active ? 2 : 0))
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Colour \(i + 1)")
                    .accessibilityAddTraits(i == active ? .isSelected : [])
                }
                Spacer()
                if colors.entries.count < AuraColors.range.upperBound {
                    Button("Add colour", systemImage: "plus") { add(colors) }
                        .labelStyle(.iconOnly)
                        .glassButton()
                } else {
                    Button("Remove colour", systemImage: "minus") { remove(colors) }
                        .labelStyle(.iconOnly)
                        .glassButton()
                }
            }
            .sensoryFeedback(.selection, trigger: active)

            let i = min(active, colors.entries.count - 1)
            VStack(alignment: .leading, spacing: 6) {
                Text("Hue").font(.app(.footnote, weight: .medium)).foregroundStyle(.secondary)
                Slider(value: binding(i, \.hue), in: 0...1)
                    .tint(colors.entries[i].color)
                Text("Saturation").font(.app(.footnote, weight: .medium)).foregroundStyle(.secondary)
                Slider(value: binding(i, \.saturation), in: 0.25...1)
                    .tint(colors.entries[i].color)
            }

            Button("Reset") {
                stored = AuraColors.default
                active = 0
            }
            .buttonStyle(.borderless)
            .font(.app(.footnote))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(18)
        .frame(width: 300)
    }

    private func binding(_ i: Int, _ key: WritableKeyPath<AuraColors.Entry, Double>) -> Binding<Double> {
        Binding(
            get: { AuraColors(stored).entries[min(i, AuraColors(stored).entries.count - 1)][keyPath: key] },
            set: { value in
                var c = AuraColors(stored)
                guard c.entries.indices.contains(i) else { return }
                c.entries[i][keyPath: key] = value
                stored = c.stored
            })
    }

    private func add(_ c: AuraColors) {
        var c = c
        // A new colour opposite the first one, so it adds contrast right away.
        let first = c.entries[0]
        c.entries.append(.init(hue: (first.hue + 0.5).truncatingRemainder(dividingBy: 1), saturation: first.saturation))
        stored = c.stored
        active = c.entries.count - 1
    }

    private func remove(_ c: AuraColors) {
        var c = c
        c.entries.removeLast()
        stored = c.stored
        active = min(active, c.entries.count - 1)
    }
}

#if os(macOS)
/// A small copy of the menu panel: same glass and base as the real menu (Aura blobs when `theme` is set), with a
/// few sample rows, over a piece of the desktop picture, so the "See-through" slider shows how much shines through.
struct MenuAuraPreview: View {
    /// Nil: the standard look, `glow` is then its see-through setting.
    let theme: PresetTheme?
    let glow: Double
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        menu
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .background { DesktopBackdrop() }
            .clipShape(.rect(cornerRadius: 12, style: .continuous))
            .padding(8)
    }

    @ViewBuilder private var menu: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: model.budsSymbol).foregroundStyle(.tint)
                Text("Earbuds").fontWeight(.semibold)
                Spacer()
                Text("95 %").foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(10)
            .background(AppColor.card, in: .rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 6) {
                Label("SL EQ", systemImage: "slider.horizontal.3")
                Label("HiFi", systemImage: "music.note")
                Label("Ultra Bass", systemImage: "speaker.wave.3")
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColor.card, in: .rect(cornerRadius: 10))
        }
        .font(.app(.callout, weight: .medium))
        .padding(12)
        .frame(width: 230)
        .clipShape(shape)
        .appGlass(theme == nil ? .regular : .clear.tint(scheme == .dark ? .black.opacity(0.3) : .white.opacity(0.35)), in: shape)
        .background {
            ZStack {
                if let theme {
                    AuraBlobs.base(scheme).opacity(AppStyle.menuBaseOpacity(glow))
                    AuraBlobs(theme: theme, showsBase: false, intensity: AppStyle.menuIntensity(glow))
                } else {
                    AppStyle.standardBase(scheme).opacity(AppStyle.standardBaseOpacity(glow))
                }
            }
            .clipShape(shape)
        }
        .environment(\.colorScheme, scheme)
        .accessibilityHidden(true)
    }
}
#endif

#if os(macOS)
/// The desktop picture of the main screen, as what shows through the menu. When it cannot be read (for example
/// a dynamic wallpaper outside the sandbox's reach), a colourful stand-in with sharp shapes takes its place.
private struct DesktopBackdrop: View {
    private static let wallpaper: NSImage? = {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        if let image = Self.wallpaper {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                LinearGradient(colors: [.orange, .pink, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 14) {
                    ForEach(0..<6, id: \.self) { i in
                        Capsule().fill(.white.opacity(0.7)).frame(width: 10).rotationEffect(.degrees(20))
                    }
                }
            }
        }
    }
}
#endif
