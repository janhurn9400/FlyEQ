#if os(macOS)
import AppKit
import AVFoundation
import RaceKit
import SwiftUI
import UniformTypeIdentifiers

/// Content of the menu bar window, laid out like a Control Center module.
struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    /// In its own window instead of the bubble: as wide as there is room, without the button that got it there.
    var inWindow = false
    var onEdit: (UUID) -> Void
    /// "New EQ" with the list full: pick an EQ to delete first.
    @State private var makeRoomForNew = false

    private func newEQ() {
        if model.canAddEQ {
            if let id = model.newCustom() { onEdit(id) }
        } else {
            makeRoomForNew = true
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                StatusHeader()
                actions
            }
            if !model.isUnsupported { HintText() }
            ErrorBanner()
            if model.newEarbuds != nil || model.connectedProfile != nil || model.switchOffer != nil {
                module { ProfileBanner() }
            }
            if model.suggestsBassFix {
                module { BassFixSuggestion { MenuBarController.shared?.showSettings(.sound) } }
                    .transition(.blurReplace)
            }

            if model.isUnsupported {
                module { UnsupportedCard() }
            } else if model.hasNoEarbuds {
                module { NoEarbudsCard() }
                if model.offersUnknownReport { module { UnknownEarbudsCard(inMenuBar: true) } }
            } else if model.newEarbuds == nil {
                if !model.viewsOtherThanConnected { deviceModules }
                module(String(localized: "Stock Equalizer")) {
                    EQPresetList()
                }
                module(String(localized: "Custom Equalizer"), trailing: { addMenu }) {
                    EQPresetList(onEdit: onEdit, onNew: newEQ,
                                 onFind: { MenuBarController.shared?.showSoundFinder() },
                                 onGallery: { MenuBarController.shared?.showGallery() }, custom: true)
                }
            }
        }
        .animation(.smooth, value: model.currentProfileID)
        .animation(.smooth, value: model.pageLayout)
        .padding(14)
        .frame(width: inWindow ? nil : MenuPanelState.menuWidth)
        .frame(maxWidth: inWindow ? 480 : nil)
        .modifier(MakeRoomInMenu(isPresented: $makeRoomForNew, inWindow: inWindow, save: newEQ))
        .overlay(alignment: .bottom) {
            UndoToast().padding(.bottom, 10).padding(.horizontal, 10)
        }
        .animation(.smooth, value: model.undoOffer?.id)
        // A .flyeq file or a picture with a FlyEQ QR code, dropped onto the open menu.
        .dropDestination(for: URL.self) { urls, _ in
            MenuBarController.shared?.importFiles(urls)
            return !urls.isEmpty
        }
        .animation(.smooth, value: model.errorMessage)
    }

    /// Battery, noise control and switches: only for the earbuds connected now.
    @ViewBuilder private var deviceModules: some View {
        module {
            BatteryRow(battery: model.battery, headphones: model.isHeadphones, showsLid: !model.isBES, color: model.budsColor)
            Divider()
            Button { MenuBarController.shared?.showBattery() } label: {
                HStack {
                    BatteryRemainingLabel()
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        module(String(localized: "Noise Control")) {
            NoiseControlPicker()
            NoiseOptions()
        }
        module {
            OptionToggle(option: .gameMode, showsDetail: false)
        }
    }

    /// Refresh and an overflow menu, both as round glass buttons.
    private var actions: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 6) {
                if !inWindow { DetachButton() }
                Button { model.refresh() } label: { Self.icon("arrow.clockwise", String(localized: "Refresh")) }
                    .glassButton()
                    .buttonBorderShape(.circle)
                    .help(model.isReady ? String(localized: "Read battery and settings again") : String(localized: "Reconnect"))

                // Same glass button as refresh; the menu itself is a native NSMenu.
                Button { MenuBarController.shared?.showMoreMenu() } label: { Self.icon("ellipsis", String(localized: "More")) }
                    .glassButton()
                    .buttonBorderShape(.circle)
                    .help("More")
            }
        }
    }

    /// "+" beside the section's title, the same menu as in the iPhone's toolbar: a new EQ, one found by ear, or one from
    /// elsewhere. Not disabled when the list is full: each way in asks which EQ makes room.
    private var addMenu: some View {
        Menu {
            Button("New EQ", systemImage: "plus", action: newEQ)
            Button("Find My Sound", systemImage: "music.note.list") { MenuBarController.shared?.showSoundFinder() }
                .disabled(!model.canUseHearing)
            Menu("Import Preset", systemImage: "square.and.arrow.down") {
                Button("From the Gallery …", systemImage: "square.grid.2x2") { MenuBarController.shared?.showGallery() }
                Divider()
                Button("Scan QR Code with the Camera", systemImage: "qrcode.viewfinder") { MenuBarController.shared?.startScan() }
                Button("From File or Image …", systemImage: "folder") { MenuBarController.shared?.importFromMenu() }
                Button("Paste EQ Text", systemImage: "doc.on.clipboard") { MenuBarController.shared?.pasteEQText() }
            }
        } label: {
            Label("Add EQ", systemImage: "plus")
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .glassButton()
        .buttonBorderShape(.circle)
        .controlSize(.small)
        .fixedSize()
        .help("Add EQ")
    }

    /// Header button symbol in a fixed box, so every round button gets the same size whatever the glyph.
    fileprivate static func icon(_ symbol: String, _ label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .frame(width: 16, height: 16)
            .accessibilityLabel(label)
    }

    /// A grouped section on a soft, rounded fill (content layer; the controls inside carry the glass).
    private func module<Content: View, Trailing: View>(_ title: String? = nil,
                                                       @ViewBuilder trailing: () -> Trailing = { EmptyView() },
                                                       @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack {
                    SectionTitle(title)
                    trailing()
                }
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.card, in: .rect(cornerRadius: 18))
    }
}

/// State of the menu bar panel: open or closed, menu or EQ editor, and where the arrow points.
@MainActor @Observable
final class MenuPanelState {
    var isOpen = false
    /// Any part of the window can be seen (closed and fully covered windows cannot).
    var isOnScreen = false
    var editing: UUID?
    /// A received preset waiting for confirmation.
    var importing: SharedPreset?
    /// The scan page was opened from "Receive EQs" (a collection is expected, no warning).
    var transferScan = false
    /// The camera page that scans a FlyEQ QR code.
    var scanning = false
    /// Height of the menu as laid out.
    var menuHeight: CGFloat = 480
    /// Height of the import page as laid out (a warning about the model makes it taller).
    var importHeight = MenuPanelState.importSize.height
    /// Horizontal position of the status item's centre, in panel coordinates.
    var arrowX: CGFloat = MenuPanelState.windowWidth / 2
    /// Horizontal range on screen, in window coordinates (the window may reach past the screen edges).
    var usable: ClosedRange<CGFloat> = MenuPanelState.margin...(MenuPanelState.windowWidth - MenuPanelState.margin)
    /// The share popup, a second bubble in the same window (origin: its top-left in window coordinates).
    var share: Share?
    var shareOpen = false

    struct Share: Equatable {
        var id: UUID
        var origin: CGPoint
        var arrowX: CGFloat
        var arrowAtBottom: Bool
        /// The share button, in window coordinates.
        var button: CGRect
    }

    static let menuWidth: CGFloat = 340
    static let editorSize = CGSize(width: 540, height: 800)
    static let importSize = CGSize(width: 400, height: 470)
    static let scanSize = CGSize(width: 400, height: 440)
    static let arrowHeight: CGFloat = 10
    static let margin: CGFloat = 16
    /// Room below the bubbles for the shadow the glass draws: the window's edge would cut it off.
    static let shadowRoom: CGFloat = 80
    /// Room on both sides for the share popup, which is centred on its button.
    static let shareSide = ShareBubble.size.width / 2
    static let windowWidth = editorSize.width + 2 * margin + 2 * shareSide

    /// Debug: `-slowAnimations` stretches every panel animation tenfold, to inspect single frames.
    static let slow: Double = ProcessInfo.processInfo.arguments.contains("-slowAnimations") ? 10 : 1
    static let morph = Animation.spring(duration: 0.42 * slow, bounce: 0.14)
    static let swing = Animation.spring(duration: 0.36 * slow, bounce: 0.22)

    var bubbleSize: CGSize {
        if importing != nil { return CGSize(width: Self.importSize.width, height: importHeight) }
        if scanning { return Self.scanSize }
        return editing == nil ? CGSize(width: Self.menuWidth, height: menuHeight) : Self.editorSize
    }

    /// The page over the menu, nil: the menu itself.
    var subPage: MenuSubPage.Page? {
        if let importing { return .importing(importing) }
        if scanning { return .scanning }
        return editing.map { .editing($0) }
    }

    /// Takes over what another state shows (the menu moves between bubble and window).
    func takeOver(_ other: MenuPanelState) {
        editing = other.editing
        importing = other.importing
        scanning = other.scanning
        transferScan = other.transferScan
    }

    func reset() {
        editing = nil
        importing = nil
        scanning = false
        share = nil
        shareOpen = false
    }

    /// Which page shows; changes drive the bubble morph.
    var page: String {
        if importing != nil { return "import" }
        if scanning { return "scan" }
        if let editing { return "edit-\(editing)" }
        return "menu"
    }
}

/// Bubble outline: a rounded rectangle with a small arrow on top pointing at the status item.
struct BubbleShape: Shape {
    var arrowX: CGFloat
    var arrowHeight: CGFloat = 10
    var cornerRadius: CGFloat = 24
    /// Arrow on the bottom edge instead (popup above its button).
    var arrowAtBottom = false

    var animatableData: CGFloat {
        get { arrowX }
        set { arrowX = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let body = CGRect(x: rect.minX, y: rect.minY + arrowHeight, width: rect.width, height: rect.height - arrowHeight)
        var p = Path(roundedRect: body, cornerRadius: cornerRadius, style: .continuous)
        let half: CGFloat = 11
        let x = min(max(arrowX, rect.minX + cornerRadius + half), rect.maxX - cornerRadius - half)
        var arrow = Path()
        arrow.move(to: CGPoint(x: x - half - 4, y: body.minY + 0.5))
        arrow.addCurve(to: CGPoint(x: x, y: rect.minY),
                       control1: CGPoint(x: x - half + 3, y: body.minY), control2: CGPoint(x: x - 3, y: rect.minY))
        arrow.addCurve(to: CGPoint(x: x + half + 4, y: body.minY + 0.5),
                       control1: CGPoint(x: x + 3, y: rect.minY), control2: CGPoint(x: x + half - 3, y: body.minY))
        arrow.closeSubpath()
        p.addPath(arrow)
        guard arrowAtBottom else { return p }
        return p.applying(CGAffineTransform(translationX: 0, y: rect.minY + rect.maxY).scaledBy(x: 1, y: -1))
    }
}

/// Everything in the panel. The window never changes size while animating: one Liquid Glass bubble grows from
/// the menu to the editor (and swings in from the arrow when opening), the contents cross-fade inside it.
struct PanelRoot: View {
    @Environment(AppModel.self) private var model
    let state: MenuPanelState
    @AppStorage(AppStyle.styleKey) private var style: AppStyle = .standard
    @AppStorage(AppStyle.themeKey) private var auraIndex = 0
    @AppStorage(AppStyle.customKey) private var auraCustom = AuraColors.default
    @AppStorage(AppStyle.glowKey) private var auraGlow = AppStyle.defaultGlow
    @AppStorage(AppStyle.menuGlassKey) private var menuGlass = AppStyle.defaultMenuGlass
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let size = state.bubbleSize
        let full = CGSize(width: size.width, height: size.height + MenuPanelState.arrowHeight)
        let left = min(max(state.arrowX - size.width / 2, state.usable.lowerBound), state.usable.upperBound - size.width)
        let arrowInBubble = state.arrowX - left

        ZStack(alignment: .topLeading) {
            // The transparent rest of the window: a click there closes the share popup, else the menu (in case
            // the click is not passed on to the app behind).
            Color.clear
                .contentShape(.rect)
                .onTapGesture { MenuBarController.shared?.clickOutside() }
            bubble(size: size, full: full, left: left, arrowInBubble: arrowInBubble)
            if let share = state.share {
                // Like a popover: a click anywhere else closes the share popup first.
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { MenuBarController.shared?.closeShare() }
                ShareBubble(share: share, isOpen: state.shareOpen)
                    .offset(x: share.origin.x, y: share.origin.y)
                    .animation(MenuPanelState.swing, value: state.shareOpen)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.isOnScreen, state.isOnScreen)
    }

    private func bubble(size: CGSize, full: CGSize, left: CGFloat, arrowInBubble: CGFloat) -> some View {
        ZStack(alignment: .top) {
            switch state.subPage {
            case .importing(let preset):
                MenuSubPage(page: .importing(preset), state: state)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { state.importHeight = max($0, MenuPanelState.importSize.height) }
                    .frame(width: MenuPanelState.importSize.width)
                    .transition(Self.pageTransition)
            case .scanning:
                MenuSubPage(page: .scanning, state: state)
                    .frame(width: MenuPanelState.scanSize.width, height: MenuPanelState.scanSize.height)
                    .transition(Self.pageTransition)
            case .editing(let id):
                MenuSubPage(page: .editing(id), state: state)
                    .frame(width: MenuPanelState.editorSize.width, height: MenuPanelState.editorSize.height)
                    .transition(Self.pageTransition)
            case nil:
                MenuBarView { id in
                    withAnimation(MenuPanelState.morph) { state.editing = id }
                }
                .fixedSize(horizontal: false, vertical: true)
                .modelStage()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { state.menuHeight = $0 }
                .frame(width: MenuPanelState.menuWidth)
                .transition(.opacity.animation(.easeOut(duration: 0.15 * MenuPanelState.slow)))
            }
        }
        .padding(.top, MenuPanelState.arrowHeight)
        .frame(width: full.width, height: full.height, alignment: .top)
        .clipShape(BubbleShape(arrowX: arrowInBubble))
        // Aura look (setting) or an import page: dark glass with the colour blobs glowing through it.
        // Aura: clear glass, strongly darkened. Regular glass would switch to its lighter inactive look (a grey veil)
        // whenever the share popup takes the focus; the tinted clear glass looks the same either way.
        // A dark, nearly opaque base behind the blobs keeps the desktop from showing through.
        .appGlass(auraTheme == nil ? .regular : .clear.tint(systemScheme == .dark ? .black.opacity(0.3) : .white.opacity(0.35)), in: BubbleShape(arrowX: arrowInBubble))
        .background {
            if let theme = auraTheme {
                ZStack {
                    // "Durchsicht" setting, shared with the preview next to the slider.
                    AuraBlobs.base(systemScheme).opacity(AppStyle.menuBaseOpacity(auraGlow))
                    AuraBlobs(theme: theme, showsBase: false, intensity: state.importing == nil ? AppStyle.menuIntensity(auraGlow) : 1)
                }
                .clipShape(BubbleShape(arrowX: arrowInBubble))
                    .transition(.opacity.animation(.easeInOut(duration: 0.35 * MenuPanelState.slow)))
            } else {
                // Standard: solid white (or dark) by default like the iPhone app; the "See-through" setting lets
                // the desktop show through, up to clear Liquid Glass.
                AppStyle.standardBase(systemScheme).opacity(AppStyle.standardBaseOpacity(menuGlass))
                    .clipShape(BubbleShape(arrowX: arrowInBubble))
            }
        }
        // Aura follows light or dark mode too: dark glass, or bright frosted glass.
        .environment(\.colorScheme, systemScheme)
        .scaleEffect(state.isOpen ? 1 : 0.82, anchor: UnitPoint(x: arrowInBubble / full.width, y: 0))
        .offset(x: left, y: 2)
        .animation(MenuPanelState.morph, value: state.page)
        .animation(MenuPanelState.morph, value: state.menuHeight)
        .animation(MenuPanelState.morph, value: state.importHeight)
        .animation(MenuPanelState.swing, value: state.isOpen)
    }

    private static let pageTransition = AnyTransition.opacity
        .animation(.easeOut(duration: 0.22 * MenuPanelState.slow).delay(0.08 * MenuPanelState.slow))

    private var auraTheme: PresetTheme? {
        if let p = state.importing { return PresetTheme.at(p.theme) }
        return style == .aura ? AppStyle.auraTheme(index: auraIndex, custom: auraCustom) : nil
    }
}

/// A page over the menu (editor, import, camera) with a round back button and a title. The page is passed in, not read
/// from the state, so it keeps its content while it fades out.
struct MenuSubPage: View {
    enum Page: Equatable {
        case importing(SharedPreset)
        case scanning
        case editing(UUID)
    }

    @Environment(AppModel.self) private var model
    let page: Page
    let state: MenuPanelState
    var inWindow = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button("Back", systemImage: "chevron.left", action: back)
                    .labelStyle(.iconOnly)
                    .glassButton()
                    .buttonBorderShape(.circle)
                    .help("Back")
                Text(title)
                    .font(.app(.callout, weight: .demiBold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !inWindow { DetachButton() }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            content
            if !isEditor { Spacer(minLength: 0) }
        }
    }

    private var isEditor: Bool { if case .editing = page { true } else { false } }

    private var title: String {
        switch page {
        case .importing: String(localized: "Import Preset")
        case .scanning: String(localized: "Scan QR Code")
        case .editing: String(localized: "Custom EQ")
        }
    }

    private func back() {
        withAnimation(MenuPanelState.morph) {
            switch page {
            case .importing: state.importing = nil
            case .scanning: state.scanning = false
            case .editing: state.editing = nil
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .importing(let preset):
            let view = ImportView(preset: preset, note: model.incomingPreset?.note) {
                model.incomingPreset = nil
                withAnimation(MenuPanelState.morph) { state.importing = nil }
            }
            if inWindow { ScrollView { view.frame(maxWidth: 480).frame(maxWidth: .infinity) } } else { view }
        case .scanning:
            MacQRScanView { url in
                MenuBarController.shared?.handleOpen([url], transfer: state.transferScan)
            } onFile: {
                if state.transferScan {
                    MenuBarController.shared?.receiveTransferFile()
                } else {
                    MenuBarController.shared?.importPreset()
                }
            }
        case .editing(let id):
            EQEditorView(id: id)
        }
    }
}

/// Pulls the menu out of the menu bar into a normal window.
private struct DetachButton: View {
    var body: some View {
        Button { MenuBarController.shared?.detach() } label: {
            MenuBarView.icon("macwindow", String(localized: "Open as Window"))
        }
        .glassButton()
        .buttonBorderShape(.circle)
        .help("Open as a window you can move and keep open")
    }
}

/// Borderless, transparent panel that can take keyboard input (EQ name field) without a title bar.
final class MenuPanel: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

/// The menu bar item: a status item with the earbuds symbol (plus battery), and a Liquid Glass panel with an
/// arrow to it that swings in on click. The panel window keeps its size during animations (SwiftUI moves the
/// glass), so nothing is re-rendered at the window level mid-animation.
@MainActor
final class MenuBarController: NSObject, NSWindowDelegate {
    static private(set) var shared: MenuBarController?

    #if DEBUG
    private var demoWindow: NSWindow?
    #endif
    private let model: AppModel
    /// What the bubble shows, and what the window shows while the menu is detached.
    private let panelState = MenuPanelState()
    private let windowState = MenuPanelState()
    /// The menu as a normal window (`detach`); nil while it is a bubble.
    private var menuWindow: NSWindow?
    private var state: MenuPanelState { menuWindow == nil ? panelState : windowState }
    /// Where the menu is now: for native menus and positions.
    private var hostWindow: NSWindow { menuWindow ?? panel }
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel: MenuPanel
    private var outsideClicks: Any?
    private var logWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var unknownDevicesWindow: NSWindow?
    private var setupWindow: NSWindow?
    private var hearingWindow: NSWindow?
    private var soundFinderWindow: NSWindow?
    private var batteryWindow: NSWindow?
    private var helpWindow: NSWindow?
    private var galleryWindow: NSWindow?
    private var describeWindow: NSWindow?
    /// The EQ `describeWindow` was opened for.
    private var describedEQ: UUID?
    private var closeTask: Task<Void, Never>?
    private var shareCloseTask: Task<Void, Never>?
    private var lastClose = Date.distantPast

    init(model: AppModel) {
        self.model = model
        panel = MenuPanel(contentRect: NSRect(x: 0, y: 0, width: MenuPanelState.windowWidth, height: 700),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        Self.shared = self

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.cancel() }
        let host = NSHostingView(rootView: PanelRoot(state: panelState).environment(model))
        host.sizingOptions = []
        panel.contentView = host

        if let button = item.button {
            button.target = self
            button.action = #selector(toggle(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.imagePosition = .imageLeading
            // Drop a .flyeq file or a picture with a FlyEQ QR code onto the menu bar symbol.
            let drop = StatusDropView(frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.onDrop = { [weak self] urls in self?.importFiles(urls) }
            button.addSubview(drop)
        }
        updateLabel()
        followSize()

        if !UserDefaults.standard.bool(forKey: SetupView.doneKey) || SetupView.forced {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(0.5))
                self?.showSetup()
            }
        }

        #if DEBUG
        // Screenshot hooks: `-showSettings` opens the settings window, `-showPopover` opens the panel after launch, `-showEditor` then opens the first EQ, `-showScan` the QR camera page.
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-showSettings") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.showSettings()
            }
        }
        if args.contains("-showGallery") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.showGallery()
            }
        }
        if args.contains("-showBattery") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.showBattery()
            }
        }
        if args.contains("-showHelp") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.showHelp()
            }
        }
        if args.contains("-showSoundFinder") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.showSoundFinder()
            }
        }
        if let i = args.firstIndex(of: "-writeCard"), i + 1 < args.count {
            // Writes the share card of every custom EQ as PNG into the given folder (QR decode check).
            let dir = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                for (n, eq) in (self?.model.customEQs ?? []).enumerated() {
                    let p = eq.shared(author: "u/test")
                    let link = try? p.link().absoluteString
                    try? PresetPoster.png(preset: p, link: link, phase: 2, scheme: .dark)?.write(to: dir.appending(path: "card\(n)-dark.png"))
                    try? PresetPoster.png(preset: p, link: link, phase: 2, scheme: .light)?.write(to: dir.appending(path: "card\(n)-light.png"))
                    try? (link ?? "").write(to: dir.appending(path: "card\(n).txt"), atomically: true, encoding: .utf8)
                }
            }
        }
        if let i = args.firstIndex(of: "-writeDiagnostics"), i + 1 < args.count {
            // Writes the diagnostic report (read only) to the given file, as the export would.
            let url = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                let start = Date()
                let doc = await self?.model.makeDiagnostics()
                try? doc?.data.write(to: url)
                print("diagnostics: \(doc?.fileName ?? "nil") in \(Date().timeIntervalSince(start)) s")
            }
        }
        if let i = args.firstIndex(of: "-writeUnknownDevices"), i + 1 < args.count {
            // Writes the report for earbuds without RACE (connected devices only, read only), as the export would.
            let url = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor in
                let probe = UnknownDevicesProbe()
                await probe.checkConnected()
                try? probe.document()?.data.write(to: url)
                try? "devices: \(probe.connected.count), error: \(probe.errorMessage ?? "-")\n"
                    .write(to: url.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
            }
        }
        if args.contains("-showUnknownDevices") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.showUnknownDevices()
            }
        }
        if args.contains("-showShare") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(ProcessInfo.processInfo.arguments.contains("-slowAnimations") ? 6 : 1.5))
                guard let self, let first = model.customEQs.first else { return }
                self.showShare(first.id)
            }
        }
        if let i = args.firstIndex(of: "-openURL"), i + 1 < args.count, let url = URL(string: args[i + 1]) {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                self?.handleOpen([url])
            }
        }
        #if DEBUG
        // Debug: open the hearing test (-showHearingTest), optionally straight at a sample result (-hearingSample).
        if args.contains("-showHearingTest") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2.5))
                self?.showHearingTest(sample: args.contains("-hearingSample"))
            }
        }
        #endif
        // Screen recordings for the README: a script moves the pointer and posts these steps, so clicks and
        // panel stay in sync without driving the real mouse buttons.
        if args.contains("-tour") {
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name("io.github.janhurn9400.FlyEQ.tour"),
                                                                object: nil, queue: .main) { [weak self] note in
                let step = note.object as? String
                MainActor.assumeIsolated {
                    guard let self else { return }
                    switch step {
                    case "open": self.open()
                    case "edit":
                        if let first = self.model.customEQs.first {
                            withAnimation(MenuPanelState.morph) { self.state.editing = first.id }
                        }
                    case "close": self.close()
                    default: break
                    }
                }
            }
        }
        // `-showRestartGuide`: the way through the restart after the bass fix, without headphones.
        if args.contains("-showRestartGuide") {
            let window = NSWindow(contentViewController: NSHostingController(rootView: RestartGuideDemo().frame(width: 440, height: 600)))
            window.title = "Restart Guide"
            window.level = .floating
            window.makeKeyAndOrderFront(nil)
            demoWindow = window
        }
        if args.contains("-showPopover") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                guard let self else { return }
                self.open()
                if args.contains("-showEditor"), let first = model.customEQs.first ?? model.newCustom().flatMap(model.customEQ) {
                    try? await Task.sleep(for: .seconds(1.5))
                    withAnimation(MenuPanelState.morph) { self.state.editing = first.id }
                }
                if args.contains("-showScan") {
                    try? await Task.sleep(for: .seconds(1.5))
                    withAnimation(MenuPanelState.morph) { self.state.scanning = true }
                }
                // Debug: `-showWindow` pulls the menu out into its window.
                if args.contains("-showWindow") {
                    try? await Task.sleep(for: .seconds(1.5))
                    self.detach()
                }
            }
        }
        #endif
    }

    /// Earbuds (or headphones) symbol plus the lower bud's battery level while connected; follows the model.
    private func updateLabel() {
        withObservationTracking {
            guard let button = item.button else { return }
            let image = NSImage(systemSymbolName: model.budsSymbol, accessibilityDescription: "FlyEQ")
            image?.isTemplate = true
            button.image = image
            if let b = model.session.battery, model.isReady {
                button.title = " \(model.isHeadphones ? b.right.percent : min(b.left.percent, b.right.percent)) %"
            } else {
                button.title = ""
            }
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateLabel() }
        }
    }

    /// The window is as tall as the larger of the current and the target bubble: it grows at once before the
    /// editor opens and shrinks only after the bubble has finished shrinking. Its top edge stays put.
    private func followSize() {
        withObservationTracking {
            _ = panelState.page
            _ = panelState.menuHeight
            _ = panelState.importHeight
            _ = panelState.share
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.fitWindow(shrinkLater: true)
                self.followSize()
            }
        }
    }

    private func windowHeight(for bubble: CGSize) -> CGFloat {
        let menu = bubble.height + MenuPanelState.arrowHeight + MenuPanelState.shadowRoom + 2
        guard let share = panelState.share else { return menu }
        return max(menu, share.origin.y + ShareBubble.size.height + MenuPanelState.arrowHeight + MenuPanelState.shadowRoom)
    }

    private func fitWindow(shrinkLater: Bool) {
        let target = windowHeight(for: panelState.bubbleSize)
        if target > panel.frame.height || !shrinkLater {
            setHeight(target)
        } else if target < panel.frame.height {
            let page = panelState.page
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(0.6 * MenuPanelState.slow))
                guard let self, self.panelState.page == page else { return }
                self.setHeight(self.windowHeight(for: self.panelState.bubbleSize))
            }
        }
    }

    private func setHeight(_ height: CGFloat) {
        var frame = panel.frame
        guard frame.height != height else { return }
        let top = frame.maxY
        frame.size.height = height
        frame.origin.y = top - height
        panel.setFrame(frame, display: true)
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        if state.isOpen {
            close()
        } else if Date().timeIntervalSince(lastClose) > 0.3 {
            // The same click may already have closed the panel (it lost the focus); don't reopen it then.
            open()
        }
    }

    func open() {
        if let menuWindow {
            if menuWindow.isMiniaturized { menuWindow.deminiaturize(nil) }
            DockPresence.present(menuWindow)
            return
        }
        guard let button = item.button, let buttonWindow = button.window else { return }
        closeTask?.cancel()
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (buttonWindow.screen ?? NSScreen.main)?.frame ?? .zero
        let width = MenuPanelState.windowWidth
        // Centred on the status item; the transparent sides may reach past the screen edge, the bubbles stay on it.
        let x = anchor.midX - width / 2
        let height = windowHeight(for: state.bubbleSize)
        panel.setFrame(NSRect(x: x, y: anchor.minY - height, width: width, height: height), display: false)
        state.arrowX = anchor.midX - x
        let margin = MenuPanelState.margin
        state.usable = max(screen.minX - x + margin, margin)...min(screen.maxX - x - margin, width - margin)

        panel.alphaValue = 0
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16 * MenuPanelState.slow
            panel.animator().alphaValue = 1
        }
        withAnimation(MenuPanelState.swing) { state.isOpen = true }
        model.setVisible(true)

        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    /// Closes the bubble; the menu as a window stays open.
    func close() {
        guard state.isOpen else { return }
        model.setVisible(false)
        lastClose = Date()
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        withAnimation(MenuPanelState.swing) { state.isOpen = false }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18 * MenuPanelState.slow
            panel.animator().alphaValue = 0
        }
        closeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.2 * MenuPanelState.slow))
            guard let self, !Task.isCancelled else { return }
            self.panel.orderOut(nil)
            self.panelState.reset()
            self.fitWindow(shrinkLater: false)
        }
    }

    /// Escape: back from the editor, else close.
    private func cancel() {
        if state.share != nil {
            closeShare()
        } else if state.importing != nil {
            withAnimation(MenuPanelState.morph) { state.importing = nil }
        } else if state.scanning {
            withAnimation(MenuPanelState.morph) { state.scanning = false }
        } else if state.editing != nil {
            withAnimation(MenuPanelState.morph) { state.editing = nil }
        } else {
            close()
        }
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        let visible = window.occlusionState.contains(.visible)
        if window === panel { panelState.isOnScreen = visible }
        if window === menuWindow { windowState.isOnScreen = visible }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard notification.object as? NSWindow === panel else { return }
        // Leave it open while one of our own sheets or dialogs has the focus.
        if NSApp.keyWindow?.sheetParent == panel || panel.attachedSheet != nil { return }
        // The camera prompt takes the focus the first time the scanner opens; the page waits for the answer.
        if state.scanning, AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { return }
        close()
    }

    // MARK: The menu as a window

    /// Pulls the menu out of the menu bar: the same pages in a normal window that can be moved, resized and tiled. It
    /// opens where the bubble was, later where the user left it; the page shown comes along.
    func detach() {
        guard menuWindow == nil else { return open() }
        let size = panelState.bubbleSize
        let f = panel.frame
        let left = min(max(panelState.arrowX - size.width / 2, panelState.usable.lowerBound), panelState.usable.upperBound - size.width)
        let bubble = NSRect(x: f.minX + left, y: f.maxY - 2 - MenuPanelState.arrowHeight - size.height, width: size.width, height: size.height)

        moveEditor()
        windowState.takeOver(panelState)
        close()
        let host = NSHostingController(rootView: MenuWindowRoot(state: windowState).environment(model))
        host.sizingOptions = []
        let window = NSWindow(contentViewController: host)
        window.title = "FlyEQ"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.animationBehavior = .documentWindow
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 380, height: 420)
        let pin = NSTitlebarAccessoryViewController()
        pin.layoutAttribute = .trailing
        let button = NSHostingView(rootView: AttachButton())
        button.setFrameSize(button.fittingSize)
        pin.view = button
        window.addTitlebarAccessoryViewController(pin)
        // Never smaller than the window's own minimum, and inside the screen.
        var frame = bubble
        frame.size.width = max(frame.width, 400)
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? frame
        frame.size.height = min(max(frame.height + 28, 480), visible.height)
        frame.origin.y = max(bubble.maxY - frame.height, visible.minY)
        frame.origin.x = min(frame.minX, visible.maxX - frame.width)
        window.setFrame(frame, display: false)
        window.setFrameUsingName(Self.menuWindowName)
        window.setFrameAutosaveName(Self.menuWindowName)
        window.delegate = self
        menuWindow = window
        model.setVisible(true)
        DockPresence.present(window)
    }

    private static let menuWindowName = "FlyEQMenuWindow"

    /// Back into the menu bar, open on the same page.
    func attach() {
        guard let window = menuWindow else { return }
        moveEditor()
        closeTask?.cancel()
        panelState.reset()
        panelState.takeOver(windowState)
        window.close()  // clears `menuWindow` (windowWillClose)
        open()
    }

    /// The editor that disappears must not end the editing: the same one appears in the other place.
    private func moveEditor() {
        model.movesEditor = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.2 * MenuPanelState.slow + 0.5))
            guard let self else { return }
            self.model.movesEditor = false
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = menuWindow, notification.object as? NSWindow === window else { return }
        menuWindow = nil
        model.setVisible(false)
        windowState.reset()
        // Kept until its pages have seen the reset (an untouched new EQ is dropped when its editor disappears).
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.5))
            window.contentViewController = nil
        }
    }

    func windowDidMiniaturize(_ notification: Notification) { if notification.object as? NSWindow === menuWindow { model.setVisible(false) } }
    func windowDidDeminiaturize(_ notification: Notification) { if notification.object as? NSWindow === menuWindow { model.setVisible(true) } }

    /// Native menu under the "more" button: settings, debug log, quit.
    func showMoreMenu() {
        let menu = NSMenu()
        let settings = NSMenuItem(title: String(localized: "Settings …"), action: #selector(openSettings), keyEquivalent: ",")
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        let log = NSMenuItem(title: String(localized: "Debug-Log"), action: #selector(openLog), keyEquivalent: "")
        log.image = NSImage(systemSymbolName: "list.bullet.rectangle", accessibilityDescription: nil)
        let setup = NSMenuItem(title: String(localized: "Setup …"), action: #selector(openSetup), keyEquivalent: "")
        setup.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        let update = NSMenuItem(title: String(localized: "Check for Updates …"), action: #selector(checkForUpdates), keyEquivalent: "")
        update.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        let quit = NSMenuItem(title: String(localized: "Quit FlyEQ"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        let diagnose = NSMenuItem(title: String(localized: "Export diagnostics …"), action: #selector(exportDiagnostics), keyEquivalent: "")
        diagnose.image = NSImage(systemSymbolName: "stethoscope", accessibilityDescription: nil)
        diagnose.isEnabled = model.isReady
        let unknown = NSMenuItem(title: String(localized: "Unknown earbuds: create report …"), action: #selector(showUnknownDevices), keyEquivalent: "")
        unknown.image = NSImage(systemSymbolName: "doc.text.magnifyingglass", accessibilityDescription: nil)
        menu.autoenablesItems = false
        let help = NSMenuItem(title: String(localized: "Help …"), action: #selector(openHelp), keyEquivalent: "")
        help.image = NSImage(systemSymbolName: "questionmark.circle", accessibilityDescription: nil)
        for item in [settings, setup, log, diagnose, unknown, update, help] { item.target = self }
        menu.items = [settings, setup] + (HelpView.isShown(model) ? [help] : []) + [.separator(), model.isReady ? diagnose : unknown, log, .separator(), update, quit]
        guard let view = hostWindow.contentView, let event = NSApp.currentEvent else { return }
        menu.popUp(positioning: nil, at: view.convert(event.locationInWindow, from: nil), in: view)
    }

    @objc private func openSettings() { showSettings() }
    @objc private func openHelp() { showHelp() }
    @objc private func openLog() { showLog() }
    @objc private func openSetup() { showSetup() }
    @objc private func checkForUpdates() { close(); AppUpdates.shared.checkNow() }

    /// Reads the diagnostic report (read only) and saves it where the user picks.
    @objc func exportDiagnostics() {
        close()
        Task { @MainActor in
            guard let document = await model.makeDiagnostics() else { NSSound.beep(); return }
            NSApp.activate()
            let panel = NSSavePanel()
            panel.nameFieldStringValue = document.fileName
            panel.allowedContentTypes = [.json]
            if panel.runModal() == .OK, let url = panel.url { try? document.data.write(to: url) }
        }
    }

    /// The report for earbuds without RACE, in its own window (it scans and saves a file, longer than the menu stays open).
    @objc func showUnknownDevices() {
        close()
        if unknownDevicesWindow == nil {
            let host = NSHostingController(rootView: UnknownDevicesView(onClose: { [weak self] in
                self?.unknownDevicesWindow?.close()
            }).environment(model))
            host.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: host)
            window.title = String(localized: "Unknown earbuds")
            window.animationBehavior = .documentWindow
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            unknownDevicesWindow = window
        }
        DockPresence.present(unknownDevicesWindow)
    }

    /// `pane`: the tab to open on; nil keeps the one shown last.
    func showSettings(_ pane: BudsSettingsView.Pane? = nil) {
        close()
        if settingsWindow == nil {
            // Toolbar tabs like the system's own settings windows: the content cross-fades and the window resizes
            // to each pane with AppKit's animation.
            let tabs = SettingsTabsController()
            tabs.tabStyle = .toolbar
            tabs.transitionOptions = [.crossfade, .allowUserInteraction]
            for pane in BudsSettingsView.Pane.allCases {
                let host = NSHostingController(rootView: BudsSettingsView(pane: pane).environment(model))
                // No size of its own: the tab view controller would jump the window to it at once.
                host.sizingOptions = []
                tabs.measure[ObjectIdentifier(host)] = { [weak host] in
                    host?.sizeThatFits(in: NSSize(width: 460, height: CGFloat.greatestFiniteMagnitude)) ?? .zero
                }
                host.title = pane.title  // the window takes the selected pane's name, like the system's settings
                let item = NSTabViewItem(viewController: host)
                item.label = pane.title
                item.image = NSImage(systemSymbolName: pane == .earbuds ? model.budsSymbol : pane.symbol, accessibilityDescription: pane.title)
                tabs.addTabViewItem(item)
            }
            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable]
            window.toolbarStyle = .preference
            window.animationBehavior = .documentWindow
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        // The model may have been picked since the window was made.
        if let tabs = settingsWindow?.contentViewController as? NSTabViewController {
            for (item, pane) in zip(tabs.tabViewItems, BudsSettingsView.Pane.allCases) where pane == .earbuds {
                item.image = NSImage(systemSymbolName: model.budsSymbol, accessibilityDescription: pane.title)
            }
            if let pane, let i = BudsSettingsView.Pane.allCases.firstIndex(of: pane) { tabs.selectedTabViewItemIndex = i }
        }
        DockPresence.present(settingsWindow)
    }

    /// Share popup for one custom EQ: its own glass bubble growing out of the clicked share button, in the same
    /// window as the menu. `button`: the share button's frame in the panel (SwiftUI global coordinates);
    /// nil = at the pointer.
    func showShare(_ id: UUID, from button: CGRect? = nil) {
        if !state.isOpen { open() }
        let f = hostWindow.frame
        let rect = button ?? {
            let p = NSEvent.mouseLocation
            return CGRect(x: p.x - f.minX, y: f.maxY - p.y, width: 0, height: 0)
        }()
        if menuWindow != nil {
            // The window shows it as a normal popover at the button.
            state.share = .init(id: id, origin: .zero, arrowX: 0, arrowAtBottom: false, button: rect)
            return
        }
        let size = ShareBubble.size
        let full = size.height + MenuPanelState.arrowHeight
        let gap: CGFloat = 4
        // Below the button when it fits on screen, else above it.
        let screenBottom = f.maxY - ((panel.screen ?? NSScreen.main)?.visibleFrame.minY ?? 0)
        let below = rect.maxY + gap + full + MenuPanelState.margin <= screenBottom
        let top = below ? rect.maxY + gap : max(rect.minY - gap - full, 0)
        let left = min(max(rect.midX - size.width / 2, state.usable.lowerBound), state.usable.upperBound - size.width)
        shareCloseTask?.cancel()
        state.share = .init(id: id, origin: CGPoint(x: left, y: top), arrowX: rect.midX - left, arrowAtBottom: !below, button: rect)
        fitWindow(shrinkLater: true)
        // One frame closed first (small, transparent), so it always swings open, also when the window had to grow.
        state.shareOpen = false
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(40))
            guard let self, self.state.share?.id == id else { return }
            withAnimation(MenuPanelState.swing) { self.state.shareOpen = true }
        }
    }

    func clickOutside() {
        if state.share != nil { closeShare() } else { close() }
    }

    func closeShare() {
        guard state.share != nil else { return }
        withAnimation(MenuPanelState.swing) { state.shareOpen = false }
        shareCloseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.25 * MenuPanelState.slow))
            guard let self, !Task.isCancelled, !self.state.shareOpen else { return }
            self.state.share = nil
        }
    }

    /// Links and `.flyeq` files opened from Finder, Safari, Messages …: shown as a page in the bubble.
    func handleOpen(_ urls: [URL], transfer: Bool = false) {
        // One left from before must not show up when this one can't be read. (Pasted text is already in the model.)
        if !urls.isEmpty { model.incomingPreset = nil }
        for url in urls { model.open(url, transfer: transfer) }
        if model.incomingLibrary != nil {
            withAnimation(MenuPanelState.morph) { state.scanning = false }
            state.transferScan = false
            confirmLibrary()
            return
        }
        if !state.isOpen { open() }
        if let incoming = model.incomingPreset {
            withAnimation(MenuPanelState.morph) {
                state.scanning = false
                state.importing = incoming.preset
            }
        }
    }


    func startScan() {
        state.transferScan = false
        withAnimation(MenuPanelState.morph) { state.scanning = true }
    }

    /// Settings › "Receive EQs": the scan page (its file button opens a `.flyeqlib`).
    func receiveTransfer() {
        state.transferScan = true
        if !state.isOpen { open() }
        withAnimation(MenuPanelState.morph) {
            state.editing = nil
            state.scanning = true
        }
    }

    func receiveTransferFile() {
        close()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.flyeqLibrary, .json]
        panel.message = String(localized: "Choose the FlyEQ file from the other device (.flyeqlib).")
        panel.prompt = String(localized: "Receive")
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            self?.handleOpen(panel.urls, transfer: true)
        }
    }

    /// Asks before a received collection is added (with a warning when it came the preset way).
    private func confirmLibrary() {
        guard let incoming = model.incomingLibrary else { return }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = incoming.title
        alert.informativeText = incoming.message
        alert.alertStyle = incoming.warn ? .warning : .informational
        let canAdd = incoming.canAdd
        let alsoTuning = incoming.alsoTuningTitle
        if canAdd { alert.addButton(withTitle: incoming.confirmTitle) }
        if let alsoTuning { alert.addButton(withTitle: alsoTuning) }
        alert.addButton(withTitle: String(localized: "Cancel"))
        if canAdd, incoming.warn {
            // A collection that came the preset way: "Cancel" is the default (Return).
            alert.buttons[0].keyEquivalent = ""
            alert.buttons.last?.keyEquivalent = "\r"
        }
        let response = alert.runModal()
        if canAdd, response == .alertFirstButtonReturn {
            model.importLibrary(incoming.library, tuning: incoming.confirmTuning)
            if !state.isOpen { open() }
        } else if alsoTuning != nil, response == .alertSecondButtonReturn {
            model.importLibrary(incoming.library, tuning: incoming.tuning)
            if !state.isOpen { open() }
        } else {
            model.incomingLibrary = nil
        }
    }

    func importFromMenu() { importPreset() }

    func pasteEQText() {
        model.incomingPreset = nil
        model.pasteEQText()
        handleOpen([])
    }

    /// "Import preset …": a `.flyeq` file, or a picture with a FlyEQ QR code (a screenshot from Reddit, say).
    func importPreset() {
        close()
        let open = NSOpenPanel()
        open.allowedContentTypes = [.flyeqPreset, .flyeqLibrary, .json, .image, .plainText]
        open.allowsMultipleSelection = false
        open.message = String(localized: "Choose a .flyeq file, a picture with a FlyEQ QR code, or an EQ text file (AutoEQ, Equalizer APO).")
        open.prompt = String(localized: "Import")
        NSApp.activate()
        open.begin { [weak self] response in
            guard response == .OK else { return }
            self?.importFiles(open.urls)
        }
    }

    /// Files from the open panel or from a drop: preset files go straight to the import page, pictures are
    /// searched for a FlyEQ QR code first. Either way the import page still asks before anything is stored.
    func importFiles(_ urls: [URL]) {
        guard let url = urls.first else { return }
        if url.isFileURL, UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
            Task { @MainActor in
                let scoped = url.startAccessingSecurityScopedResource()
                let data = try? Data(contentsOf: url)
                if scoped { url.stopAccessingSecurityScopedResource() }
                let links = await Task.detached { data.map(QRReader.links(in:)) ?? [] }.value
                if let link = links.first {
                    handleOpen([link])
                } else {
                    model.errorMessage = String(localized: "No FlyEQ QR code was found in the image.")
                    if !state.isOpen { open() }
                }
            }
        } else {
            handleOpen([url])
        }
    }

    /// First launch (or from the more menu): the setup in its own window.
    func showSetup() {
        close()
        if setupWindow == nil {
            let host = NSHostingController(rootView: SetupView { [weak self] in
                UserDefaults.standard.set(true, forKey: SetupView.doneKey)
                self?.setupWindow?.close()
            }.environment(model))
            host.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: host)
            window.title = String(localized: "Set Up FlyEQ")
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.center()
            setupWindow = window
        }
        DockPresence.present(setupWindow)
    }

    /// Brings a window that is still open to the front, also out of the Dock (a minimised one is not "visible": a
    /// second hearing test would start next to it).
    private func reopen(_ window: NSWindow?) -> Bool {
        guard let window, window.isVisible || window.isMiniaturized else { return false }
        if window.isMiniaturized { window.deminiaturize(nil) }
        DockPresence.present(window)
        return true
    }

    func showHearingTest(adjust: Bool = false, sample: Bool = false) {
        close()
        if reopen(hearingWindow) { return }
        let test = HearingTest(model: model, adjust: adjust)
        #if DEBUG
        if sample { test.showSample() }
        #endif
        let host = NSHostingController(rootView: HearingTestView(test: test) { [weak self] in
            self?.hearingWindow?.close()
        }.environment(model))
        host.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: host)
        window.title = String(localized: "Hearing Test")
        window.animationBehavior = .documentWindow
        // A normal window: closing it mid-test asks first (`sheetDismissal`), like a swipe on the iPhone.
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()
        hearingWindow = window
        DockPresence.present(window)
    }

    /// The preset gallery in its own window; a chosen preset opens as the import page in the menu bubble.
    @objc func showGallery() {
        close()
        if reopen(galleryWindow) { return }
        let view = NavigationStack {
            GalleryView { [weak self] preset in self?.importFromGallery(preset) }
        }
        .frame(minWidth: 380, idealWidth: 420, minHeight: 480, idealHeight: 620)
        .environment(model)
        let host = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: host)
        window.title = String(localized: "Preset Gallery")
        window.animationBehavior = .documentWindow
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 420, height: 620))
        window.center()
        galleryWindow = window
        DockPresence.present(window)
    }

    private func importFromGallery(_ preset: SharedPreset) {
        model.incomingPreset = IncomingPreset(preset: preset)
        if !state.isOpen { open() }
        withAnimation(MenuPanelState.morph) {
            state.scanning = false
            state.importing = preset
        }
    }

    /// The battery page (time left, history, full charge, cycles) in its own window.
    func showBattery() {
        close()
        if reopen(batteryWindow) { return }
        let host = NSHostingController(rootView: BatteryView().formStyle(.grouped).frame(width: 460, height: 640).environment(model))
        let window = NSWindow(contentViewController: host)
        window.title = String(localized: "Battery")
        window.animationBehavior = .documentWindow
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.center()
        batteryWindow = window
        DockPresence.present(window)
    }

    /// Guides and tips for the headphones, in their own window.
    func showHelp() {
        close()
        if reopen(helpWindow) { return }
        let host = NSHostingController(rootView: HelpWindow().environment(model))
        host.sceneBridgingOptions = [.toolbars, .title]  // the back button of its pages lives in the window's toolbar
        let window = NSWindow(contentViewController: host)
        window.title = String(localized: "Help")
        window.animationBehavior = .documentWindow
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        helpWindow = window
        DockPresence.present(window)
    }

    func showSoundFinder() {
        close()
        if reopen(soundFinderWindow) { return }
        let host = NSHostingController(rootView: SoundFinderView(finder: SoundFinder.make(model)) { [weak self] in
            self?.soundFinderWindow?.close()
        }.environment(model))
        host.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: host)
        window.title = String(localized: "Find My Sound")
        window.animationBehavior = .documentWindow
        // A normal window: closing it mid-test asks first (`sheetDismissal`), like a swipe on the iPhone.
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()
        soundFinderWindow = window
        DockPresence.present(window)
    }

    /// "Describe your sound" in its own window (not a sheet in the menu bubble, which would dim the panel behind it grey).
    /// From the setup: the menu stands on the new EQ's editor, so leaving that one drops it if nothing was described.
    func showDescribe(new id: UUID) {
        state.editing = id
        showDescribe(id)
    }

    func showDescribe(_ id: UUID, rewording: EQChange? = nil) {
        close()
        if let describeWindow, describeWindow.isVisible || describeWindow.isMiniaturized {
            if describedEQ == id, rewording == nil, reopen(describeWindow) { return }
            describeWindow.close()  // open for another EQ: it would go on changing that one
        }
        describedEQ = id
        let host = NSHostingController(rootView: DescribeEQView(id: id, onClose: { [weak self] in
            self?.describeWindow?.close()
        }, onCreated: { [weak self] in self?.state.editing = $0 }, rewording: rewording, onApplied: { [weak self] in
            // Back to the EQ it changed, where the change can be undone or adjusted.
            self?.state.editing = id
            self?.open()
        }).environment(model))
        host.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: host)
        window.title = String(localized: "Describe your sound")
        window.animationBehavior = .documentWindow
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()
        describeWindow = window
        DockPresence.present(window)
    }

    func showLog() {
        close()
        if logWindow == nil {
            let host = NSHostingController(rootView: LogView().environment(model)
                .frame(minWidth: 560, minHeight: 360))
            let window = NSWindow(contentViewController: host)
            window.title = String(localized: "FlyEQ Debug-Log")
            window.animationBehavior = .documentWindow
            window.setContentSize(NSSize(width: 720, height: 480))
            window.isReleasedWhenClosed = false
            window.center()
            logWindow = window
        }
        DockPresence.present(logWindow)
    }
}

/// Settings tabs that glide the window to each pane's height (keeping its top edge), as the system's own
/// settings windows do, instead of letting it jump.
private final class SettingsTabsController: NSTabViewController {
    /// The window follows its content view controller's preferred size at once; reporting a size only the
    /// animation below changes keeps it from jumping ahead of the animation.
    private var settledSize = NSSize.zero
    override var preferredContentSize: NSSize {
        get { settledSize }
        set {}
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if let item = tabViewItems[safe: selectedTabViewItemIndex] { fit(to: item, animate: false) }
    }

    /// Glide to the new pane's size first, then switch: AppKit would otherwise size the window to it at once.
    override func tabView(_ tabView: NSTabView, willSelect item: NSTabViewItem?) {
        if let item, view.window?.isVisible == true { fit(to: item, animate: true) }
        super.tabView(tabView, willSelect: item)
    }

    /// Each pane's natural size, measured by SwiftUI (the panes report none themselves).
    var measure: [ObjectIdentifier: () -> NSSize] = [:]

    override func viewWillAppear() {
        super.viewWillAppear()
        // The settings may still be loading when the window opens: settle again once they are in.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard let self, let item = self.tabViewItems[safe: self.selectedTabViewItemIndex] else { return }
            self.fit(to: item, animate: true)
        }
    }

    private func fit(to item: NSTabViewItem, animate: Bool) {
        guard let window = view.window, let pane = item.viewController,
              var size = measure[ObjectIdentifier(pane)]?(), size.height > 0 else { return }
        size.width = max(size.width, 460)
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            // Never taller than the screen (the pane scrolls); the top edge stays where it is when it can.
            frame.size.height = min(frame.height, visible.height - 40)
            frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
            if frame.minY < visible.minY { frame.origin.y = visible.minY + 20 }
        } else {
            frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        }
        settledSize = window.contentRect(forFrameRect: frame).size
        guard frame != window.frame else { return }
        // AppKit's own window resize animation (the one the system's settings windows use).
        window.setFrame(frame, display: true, animate: animate)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Transparent layer over the status item button that takes file drops. Clicks pass through to the button.
private final class StatusDropView: NSView {
    var onDrop: (([URL]) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Only drags land here; mouse clicks go to the button below.
    override func hitTest(_ point: NSPoint) -> NSView? {
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .mouseMoved:
            nil
        default:
            super.hitTest(point)
        }
    }

    private func urls(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    private func accepts(_ info: NSDraggingInfo) -> Bool {
        urls(info).contains { url in
            guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
            return type.conforms(to: .flyeqPreset) || type.conforms(to: .flyeqLibrary) || type.conforms(to: .json)
                || type.conforms(to: .image) || type.conforms(to: .plainText)
        }
    }

    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
        guard accepts(info) else { return [] }
        (superview as? NSButton)?.highlight(true)
        return .copy
    }

    override func draggingExited(_ info: NSDraggingInfo?) {
        (superview as? NSButton)?.highlight(false)
    }

    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        (superview as? NSButton)?.highlight(false)
        let list = urls(info)
        guard !list.isEmpty else { return false }
        onDrop?(list)
        return true
    }
}
#endif
