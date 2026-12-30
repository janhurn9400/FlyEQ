import RaceKit
import SwiftUI
#if os(macOS)
import AppKit
#endif

extension EnvironmentValues {
    /// Mac: false while the menu's window is closed or fully covered. It stays alive then, and an endless symbol effect
    /// would keep drawing at full frame rate for nobody.
    @Entry var isOnScreen = true
}

// MARK: - Status

/// Earbuds icon on glass, device name and connection state.
struct StatusHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isOnScreen) private var isOnScreen

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: model.budsSymbol)
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(model.isReady ? AppColor.accent : .secondary)
                .symbolEffect(.pulse, isActive: !model.isReady && isOnScreen)
                // One bounce when the connection is up.
                .symbolEffect(.bounce, options: .nonRepeating, value: model.isReady)
                .frame(width: 42, height: 42)
                .appGlass(.regular, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                ProfileMenu()
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.isReady && !model.session.isSilent ? AppColor.good : AppColor.warn)
                        .frame(width: 6, height: 6)
                    Text(model.statusText)
                        .font(.app(.footnote, weight: .medium))
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 0)
        }
        .animation(.smooth, value: model.statusText)
        .accessibilityElement(children: .contain)
    }
}

/// Help text while not connected, or when the buds' chip is not verified (read-only mode).
struct HintText: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let notice = model.readOnlyNotice {
            Label {
                Text(notice)
                    .font(.app(.footnote, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "lock.fill")
            }
            .foregroundStyle(AppColor.warn)
        } else if let notice = model.experimentalNotice {
            Label {
                Text(notice)
                    .font(.app(.footnote, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "flask")
            }
            .foregroundStyle(.secondary)
        } else if let hint = model.hint {
            Label {
                Text(hint)
                    .font(.app(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "info.circle")
            }
            .foregroundStyle(.secondary)
        }
    }
}

struct ErrorBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let message = model.errorMessage {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(AppColor.warn)
                Text(message)
                    .font(.app(.footnote, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                #if os(macOS)
                Button("Dismiss", systemImage: "xmark") {
                    withAnimation(.smooth) { model.errorMessage = nil }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Dismiss")
                #else
                Button("Dismiss", systemImage: "xmark") {
                    withAnimation(.smooth) { model.errorMessage = nil }
                }
                .labelStyle(.iconOnly)
                .glassButton()
                .buttonBorderShape(.circle)
                .controlSize(.small)
                #endif
            }
            #if os(iOS)
            .padding(10)
            .appGlass(.regular.tint(AppColor.warn.opacity(0.25)), in: .rect(cornerRadius: 16))
            .transition(.blurReplace)
            #else
            .transition(.opacity)
            #endif
        }
    }
}

// MARK: - Battery

struct BatteryRow: View {
    let battery: Battery?
    /// Over-ear headphones (model picked in the table): one battery, which the buds report in the right slot
    /// (Max V3 TB, checked against the Mac's own reading); the other slot means something else, no case.
    var headphones = false
    /// BES2600 earbuds don't report whether the case is open.
    var showsLid = true
    /// The headphones' colour. Unknown until they were connected once; their model is silver until then.
    var color: HeadsetColor?
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 12) {
            // A long press takes a model to the middle of the page, where it can be turned.
            if !headphones {
                let open = CloneModels.model(id: model.myModel)?.name.first?.isNumber == true
                // Over their rings: the pair over left and right, the case over its own.
                Grid(horizontalSpacing: 8) {
                    GridRow {
                        RestingModel(model: BudsModel(part: .pair, open: open), name: "Earbuds") { EmptyView() }
                            .frame(width: 128, height: 76)
                            .frame(maxWidth: .infinity)
                            .gridCellColumns(2)
                        RestingModel(model: BudsModel(part: .case, open: open), name: "Case") { EmptyView() }
                            .frame(width: 72, height: 55)
                            .frame(maxWidth: .infinity)
                    }
                    GridRow { ForEach(0..<3) { _ in Color.clear.frame(height: 0).frame(maxWidth: .infinity) } }
                }
            }
            gauges
        }
    }

    private var gauges: some View {
        HStack(spacing: 8) {
            if headphones {
                HStack(alignment: .top, spacing: 24) {
                    let shown = color ?? .silver
                    RestingModel(model: BudsModel(part: .headphones, color: shown), name: "Headphones") { HeadphonesPicture(color: shown) }
                        .frame(width: 62, height: 62)   // as tall as the ring
                        .id(shown)
                        .transition(.blurReplace)
                    BatteryGauge(label: String(localized: "Headphones"), symbol: "headphones", level: battery?.right)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .animation(.smooth, value: color)
            } else {
                BatteryGauge(label: String(localized: "Left"), symbol: "earbud.left", level: battery?.left)
                BatteryGauge(label: String(localized: "Right"), symbol: "earbud.right", level: battery?.right)
                BatteryGauge(label: String(localized: "Case"), symbol: "earbuds.case", level: battery?.caseLevel,
                             detail: !showsLid ? nil : battery.map { $0.lidOpen ? String(localized: "open") : String(localized: "closed") })
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Native capacity gauge with a charging badge.
struct BatteryGauge: View {
    let label: String
    let symbol: String
    let level: Level?
    var detail: String?
    @Environment(\.isOnScreen) private var isOnScreen

    var body: some View {
        VStack(spacing: 6) {
            Gauge(value: Double(level?.percent ?? 0), in: 0...100) {
                Image(systemName: symbol)
            } currentValueLabel: {
                Text(level.map { "\($0.percent)" } ?? "–")
                    .font(.app(.headline, weight: .demiBold))
                    // Rolls up while charging, down while draining.
                    .contentTransition(.numericText(value: Double(level?.percent ?? 0)))
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(level.map { AppColor.battery($0.percent) } ?? .secondary)
            .overlay(alignment: .topTrailing) {
                if level?.charging == true {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AppColor.good)
                        .symbolEffect(.breathe, options: .repeating, isActive: isOnScreen)
                        .frame(width: 20, height: 20)
                        .appGlass(.regular, in: .circle)
                        .offset(x: 4, y: -4)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.smooth, value: level)

            Text(detail.map { "\(label) · \($0)" } ?? label)
                .font(.app(.caption, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(level.map { $0.charging ? String(localized: "\($0.percent) percent, charging") : String(localized: "\($0.percent) percent") } ?? String(localized: "unknown"))
    }
}

// MARK: - Noise control

/// Noise control: the system segmented control with one icon per mode, the mode's name below it.
struct NoiseControlPicker: View {
    @Environment(AppModel.self) private var model

    private var current: NoiseControl? { model.pendingNoise ?? model.noiseControl }

    var body: some View {
        VStack(spacing: 8) {
            bar
            // The letters roll over; a cross-fade showed two overlapping words.
            Text(current.map { L($0.displayName) } ?? "–")
                .font(.app(.footnote, weight: .demiBold))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
                .animation(.smooth, value: current)
        }
        .disabled(!model.canSetNoise)
        .sensoryFeedback(.selection, trigger: model.noiseControl)
    }

    #if os(macOS)
    /// AppKit's own segmented control, stretched over the full width.
    private var bar: some View {
        MacSegmentedControl(symbols: model.noiseModes.map(\.symbol),
                            labels: model.noiseModes.map { L($0.displayName) },
                            selected: current.flatMap { model.noiseModes.firstIndex(of: $0) }) { i in
            model.setNoise(model.noiseModes[i])
        }
        .frame(height: 30)
    }
    #else
    /// The system segmented control (Liquid Glass lens on iOS 26).
    private var bar: some View {
        Picker("Noise Control", selection: Binding<NoiseControl?>(
            get: { current },
            set: { if let option = $0 { model.setNoise(option) } })) {
            ForEach(model.noiseModes) { option in
                Image(systemName: option.symbol)
                    .accessibilityLabel(L(option.displayName))
                    .tag(Optional(option))
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.large)
    }
    #endif
}

#if os(macOS)
/// NSSegmentedControl with one SF Symbol per segment, segments filling the width equally.
struct MacSegmentedControl: NSViewRepresentable {
    let symbols: [String]
    let labels: [String]
    let selected: Int?
    var onSelect: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let images = zip(symbols, labels).map { NSImage(systemSymbolName: $0, accessibilityDescription: $1) ?? NSImage() }
        let control = NSSegmentedControl(images: images, trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        control.segmentDistribution = .fillEqually
        control.controlSize = .large
        for (i, label) in labels.enumerated() { control.setToolTip(label, forSegment: i) }
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.onSelect = onSelect
        let want = selected ?? -1
        if control.selectedSegment != want { control.selectedSegment = want }
    }

    final class Coordinator: NSObject {
        var onSelect: (Int) -> Void
        init(onSelect: @escaping (Int) -> Void) { self.onSelect = onSelect }
        @objc func changed(_ control: NSSegmentedControl) {
            if control.selectedSegment >= 0 { onSelect(control.selectedSegment) }
        }
    }
}
#endif

// MARK: - EQ presets

/// Flycc presets and the user's custom EQs, laid out like a macOS menu: a checkmark column,
/// a hover highlight and plain items (no custom glass, no sliding highlight).
struct EQPresetList: View {
    @Environment(AppModel.self) private var model
    var onEdit: (UUID) -> Void = { _ in }
    var onNew: () -> Void = {}
    /// Offered while there is no own EQ yet; later both are in the "+" menu of the section's title.
    var onFind: (() -> Void)?
    /// Mac: "Preset Gallery …" (the iPhone has its own row).
    var onGallery: (() -> Void)?
    /// The factory presets ("Stock Equalizer") or the user's own EQs ("Custom Equalizer").
    var custom = false

    var body: some View {
        if custom { customList } else { stockList }
    }

    private var stockList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.availablePresets) { preset in
                EQMenuRow(title: model.presetName(preset), symbol: preset.symbol,
                          selected: model.eqChoice == .preset(preset),
                          curve: model.stockCurves[preset]?.responseDB(at: PEQFit.grid), centered: true) { model.setEQ(preset) }
                    .disabled(!model.canPickEQ)
            }
            BESForeignEQNote().padding(.horizontal, 8)
        }
        .sensoryFeedback(.selection, trigger: model.eqChoice)
    }

    private var customList: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !model.budsEQs.isEmpty || !model.unknownSlots.isEmpty {
                Label("On the Earbuds", systemImage: model.budsSymbol)
                    .font(.app(.caption, weight: .demiBold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 3)
                    .help(String(localized: "Saved on the earbuds (up to 4): they sound like this without the app and after a restart."))
                ForEach(model.budsEQs) { eq in customRow(eq) }
                ForEach(model.unknownSlots) { slot in unknownSlotRow(slot) }
            }
            if !model.isBES, !model.appOnlyEQs.isEmpty {
            Label("Only in the App", systemImage: "laptopcomputer")
                .font(.app(.caption, weight: .demiBold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.top, model.budsEQs.isEmpty && model.unknownSlots.isEmpty ? 0 : 10)
                .padding(.bottom, 3)
                .help(String(localized: "To try out: not saved on the earbuds, they play only while FlyEQ is connected."))
            }
            ForEach(model.appOnlyEQs) { eq in customRow(eq) }
            if model.customEQs.isEmpty {
                // First visit: say what "+" does instead of an empty section, like on the iPhone.
                VStack(alignment: .leading, spacing: 10) {
                    Text("Build your own EQ, or let FlyEQ find one by comparing two versions of your music.")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("New EQ", systemImage: "plus", action: onNew).prominentButton()
                        if let onFind {
                            Button("Find My Sound", systemImage: "music.note.list", action: onFind)
                                .glassButton()
                                .disabled(!model.canUseHearing)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            if let onGallery {
                EQMenuRow(title: String(localized: "Preset Gallery …"), symbol: "square.grid.2x2", selected: false,
                          action: onGallery)
                    .help(String(localized: "EQs shared by other FlyEQ users: listen, then add the ones you like."))
            }
            if !model.canAddEQ {
                EQLimitNote().padding(.horizontal, 8).padding(.vertical, 4)
            }
        }
        .sensoryFeedback(.selection, trigger: model.eqChoice)
        .budsDialogs()
    }

    /// A slot holding a curve this device does not know (saved from another device or app): play it, or take it in.
    private func unknownSlotRow(_ slot: CustomSlot) -> some View {
        EQMenuRow(title: String(localized: "EQ on the Earbuds · Slot \(slot.index + 1)"), symbol: model.budsSymbol,
                  selected: model.eqChoice == .slot(slot.index),
                  applyEnabled: model.canPickEQ && slot.selection != nil,
                  onEdit: adoptAction(slot)) { model.playSlot(slot.index) }
            .help(String(localized: "Saved on the earbuds from another device or app. The pencil takes it into FlyEQ as your own EQ."))
            .contextMenu {
                if case .bands = slot.content {
                    Button("Add to the App", systemImage: "plus") { adoptAndEdit(slot) }
                }
            }
    }

    private func adoptAction(_ slot: CustomSlot) -> (() -> Void)? {
        guard case .bands = slot.content else { return nil }
        return { adoptAndEdit(slot) }
    }

    private func adoptAndEdit(_ slot: CustomSlot) {
        if let id = model.adoptSlot(slot) { onEdit(id) }
    }

    private func customRow(_ eq: CustomEQ) -> some View {
        // Only applying needs the buds; editing, sharing and deleting work without them.
        EQMenuRow(title: eq.name, symbol: eq.rowSymbol,
                  selected: model.eqChoice == .custom(eq.id), tinted: eq.rowTinted,
                  curve: AirohaPEQ.responseDB(eq.bands, at: PEQFit.grid),
                  budsStatus: AnyView(BudsStatusButton(eq: eq)),
                  applyEnabled: model.canPickEQ,
                  onEdit: { onEdit(eq.id) },
                  onShare: share(eq.id),
                  onDelete: { withAnimation(.smooth) { model.deleteCustom(eq.id) } }) { model.applyCustom(eq.id) }
            .contextMenu {
                Button("Edit …", systemImage: "slider.horizontal.3") { onEdit(eq.id) }
                Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateCustom(eq.id) }
                    .disabled(!model.canAddEQ)
                #if os(macOS)
                Button("Share …", systemImage: "square.and.arrow.up") { MenuBarController.shared?.showShare(eq.id) }
                #endif
                WriteToBudsButton(eq: eq)
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { model.deleteCustom(eq.id) }
            }
    }

    private func share(_ id: UUID) -> ((CGRect?) -> Void)? {
        #if os(macOS)
        { frame in MenuBarController.shared?.showShare(id, from: frame) }
        #else
        nil
        #endif
    }
}

/// One item: checkmark column, icon, title; hover highlight like a menu item.
/// Custom EQs get a borderless edit button on the right.
private struct EQMenuRow: View {
    let title: String
    let symbol: String
    let selected: Bool
    /// The icon in the accent colour (an EQ from "Find my sound").
    var tinted = false
    /// The EQ's curve on `PEQFit.grid` (dB), drawn small after the name; factory curves around their mean.
    var curve: [Double]? = nil
    var centered = false
    /// Own EQs: whether it is stored on the buds (icon button).
    var budsStatus: AnyView?
    var applyEnabled = true
    var onEdit: (() -> Void)?
    /// Opens the share popup at the given button frame (panel coordinates).
    var onShare: ((CGRect?) -> Void)?
    var onDelete: (() -> Void)?
    let action: () -> Void
    @State private var hovered = false
    /// Debug: `-rowShareButtons` keeps the share buttons visible (to test the popup without hovering).
    #if DEBUG
    private static let debugShowShare = ProcessInfo.processInfo.arguments.contains("-rowShareButtons")
    #else
    private static let debugShowShare = false
    #endif
    /// Swiped to the left (two fingers on the trackpad): the delete button shows.
    @State private var revealed = false
    @State private var shareFrame: CGRect?
    @State private var swipe = SwipeTracker()
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 6) {
            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 14)
                        .opacity(selected ? 1 : 0)
                    Image(systemName: symbol)
                        .frame(width: 20)
                        .foregroundStyle(tinted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    Text(title)
                        .font(.app(.body, weight: selected ? .demiBold : .regular))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let curve {
                        MiniCurve(response: curve, centered: centered)
                            .stroke(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary),
                                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                            .frame(width: 44, height: 16)
                            .padding(.trailing, onEdit == nil ? 8 : 2)
                            .animation(.smooth, value: curve)
                    }
                }
                .padding(.vertical, 5)
                .padding(.leading, 6)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!applyEnabled)
            .accessibilityAddTraits(selected ? .isSelected : [])

            if hovered || Self.debugShowShare, !revealed, let onShare {
                Button("Share", systemImage: "square.and.arrow.up") { onShare(shareFrame) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Share")
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { shareFrame = $0 }
                    .transition(.opacity)
            }
            if let budsStatus, !revealed { budsStatus }
            if let onEdit, !revealed {
                Button("Edit", systemImage: "slider.horizontal.3", action: onEdit)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Edit")
                    .padding(.trailing, 8)
            }
            if revealed, let onDelete {
                Button(role: .destructive) {
                    revealed = false
                    onDelete()
                } label: {
                    Label("Delete", systemImage: "trash")
                        .font(.app(.callout, weight: .demiBold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(maxHeight: .infinity)
                        .background(AppColor.low, in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(hovered && enabled ? Color.primary.opacity(0.09) : .clear, in: .rect(cornerRadius: 6))
        .animation(.smooth(duration: 0.22), value: revealed)
        .animation(.smooth(duration: 0.15), value: hovered)
        .onDisappear { swipe.stop() }
        .onHover { inside in
            hovered = inside
            #if os(macOS)
            if inside, onDelete != nil {
                swipe.start { left in revealed = left }
            } else {
                swipe.stop()
                revealed = false
            }
            #endif
        }
    }
}

/// Two-finger horizontal swipe over a row (trackpad scroll events): left reveals delete, right hides it.
@MainActor
private final class SwipeTracker {
    #if os(macOS)
    private var monitor: Any?
    private var distance: CGFloat = 0

    func start(_ onSwipe: @escaping (Bool) -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, event.hasPreciseScrollingDeltas, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return event }
            if event.phase == .began { self.distance = 0 }
            self.distance += event.scrollingDeltaX * (event.isDirectionInvertedFromDevice ? 1 : -1)
            if self.distance < -40 { onSwipe(true); self.distance = 0 }
            if self.distance > 40 { onSwipe(false); self.distance = 0 }
            return event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        distance = 0
    }
    #else
    func start(_ onSwipe: @escaping (Bool) -> Void) {}
    func stop() {}
    #endif
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.app(.caption, weight: .demiBold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Debug log

struct LogView: View {
    @Environment(AppModel.self) private var model

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    var body: some View {
        List(model.session.log.reversed()) { entry in
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(Self.time.string(from: entry.date)).monospacedDigit()
                    Text(entry.direction.rawValue)
                        .fontWeight(.semibold)
                        .foregroundStyle(entry.direction == .tx ? AppColor.warn : entry.direction == .rx ? AppColor.good : .secondary)
                    Text(entry.text)
                }
                .font(.app(.footnote, weight: .medium))
                if !entry.bytes.isEmpty {
                    Text(hexString(entry.bytes))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .auraRows()
        }
        .auraPage()
        .overlay {
            if model.session.log.isEmpty {
                ContentUnavailableView("No packets yet", systemImage: "antenna.radiowaves.left.and.right")
            }
        }
        .navigationTitle("Debug-Log")
    }
}

extension View {
    /// Button text stays on one line and shrinks a little instead of wrapping, so buttons in a row keep the same
    /// height.
    func oneLine() -> some View { lineLimit(1).minimumScaleFactor(0.75) }
}


/// Shown where adding an EQ is turned off because the list is full, so the greyed-out buttons say why.
struct EQLimitNote: View {
    var body: some View {
        Label("\(AppModel.maxEQs) EQs is the most FlyEQ keeps. Delete one to add another.", systemImage: "tray.full")
            .font(.app(.footnote))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
