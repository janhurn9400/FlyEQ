import RaceKit
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Graphical editor for one custom EQ. Every change is stored and, while the curve is active, sent live.
struct EQEditorView: View {
    #if os(iOS)
    private static let toneTicks = stride(from: -6.0, through: 6, by: 1).map { $0 }
    #else
    private static let toneTicks = [-6.0, 0, 6]
    #endif
    @Environment(AppModel.self) private var model
    let id: UUID
    /// "Describe a change" made a new EQ instead: show that one (iPhone; the Mac menu does it itself).
    var onSwitch: ((UUID) -> Void)? = nil
    @State private var selected = 0
    /// A mode switch that would lose detail and waits for confirmation.
    @State private var pendingMode: EQMode?
    /// The control touched last; its explanation is shown under the sliders.
    @State private var focusedTone: Int?
    /// Simple mode: glass blob (default) or three sliders.
    @AppStorage("simpleEQBlob") private var simpleBlob = true
    @State private var focusedBand: Int?
    @State private var sharing = false
    @Namespace private var shareSpace
    @State private var shareButtonFrame: CGRect?
    /// An EQ from "Find my sound" opens on its result; this switches to the normal controls.
    @State private var adjusting = false
    /// "Describe your sound" sheet (FlyEQ's natural-language tuner).
    @State private var describing = false
    /// The earlier change that sheet words differently (nil: a new one).
    @State private var rewording: EQChange?

    var body: some View {
        if let eq = model.customEQ(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    #if os(macOS)
                    header(eq)
                    #endif
                    if let found = eq.found {
                        Picker("View", selection: $adjusting.animation(.smooth)) {
                            Label("Result", systemImage: FoundSound.symbol).tag(false)
                            Label("Adjust", systemImage: "slider.horizontal.3").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        if !adjusting {
                            FoundSoundPage(eq: eq, found: found)
                                .transition(.opacity)
                        }
                    }
                    if eq.found == nil || adjusting {
                        Group {
                            describeButton(eq)
                            if let log = eq.changes {
                                DescribedChangesCard(eq: eq, log: log) { describe($0) }
                                    .transition(.blurReplace)
                            }
                            basePicker(eq)
                            modePicker(eq)
                            CleanBassNote(bands: eq.bands, base: eq.base)
                            BESShareNote(id: eq.id)
                            switch eq.mode {
                            case .basic: basic(eq)
                            case .graphic: simple(eq)
                            case .parametric: advanced(eq)
                            }
                        }
                        .transition(.opacity)
                    }
                }
                .padding()
                .animation(.smooth, value: eq.mode)
                // The card of described changes grows and shrinks: what stands below it moves along.
                .animation(.smooth, value: eq.changes?.changes.map(\.id))
                .animation(.smooth, value: eq.changes?.isEditedByHand(eq.bands))
                .animation(.smooth, value: eq.base)
            }
            .rowSwipeContainer()
            #if os(macOS)
            // The menu's own one belongs to its main page.
            .overlay(alignment: .bottom) { UndoToast().padding(10) }
            .animation(.smooth, value: model.undoOffer?.id)
            #endif
            #if os(iOS)
            .modifier(GainTypingHost())
            // Tap the title, then "Rename" to edit the name in place (the system rename in the navigation bar).
            .navigationTitle(Binding(get: { eq.name },
                                     set: { model.renameCustom(id, to: String($0.prefix(SharedPreset.maxNameLength))) }))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu { RenameButton() }
            // Live badge and share button sit in the navigation bar, next to the name.
            .toolbar {
                if model.activeCustomID == id, model.canWrite {
                    ToolbarItem(placement: .topBarTrailing) { liveBadge }
                    if #available(iOS 26, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
                }
                ToolbarItem(placement: .topBarTrailing) { shareButton }
            }
            #else
            .navigationTitle(eq.name)
            #endif
            .auraPage()
            #if os(iOS)
            .sheet(isPresented: $describing) { DescribeEQView(id: id, onCreated: onSwitch, rewording: rewording) }
            #endif
            #if os(iOS)
            .sheet(isPresented: $sharing) {
                // Grows out of the share button.
                ShareView(id: id)
                    .presentationDragIndicator(.visible)
                    .presentationBackground { GlassAuraBackground(theme: PresetTheme.at(eq.effectiveTheme)) }
                    .navigationTransition(.zoom(sourceID: "share", in: shareSpace))
            }
            #endif
            .onAppear {
                selected = min(selected, eq.bands.count - 1)
                model.isEditing = true
                if model.activeCustomID != id { model.applyCustom(id) }
            }
            #if os(iOS)
            // From the setup: straight on to describing, once the editor has slid in.
            .task {
                guard model.describeRequest == id else { return }
                model.describeRequest = nil
                try? await Task.sleep(for: .milliseconds(500))
                describe()
            }
            #endif
            // Fewer bands than before (undo, "Describe a change"): the selection stays on one that exists.
            .onChange(of: eq.bands.count) { _, n in selected = min(selected, max(n - 1, 0)) }
            // Known earbuds that connect meanwhile are offered, not switched to under the editor.
            .onDisappear {
                guard !model.movesEditor else { return }
                model.isEditing = false
                model.discardUntouchedDraft(id)
            }
            .confirmationDialog(pendingMode.map { String(localized: "Switch to \($0.title)?") } ?? "",
                                isPresented: Binding(get: { pendingMode != nil }, set: { if !$0 { pendingMode = nil } }),
                                titleVisibility: .visible) {
                Button("Switch") {
                    selected = 0
                    if let target = pendingMode { model.updateCustom(eq.withMode(target)) }
                    pendingMode = nil
                }
            } message: {
                Text(pendingMode == .basic
                     ? String(localized: "The curve is approximated with bass, mids and treble. Settings of individual bands are lost.")
                     : String(localized: "The curve is transferred to the 10 fixed bands. Custom frequencies and Q values are lost."))
            }
        } else {
            ContentUnavailableView("EQ not found", systemImage: "slider.horizontal.3")
        }
    }

    /// FlyEQ's signature entry: shape this EQ in plain language. Reads as the hero while the curve is still flat
    /// ("Describe your sound"), as a quieter edit afterwards ("Describe a change").
    private func describeButton(_ eq: CustomEQ) -> some View {
        let flat = isFlat(eq)
        return Button { describe() } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.title3).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(flat ? "Describe your sound" : "Describe a change")
                        .font(.app(.body, weight: .demiBold))
                    Text(flat ? "Say what you want — we'll tune it" : "Change it in plain words")
                        .font(.app(.footnote)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(AppColor.card, in: .rect(cornerRadius: 18))
        .overlay {
            if flat { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1) }
        }
    }

    private func describe(_ change: EQChange? = nil) {
        #if os(macOS)
        // Own window on the Mac — a sheet here would dim the menu bubble behind it grey.
        MenuBarController.shared?.showDescribe(id, rewording: change)
        #else
        rewording = change
        describing = true
        #endif
    }

    private func isFlat(_ eq: CustomEQ) -> Bool { eq.bands.allSatisfy { $0.gain == 0 } }

    /// The factory tuning the curve builds on. The sliders change the sound relative to it.
    private func basePicker(_ eq: CustomEQ) -> some View {
        // Side by side while the text fits on its line; otherwise the picker moves below it (a long choice such as
        // "Flat (your own curve only)" squeezed the text to one word per line).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                baseText(eq)
                Spacer(minLength: 8)
                baseMenu(eq)
            }
            VStack(alignment: .leading, spacing: 6) {
                baseText(eq)
                baseMenu(eq)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppColor.card, in: .rect(cornerRadius: 18))
    }

    private func baseText(_ eq: CustomEQ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Sound base").font(.app(.body, weight: .demiBold))
            Text(eq.base == nil ? String(localized: "Flat: your curve alone, without a factory tuning") : String(localized: "Your controls adjust this tuning"))
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func baseMenu(_ eq: CustomEQ) -> some View {
        Picker("Sound base", selection: Binding(
            get: { eq.base },
            set: { var c = eq; c.base = $0; model.updateCustom(c) })) {
            ForEach(model.availablePresets) { preset in
                Label(model.presetName(preset), systemImage: preset.symbol).tag(Optional(preset))
            }
            Divider()
            Label("Flat (your own curve only)", systemImage: "minus").tag(EQPreset?.none)
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }

    /// Basic, 10-band or parametric. Moving to a simpler mode asks first if it would change the curve.
    private func modePicker(_ eq: CustomEQ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Editing", selection: Binding(
                get: { eq.mode },
                set: { target in
                    guard target != eq.mode else { return }
                    if eq.switchIsLossless(to: target) {
                        selected = 0
                        model.updateCustom(eq.withMode(target))
                    } else {
                        pendingMode = target
                    }
                })) {
                ForEach(EQMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(eq.mode.summary)
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                // The words fade; switching the animation off here made the line jump ahead of everything around it.
                .contentTransition(.opacity)
        }
    }

    // MARK: Basic

    /// Three tone controls; their explanation follows the control being adjusted.
    private func basic(_ eq: CustomEQ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            let sliders = !simpleBlob
            // Kept compact here: the blob is the control, the curve shows what gets sent (and shared).
            EQGraph(bands: eq.bands, selected: .constant(-1), showsPoints: false) { _, _ in }
                .frame(height: sliders ? 130 : 72)
                .padding(sliders ? 12 : 8)
                .background(AppColor.card, in: .rect(cornerRadius: sliders ? 22 : 16))
                .accessibilityHidden(true)

            if sliders {
                VStack(spacing: 14) {
                    ForEach(0..<3, id: \.self) { i in
                        toneRow(eq, i)
                    }
                }
                .padding(14)
                .background(AppColor.card, in: .rect(cornerRadius: 22))
            } else {
                ToneBlob(tone: eq.tone) { gains in
                    var copy = eq
                    for (i, g) in gains.enumerated() { copy = copy.withTone(i, g) }
                    model.updateCustom(copy)
                } onFocus: { focusedTone = $0 }
                .frame(maxWidth: 430)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            VStack(alignment: .leading, spacing: 16) {
                explanation(focusedTone.map { "\(ToneEQ.names[$0]) · \(ToneEQ.ranges[$0]): \(ToneEQ.details[$0])" })
                HStack {
                    Picker("Appearance", selection: $simpleBlob.animation(.smooth)) {
                        Label("Blob", systemImage: "drop").tag(true)
                        Label("Sliders", systemImage: "slider.horizontal.3").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Spacer()
                }
                resetRow(eq)
            }
            .animation(.smooth, value: focusedTone)   // the explanation can take one line more
            .geometryGroup()
        }
    }

    private func toneRow(_ eq: CustomEQ, _ i: Int) -> some View {
        let gain = eq.tone.indices.contains(i) ? eq.tone[i] : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(ToneEQ.names[i]).font(.app(.body, weight: .demiBold))
                Text(ToneEQ.ranges[i]).font(.app(.footnote)).foregroundStyle(.secondary)
                Spacer()
                Text(gain == 0 ? "0 dB" : String(format: "%+.0f dB", gain))
                    .font(.app(.callout, weight: .demiBold))
                    .monospacedDigit()
                    .foregroundStyle(gain == 0 ? .secondary : .primary)
                    .contentTransition(.numericText(value: gain))
                    .animation(.snappy, value: gain)
            }
            // iOS snaps to the ticks: one per dB gives whole-dB steps. The Mac only draws them.
            DBSlider(value: Binding(get: { gain }, set: { v in
                focusedTone = i
                let g = v.rounded()
                if g != gain { model.updateCustom(eq.withTone(i, g)) }
            }), range: ToneEQ.range, ticks: Self.toneTicks) {
                Text(ToneEQ.names[i])
            }
            .labelsHidden()
            .tint(AppColor.accent)
            .dragFeedback(gain, mark: reachesZero)
        }
        .help("\(ToneEQ.ranges[i]): \(ToneEQ.details[i])")
    }

    /// The line under the controls: what the touched control does, else how the curve relates to the base.
    private func explanation(_ text: String?) -> some View {
        Label {
            Text(text ?? String(localized: "Move the controls; changes can be heard right away."))
                .font(.app(.footnote))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: text == nil ? "info.circle" : "waveform")
        }
        .foregroundStyle(.secondary)
        .contentTransition(.opacity)
    }

    private func resetRow(_ eq: CustomEQ) -> some View {
        HStack {
            Text(eq.base.map { String(localized: "Changes relative to \(model.presetName($0)).") } ?? String(localized: "Without a factory tuning (flat)."))
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Reset to 0 dB", systemImage: "arrow.counterclockwise") {
                var copy = eq
                copy.tone = [0, 0, 0]
                copy.bands = eq.mode == .basic ? ToneEQ.bands([0, 0, 0]) : GraphicEQ.bands([])
                if copy.mode == .parametric { copy.mode = .graphic }
                model.updateCustom(copy)
            }
            .glassButton()
            .disabled(eq.bands.allSatisfy { $0.gain == 0 })
        }
    }

    // MARK: Simple

    private func simple(_ eq: CustomEQ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            EQGraph(bands: eq.bands, selected: .constant(-1), showsPoints: false) { _, _ in }
                .frame(height: 130)
                .padding(12)
                .background(AppColor.card, in: .rect(cornerRadius: 22))
                .accessibilityHidden(true)

            GraphicEQSliders(gains: eq.bands.map(\.gain)) { index, gain in
                focusedBand = index
                var copy = eq
                copy.bands[index].gain = gain
                model.updateCustom(copy)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 8)
            .background(AppColor.card, in: .rect(cornerRadius: 22))
            .zIndex(1)  // clicks next to the typing bubble end it, all over the page

            VStack(alignment: .leading, spacing: 16) {
                explanation(focusedBand.map { i in
                    let region = GraphicEQ.regions[i]
                    return "\(GraphicEQ.labels[i]) Hz · \(L(region)): \(GraphicEQ.regionDetails[region] ?? "")"
                })
                resetRow(eq)
            }
            .animation(.smooth, value: focusedBand)
            .geometryGroup()
        }
    }

    // MARK: Advanced

    private func advanced(_ eq: CustomEQ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            EQGraph(bands: eq.bands, selected: $selected) { index, band in
                var copy = eq
                copy.bands[index] = band
                model.updateCustom(copy)
            }
            .frame(height: 240)
            .padding(12)
            .background(AppColor.card, in: .rect(cornerRadius: 22))

            bandPicker(eq)
            if eq.bands.indices.contains(selected) {
                BandControls(band: eq.bands[selected]) { band in
                    var copy = eq
                    copy.bands[selected] = band
                    model.updateCustom(copy)
                }
            }
            Text("Up to \(AirohaPEQ.maxBands) bands, gain ±12 dB. The custom EQ replaces the Flycc preset and is sent again on every connection.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
        }
    }

    private func header(_ eq: CustomEQ) -> some View {
        HStack(spacing: 10) {
            TextField("Name", text: Binding(
                get: { eq.name },
                set: { model.renameCustom(id, to: String($0.prefix(SharedPreset.maxNameLength))) }))
                .font(.app(.title3, weight: .demiBold))
                .textFieldStyle(.plain)
            Spacer()
            shareButton
            if model.activeCustomID == id, model.canWrite { liveBadge }
        }
    }

    private var liveBadge: some View {
        Label("Live", systemImage: "dot.radiowaves.left.and.right")
            .font(.app(.caption, weight: .demiBold))
            .foregroundStyle(AppColor.good)
            #if os(iOS)
            .padding(.horizontal, 4)
            #else
            .help("This EQ is active on the earbuds")
            #endif
    }

    private var shareButton: some View {
        Button("Share", systemImage: "square.and.arrow.up") {
            #if os(macOS)
            MenuBarController.shared?.showShare(id, from: shareButtonFrame)
            #else
            sharing = true
            #endif
        }
        .labelStyle(.iconOnly)
        #if os(macOS)
        .buttonStyle(.borderless)
        .help("Share as an image, file or link")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { shareButtonFrame = $0 }
        #else
        .matchedTransitionSource(id: "share", in: shareSpace)
        #endif
    }

    #if os(macOS)
    /// Band selection as a segmented control, add/remove as a control group, reset as a plain button.
    private func bandPicker(_ eq: CustomEQ) -> some View {
        HStack(spacing: 8) {
            Picker("Band", selection: Binding(get: { selected }, set: { selected = $0 })) {
                ForEach(eq.bands.indices, id: \.self) { i in
                    Text("\(i + 1)").tag(i)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("Select band")

            ControlGroup {
                Button("Add band", systemImage: "plus") {
                    var c = eq
                    c.bands.append(Self.nextBand(after: eq.bands))
                    model.updateCustom(c)
                    selected = c.bands.count - 1
                }
                .help("Add band")
                .disabled(eq.bands.count >= AirohaPEQ.maxBands)
                Button("Remove band", systemImage: "minus") {
                    var c = eq
                    guard c.bands.indices.contains(selected) else { return }
                    c.bands.remove(at: selected)
                    model.updateCustom(c)
                    selected = max(0, selected - 1)
                }
                .help("Remove selected band")
                .disabled(eq.bands.count <= 1)
            }
            .labelStyle(.iconOnly)
            .fixedSize()

            Button("All to 0 dB", systemImage: "arrow.counterclockwise") {
                var c = eq
                for i in c.bands.indices { c.bands[i].gain = 0 }  // type and on/off stay
                model.updateCustom(c)
            }
            .labelStyle(.iconOnly)
            .help("Set the gain of all bands to 0 dB")
        }
    }
    #else
    /// Band chips plus add/remove, as one glass group.
    private func bandPicker(_ eq: CustomEQ) -> some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    GlassGroup(spacing: 6) {
                        HStack(spacing: 6) {
                            ForEach(eq.bands.indices, id: \.self) { i in
                                let label = Text("\(i + 1)").font(.app(.callout, weight: .demiBold))
                                    .lineLimit(1).fixedSize().frame(minWidth: 18)
                                Group {
                                    if i == selected {
                                        Button { selected = i } label: { label }
                                            .prominentButton()
                                            .tint(AppColor.accent)
                                    } else {
                                        Button { selected = i } label: { label }
                                            .glassButton()
                                    }
                                }
                                .id(i)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: selected) { _, i in withAnimation { proxy.scrollTo(i, anchor: .center) } }
            }
            GlassGroup(spacing: 6) {
                HStack(spacing: 6) {
                Button("Add band", systemImage: "plus") {
                    var c = eq
                    c.bands.append(Self.nextBand(after: eq.bands))
                    model.updateCustom(c)
                    selected = c.bands.count - 1
                }
                .disabled(eq.bands.count >= AirohaPEQ.maxBands)
                Button("Remove band", systemImage: "minus") {
                    var c = eq
                    guard c.bands.indices.contains(selected) else { return }
                    c.bands.remove(at: selected)
                    model.updateCustom(c)
                    selected = max(0, selected - 1)
                }
                .disabled(eq.bands.count <= 1)
                Button("All to 0 dB", systemImage: "arrow.counterclockwise") {
                    var c = eq
                    for i in c.bands.indices { c.bands[i].gain = 0 }  // type and on/off stay
                    model.updateCustom(c)
                }
                }
                .labelStyle(SquareIconLabelStyle())
                .glassButton()
                .buttonBorderShape(.circle)
            }
            .fixedSize()
        }
    }

    /// Icon only, in one square size: a bordered circle (iOS 18) wraps its symbol, so "minus" would get a flat,
    /// smaller circle than "plus".
    private struct SquareIconLabelStyle: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            Label { configuration.title } icon: { configuration.icon.frame(width: 20, height: 20) }
                .labelStyle(.iconOnly)
        }
    }
    #endif

    /// A new band in the widest gap between the existing ones (log scale).
    static func nextBand(after bands: [PEQBand]) -> PEQBand {
        let lo = log10(AirohaPEQ.frequencyRange.lowerBound), hi = log10(AirohaPEQ.frequencyRange.upperBound)
        let points = ([lo] + bands.map { log10($0.frequency) }.sorted() + [hi])
        var best = (gap: 0.0, mid: (lo + hi) / 2)
        for (a, b) in zip(points, points.dropFirst()) where b - a > best.gap {
            best = (b - a, (a + b) / 2)
        }
        return PEQBand(frequency: pow(10, best.mid).rounded(), gain: 0, q: 1)
    }
}

// MARK: - Graph

/// Response curve with draggable glass points (x: log frequency, y: gain).
struct EQGraph: View {
    let bands: [PEQBand]
    @Binding var selected: Int
    var showsPoints = true
    var onChange: (Int, PEQBand) -> Void
    @State private var grab: Grab?
    /// The gain of the point being dragged, for the haptics at 0 dB.
    @State private var draggedGain: Double?

    private static let fMin = AirohaPEQ.frequencyRange.lowerBound, fMax = AirohaPEQ.frequencyRange.upperBound
    private static let gMax = AirohaPEQ.gainRange.upperBound
    private static let gridFreqs: [Double] = [50, 100, 200, 500, 1000, 2000, 5000, 10000]
    private static let samples: [Double] = (0...160).map { fMin * pow(fMax / fMin, Double($0) / 160) }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let curve = ResponseCurve(values: CurveValues(response))
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in drawGrid(&ctx, size) }
                // A shape, not drawn in the canvas: SwiftUI animates it, so the curve springs to its new course.
                curve.filled().fill(AppColor.accent.opacity(0.14))
                curve.stroke(AppColor.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                if showsPoints {
                    ForEach(bands.indices, id: \.self) { i in
                        point(i, in: size)
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.2), value: response)
        // The spring is for the curve alone: when the page moves, grid and points stay on their card.
        .geometryGroup()
        .dragFeedback(draggedGain, ticks: false) { old, new in
            guard let old, let new else { return false }
            return reachesZero(old, new)
        }
        #if os(iOS)
        // A point was picked up.
        .sensoryFeedback(.selection, trigger: grab?.touch) { $1 != nil }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityLabel("EQ curve")
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The response in dB at `samples`, limited a little beyond the axis.
    private var response: [Double] {
        AirohaPEQ.responseDB(bands, at: Self.samples).map { min(max($0, -Self.gMax * 1.4), Self.gMax * 1.4) }
    }

    private func x(_ f: Double, _ w: CGFloat) -> CGFloat { CGFloat(log10(f / Self.fMin) / log10(Self.fMax / Self.fMin)) * w }
    private func y(_ g: Double, _ h: CGFloat) -> CGFloat { h / 2 - CGFloat(g / Self.gMax) * (h / 2 - 12) }
    private func freq(_ x: CGFloat, _ w: CGFloat) -> Double { Self.fMin * pow(Self.fMax / Self.fMin, Double(min(max(x / w, 0), 1))) }
    private func gain(_ y: CGFloat, _ h: CGFloat) -> Double { Double((h / 2 - y) / (h / 2 - 12)) * Self.gMax }

    private func drawGrid(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let (w, h) = (size.width, size.height)
        let grid = GraphicsContext.Shading.color(.secondary.opacity(0.18))
        for f in Self.gridFreqs {
            var p = Path()
            p.move(to: CGPoint(x: x(f, w), y: 0)); p.addLine(to: CGPoint(x: x(f, w), y: h))
            ctx.stroke(p, with: grid, lineWidth: 1)
            let label = f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))"
            ctx.draw(Text(label).font(.system(size: 9)).foregroundStyle(.secondary), at: CGPoint(x: x(f, w) + 2, y: h - 2), anchor: .bottomLeading)
        }
        for g in stride(from: -12.0, through: 12.0, by: 6) {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: y(g, h))); p.addLine(to: CGPoint(x: w, y: y(g, h)))
            ctx.stroke(p, with: g == 0 ? .color(.secondary.opacity(0.45)) : grid, lineWidth: g == 0 ? 1.2 : 1)
            if g != 0 {
                ctx.draw(Text("\(g > 0 ? "+" : "")\(Int(g))").font(.system(size: 9)).foregroundStyle(.secondary),
                         at: CGPoint(x: 2, y: y(g, h) - 1), anchor: .bottomLeading)
            }
        }

    }

    /// One drag of a point: where it was taken, and how far the finger had moved when it became a drag.
    private struct Grab {
        let index: Int
        let touch: CGPoint
        let band: PEQBand
        var from: CGSize?
    }

    private func point(_ i: Int, in size: CGSize) -> some View {
        let band = bands[i]
        let isSel = i == selected
        return Text("\(i + 1)")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(isSel ? .white : .primary)
            .frame(width: 26, height: 26)
            .appGlass(isSel ? .regular.tint(AppColor.accent).interactive() : .regular.interactive(), in: .circle)
            // A switched-off band stays where it is, faded: it adds nothing to the curve.
            .opacity(band.enabled ? 1 : 0.45)
            .position(x: x(band.frequency, size.width), y: y(band.gain, size.height))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        selected = i
                        // A new touch (also after one the scroll view took over, which never ends here).
                        if grab?.index != i || grab?.touch != v.startLocation {
                            grab = Grab(index: i, touch: v.startLocation, band: band)
                        }
                        // A tap only selects: a few points of travel until the band moves, and then it follows from
                        // where it was instead of jumping under the finger.
                        if grab?.from == nil {
                            guard hypot(v.translation.width, v.translation.height) >= 8 else { return }
                            grab?.from = v.translation
                        }
                        guard let grab, let from = grab.from else { return }
                        let f = freq(x(grab.band.frequency, size.width) + v.translation.width - from.width, size.width)
                        let g = gain(y(grab.band.gain, size.height) + v.translation.height - from.height, size.height)
                        let snappedF = f >= 1000 ? (f / 10).rounded() * 10 : f.rounded()
                        var moved = band
                        moved.frequency = snappedF
                        moved.gain = (g * 10).rounded() / 10
                        onChange(i, moved.clamped)
                        draggedGain = moved.clamped.gain
                    }
                    .onEnded { _ in grab = nil; draggedGain = nil }
            )
            .accessibilityLabel("Band \(i + 1)")
            .accessibilityValue(band.enabled ? "\(band.frequencyText), \(band.gainText)" : String(localized: "Off"))
    }
}

/// The response curve as an animatable shape over the graph's full size (x: log frequency, y: ±`AirohaPEQ.gainRange`).
private struct ResponseCurve: Shape {
    var values: CurveValues
    var closed = false

    var animatableData: CurveValues {
        get { values }
        set { values = newValue }
    }

    /// The area between the curve and 0 dB.
    func filled() -> ResponseCurve { ResponseCurve(values: values, closed: true) }

    func path(in rect: CGRect) -> Path {
        let gMax = AirohaPEQ.gainRange.upperBound
        let n = values.v.count
        guard n > 1 else { return Path() }
        func y(_ g: Double) -> CGFloat { rect.height / 2 - CGFloat(g / gMax) * (rect.height / 2 - 12) }
        var path = Path()
        for (i, g) in values.v.enumerated() {
            let pt = CGPoint(x: rect.width * CGFloat(i) / CGFloat(n - 1), y: y(g))
            i == 0 ? path.move(to: pt) : path.addLine(to: pt)
        }
        if closed {
            path.addLine(to: CGPoint(x: rect.width, y: y(0)))
            path.addLine(to: CGPoint(x: 0, y: y(0)))
            path.closeSubpath()
        }
        return path
    }
}

/// A curve as a small line, 20 Hz–20 kHz on a log axis, ±10 dB over the height. Animatable, so a changed EQ
/// morphs into its new shape.
struct MiniCurve: Shape {
    var response: [Double]
    var centered: Bool

    var animatableData: CurveValues {
        get { CurveValues(response) }
        set { response = newValue.v }
    }

    func path(in rect: CGRect) -> Path {
        guard response.count > 1 else { return Path() }
        let mean = centered ? response.reduce(0, +) / Double(response.count) : 0
        var path = Path()
        for (i, v) in response.enumerated() {
            let db = min(max(v - mean, -10), 10)
            let p = CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(response.count - 1),
                            y: rect.midY - CGFloat(db / 10) * rect.height / 2)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }
}

/// The curve's values as one vector SwiftUI can interpolate.
struct CurveValues: VectorArithmetic {
    var v: [Double]

    init(_ v: [Double]) { self.v = v }

    static var zero: CurveValues { CurveValues([]) }

    private static func combine(_ a: CurveValues, _ b: CurveValues, _ op: (Double, Double) -> Double) -> CurveValues {
        let n = max(a.v.count, b.v.count)
        return CurveValues((0..<n).map { op($0 < a.v.count ? a.v[$0] : 0, $0 < b.v.count ? b.v[$0] : 0) })
    }

    static func + (a: CurveValues, b: CurveValues) -> CurveValues { combine(a, b, +) }
    static func - (a: CurveValues, b: CurveValues) -> CurveValues { combine(a, b, -) }
    mutating func scale(by rhs: Double) { v = v.map { $0 * rhs } }
    var magnitudeSquared: Double { v.reduce(0) { $0 + $1 * $1 } }
}

// MARK: - Simple sliders

/// Ten vertical sliders, like a classic graphic EQ. Whole dB steps, haptic tick per step; a double tap on a value types
/// an exact one (0.1 dB).
struct GraphicEQSliders: View {
    let gains: [Double]
    var onChange: (Int, Double) -> Void

    /// The band whose exact gain is being typed.
    @State private var typing: Int?
    /// iPhone: the typing bubble is on its way back onto the slider.
    @State private var landing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func gain(_ i: Int) -> Double { gains.indices.contains(i) ? gains[i] : 0 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(GraphicEQ.frequencies.indices, id: \.self) { i in
                VerticalGainSlider(gain: gain(i), label: GraphicEQ.labels[i], typing: request(i),
                                   onType: {
                                       landing = false
                                       withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { typing = i }
                                   }) {
                    onChange(i, $0)
                }
                .frame(maxWidth: .infinity)
                .help("\(GraphicEQ.labels[i]) Hz · \(L(GraphicEQ.regions[i]))")
            }
        }
        #if os(macOS)
        // Drawn in the page, not as a popover: that would take the focus from the menu bar panel, which closes then.
        .overlay {
            // Any click next to the bubble ends the typing, like closing a popover. Always there and only switched
            // on: when removed, it would still catch clicks while it fades out.
            Color.clear
                .contentShape(.rect)
                .padding(-600)
                .onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) }
                .allowsHitTesting(typing != nil)
                .accessibilityHidden(true)
        }
        .overlayPreferenceValue(GainTyping.Key.self) { request in
            GeometryReader { geo in
                if let request {
                    let thumb = GainTyping.thumb(gain: request.gain, in: geo[request.slider])
                    let size = GainTyping.bubble, gap: CGFloat = 8
                    // Level with the thumb: to its right, or to its left where the card ends.
                    let right = thumb.maxX + gap + size.width <= geo.size.width
                    GainField(typing: request)
                        .padding(.horizontal, 14)
                        .frame(width: size.width, height: size.height)
                        .appGlass(.regular.interactive())
                        .position(x: right ? thumb.maxX + gap + size.width / 2 : thumb.minX - gap - size.width / 2,
                                  y: thumb.midY)
                        // Grows out of the thumb. The positioned view fills the card, so the anchor is the thumb's
                        // place in the card, not an edge of the bubble.
                        .transition(reduceMotion ? .opacity
                            : .scale(scale: 0.3, anchor: UnitPoint(x: thumb.midX / max(geo.size.width, 1),
                                                                   y: thumb.midY / max(geo.size.height, 1)))
                                .combined(with: .opacity))
                        .id(request.band)
                }
            }
        }
        #endif
    }

    private func request(_ i: Int) -> GainTyping.Request? {
        guard typing == i else { return nil }
        return .init(band: i, label: GraphicEQ.labels[i], gain: gain(i), isLanding: landing) { v in
            if v != gain(i) { onChange(i, v) }
        } land: {
            landing = true
        } done: {
            // Another band may have been opened meanwhile.
            if typing == i { withAnimation(.spring(response: 0.25, dampingFraction: 1)) { typing = nil } }
        }
    }
}

/// Typing a band's exact gain after a double tap on its slider. The slider hands its place up the view tree; the Mac
/// shows a glass bubble next to the thumb, the iPhone lets the thumb grow into one above the keyboard.
enum GainTyping {
    struct Request {
        let band: Int
        let label: String
        let gain: Double
        /// The bubble is shrinking back onto the slider, which is fully shown again underneath.
        let isLanding: Bool
        var apply: (Double) -> Void
        var land: () -> Void
        var done: () -> Void
    }

    struct Placed {
        let request: Request
        let slider: Anchor<CGRect>
        var band: Int { request.band }
        var gain: Double { request.gain }
    }

    struct Key: PreferenceKey {
        static var defaultValue: Placed? { nil }
        static func reduce(value: inout Placed?, nextValue: () -> Placed?) { value = value ?? nextValue() }
    }

    #if os(macOS)
    static let bubble = CGSize(width: 92, height: 36)
    static let thumbSize = CGSize(width: 16, height: 20)
    #else
    static let bubble = CGSize(width: 168, height: 56)
    static let thumbSize = CGSize(width: 24, height: 38)
    #endif

    /// Where the thumb sits in an upright slider's frame.
    static func thumb(gain: Double, in slider: CGRect) -> CGRect {
        let range = GraphicEQ.gainRange
        let part = (gain - range.lowerBound) / (range.upperBound - range.lowerBound)
        let y = slider.maxY - thumbSize.height / 2 - part * (slider.height - thumbSize.height)
        return CGRect(x: slider.midX - thumbSize.width / 2, y: y - thumbSize.height / 2,
                      width: thumbSize.width, height: thumbSize.height)
    }

    static func text(_ gain: Double) -> String {
        if gain == 0 { return "0" }
        let digits = gain == gain.rounded() ? 0 : 1
        return (gain > 0 ? "+" : "−") + abs(gain).formatted(.number.precision(.fractionLength(digits)))
    }

    /// Accepts comma or point and the typographic minus, whatever the region.
    static func parse(_ text: String) -> Double? {
        let plain = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "−", with: "-")
        guard let v = Double(plain), v.isFinite else { return nil }
        let range = GraphicEQ.gainRange
        return min(max((v * 10).rounded() / 10, range.lowerBound), range.upperBound)
    }
}

/// The field itself. It starts empty with the current gain as its placeholder; Return or losing the focus applies
/// what was typed (nothing or something unreadable keeps the gain), Escape on the Mac drops it.
private struct GainField: View {
    let typing: GainTyping.Placed
    /// Runs instead of `done` right away, for a view that animates its way out first.
    var onEnd: (() -> Void)?
    @State private var text = ""
    @State private var ended = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            #if os(iOS)
            unit.hidden()  // keeps the number in the middle of the bubble
            #endif
            TextField(text: $text, prompt: Text(verbatim: GainTyping.text(typing.gain))) {
                Text(verbatim: "\(typing.request.label) Hz")
            }
            .labelsHidden()
            .textFieldStyle(.plain)
            .monospacedDigit()
            .focused($focused)
            .onSubmit { end() }
            #if os(macOS)
            .multilineTextAlignment(.trailing)
            .font(.app(.body, weight: .demiBold))
            .onExitCommand { end(apply: false) }
            #else
            .multilineTextAlignment(.center)
            .font(.app(.title2, weight: .demiBold))
            .keyboardType(.numbersAndPunctuation)  // the decimal pad has no minus
            .submitLabel(.done)
            #endif
            unit
        }
        .onAppear { focused = true }
        .onChange(of: focused) { _, now in if !now { end() } }
    }

    private var unit: some View {
        Text(verbatim: "dB")
            .font(.app(.subheadline, weight: .medium))
            .foregroundStyle(.secondary)
    }

    private func end(apply: Bool = true) {
        guard !ended else { return }
        ended = true
        if apply, let v = GainTyping.parse(text) { typing.request.apply(v) }
        focused = false
        if let onEnd { onEnd() } else { typing.request.done() }
    }
}

#if os(iOS)
/// Shows the typing bubble over the whole page: the slider's thumb lifts off and grows into a glass bubble in the
/// middle above the keyboard, and shrinks back onto the slider at the new gain.
struct GainTypingHost: ViewModifier {
    func body(content: Content) -> some View {
        content.overlayPreferenceValue(GainTyping.Key.self) { typing in
            // Its height ends at the keyboard, so the bubble rides up with it.
            GeometryReader { geo in
                if let typing {
                    GainMorph(typing: typing, thumb: GainTyping.thumb(gain: typing.gain, in: geo[typing.slider]),
                              page: geo.size)
                        .id(typing.band)
                }
            }
        }
    }
}

private struct GainMorph: View {
    let typing: GainTyping.Placed
    let thumb: CGRect
    let page: CGSize
    @State private var lifted = false
    @State private var landing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Reduce Motion: the bubble fades in at its place instead of travelling.
        let open = lifted || reduceMotion
        let size = open ? GainTyping.bubble : thumb.size
        ZStack {
            // A tap next to the bubble ends the typing.
            Color.clear
                .contentShape(.rect)
                .onTapGesture {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .allowsHitTesting(!landing)
                .accessibilityHidden(true)
            GainField(typing: typing, onEnd: land)
                .padding(.horizontal, 22)
                .frame(width: GainTyping.bubble.width, height: GainTyping.bubble.height)
                .opacity(lifted ? 1 : 0)
                .frame(width: size.width, height: size.height)
                .clipShape(.capsule)
                // Looks like the thumb at first, then turns into clear glass.
                .background(.white.opacity(open ? 0 : 1), in: .capsule)
                .appGlass(.regular.interactive())
                .opacity(reduceMotion && !lifted ? 0 : 1)
                .position(x: open ? page.width / 2 : thumb.midX,
                          y: open ? page.height - size.height / 2 - 12 : thumb.midY)
        }
        // The slider's own thumb already sits underneath when the bubble goes, so nothing blinks.
        .transition(.asymmetric(insertion: .identity, removal: .opacity))
        .onAppear { withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { lifted = true } }
    }

    private func land() {
        landing = true
        withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) {
            lifted = false
            typing.request.land()
        } completion: {
            typing.request.done()
        }
    }
}
#endif

/// The native (Liquid Glass) slider turned upright: fill from the 0 dB neutral point, ticks every 3 dB.
struct VerticalGainSlider: View {
    let gain: Double
    let label: String
    /// Set while this band's exact gain is being typed.
    var typing: GainTyping.Request?
    /// Double tap on the slider or its value.
    var onType: () -> Void
    var onChange: (Double) -> Void

    private static let length: CGFloat = 200

    #if os(iOS)
    /// One per whole dB, plus the current gain when it was typed with a decimal: iOS snaps to the nearest tick as soon
    /// as the thumb is touched.
    private var ticks: [Double] {
        let whole = stride(from: -12.0, through: 12, by: 1).map { $0 }
        return gain == gain.rounded() ? whole : (whole + [gain]).sorted()
    }
    #endif

    var body: some View {
        VStack(spacing: 8) {
            Text(GainTyping.text(gain))
                .font(.app(.caption, weight: .demiBold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(gain == 0 ? .secondary : .primary)
                .contentTransition(.numericText(value: gain))
                .animation(.snappy, value: gain)
                .frame(maxWidth: .infinity, minHeight: 24)
                .contentShape(.rect)
                .onTapGesture(count: 2) { onType() }
                .accessibilityAction(named: Text("Type Exact Value")) { onType() }
                #if os(macOS)
                .help(String(localized: "Double-click to type an exact value"))
                #endif
            #if os(macOS)
            // AppKit's own vertical slider: a rotated SwiftUI slider gets its mouse input in the wrong axis.
            MacVerticalSlider(value: gain, range: GraphicEQ.gainRange, onDoubleClick: onType, onChange: onChange)
                .frame(width: 32, height: Self.length)
                .anchorPreference(key: GainTyping.Key.self, value: .bounds) { a in typing.map { .init(request: $0, slider: a) } }
            #else
            // iOS snaps to the ticks: one per dB gives whole-dB steps.
            DBSlider(
                value: Binding(get: { gain }, set: { v in
                    // Touching the thumb without moving it keeps a typed value such as −3.9.
                    let g = abs(v - gain) < 0.05 ? gain : v.rounded()
                    if g != gain { onChange(g) }
                }),
                range: GraphicEQ.gainRange,
                ticks: ticks
            ) {
                Text("\(label) Hz")
            }
            .labelsHidden()
            .tint(AppColor.accent)
            .frame(width: Self.length)
            .rotationEffect(.degrees(-90))
            .frame(width: 32, height: Self.length)
            .contentShape(.rect)
            .simultaneousGesture(TapGesture(count: 2).onEnded { onType() })
            .opacity(typing == nil || typing?.isLanding == true ? 1 : 0.3)  // its thumb is away, above the keyboard
            .anchorPreference(key: GainTyping.Key.self, value: .bounds) { a in typing.map { .init(request: $0, slider: a) } }
            #endif
            Text(label)
                .font(.app(.caption2, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .dragFeedback(gain, mark: reachesZero)
    }
}

#if os(macOS)
/// Native vertical NSSlider in whole dB steps, with tick marks every 6 dB.
struct MacVerticalSlider: NSViewRepresentable {
    let value: Double
    let range: ClosedRange<Double>
    var onDoubleClick: () -> Void
    var onChange: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(value: value, onChange: onChange) }

    /// The first click of a double click already moves the thumb; the second one puts it back.
    final class Slider: NSSlider {
        var onDoubleClick: (_ before: Double) -> Void = { _ in }
        var isSettling = false
        private var before = 0.0

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { return }
            before = doubleValue
            super.mouseDown(with: event)
        }

        override func mouseUp(with event: NSEvent) {
            super.mouseUp(with: event)
            if event.clickCount == 2 { onDoubleClick(before) }
        }
    }

    func makeNSView(context: Context) -> Slider {
        let slider = Slider(value: value, minValue: range.lowerBound, maxValue: range.upperBound,
                              target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        slider.isVertical = true
        slider.isContinuous = true
        slider.numberOfTickMarks = Int((range.upperBound - range.lowerBound) / 6) + 1
        slider.tickMarkPosition = .trailing
        slider.trackFillColor = NSColor(AppColor.accent)
        return slider
    }

    func updateNSView(_ slider: Slider, context: Context) {
        let coordinator = context.coordinator
        slider.onDoubleClick = { [weak slider] before in
            coordinator.set(before)
            onDoubleClick()
            // AppKit still glides the thumb to the first click and would overwrite the value; put it back after that.
            slider?.isSettling = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.3))
                slider?.isSettling = false
                slider?.animator().doubleValue = coordinator.value
            }
        }
        context.coordinator.onChange = onChange
        context.coordinator.value = value
        if !slider.isSettling, slider.doubleValue.rounded() != value { slider.doubleValue = value }
    }

    final class Coordinator: NSObject {
        var value: Double
        var onChange: (Double) -> Void
        init(value: Double, onChange: @escaping (Double) -> Void) { (self.value, self.onChange) = (value, onChange) }

        @objc func changed(_ slider: NSSlider) {
            // A click on the thumb without moving it keeps a typed value such as −3.9.
            guard abs(slider.doubleValue - value) >= 0.05 else { return }
            set(slider.doubleValue.rounded())
        }

        func set(_ g: Double) {
            guard g != value else { return }
            value = g
            onChange(g)
        }
    }
}
#endif

// MARK: - Band controls

/// Native sliders for the selected band; frequency and Q on a log scale.
struct BandControls: View {
    let band: PEQBand
    var onChange: (PEQBand) -> Void
    @State private var sliding = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                // Shelves are drawn and fitted into peaking bands before sending: the buds only play peaking bands.
                Picker("Filter", selection: Binding(get: { band.kind }, set: { k in update { $0.kind = k } })) {
                    Text("Peak").tag(PEQBand.Kind.peaking)
                    Text("Low Shelf").tag(PEQBand.Kind.lowShelf)
                    Text("High Shelf").tag(PEQBand.Kind.highShelf)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help(String(localized: "Peak lifts or cuts around the frequency; a shelf lifts or cuts everything below (low) or above (high) it."))
                Toggle("On", isOn: Binding(get: { band.enabled }, set: { on in update { $0.enabled = on } }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .help(String(localized: "Switch the band off to hear the EQ without it."))
                    .accessibilityLabel("Band on")
            }
            row(String(localized: "Frequency"), band.frequencyText,
                field: NumberField(value: band.frequency, unit: "Hz", fraction: 0,
                                   step: { f, up in up ? f * pow(2, 1.0 / 6) : f / pow(2, 1.0 / 6) },
                                   help: String(localized: "Centre frequency, 20 Hz to 20 kHz. Arrows: 1/6 octave")) { v in
                                       update { $0.frequency = v.rounded() } }) {
                Slider(value: Binding(
                    get: { log10(band.frequency) },
                    set: { v in
                        let f = pow(10, v)
                        update { $0.frequency = f >= 1000 ? (f / 10).rounded() * 10 : f.rounded() }
                    }),
                    in: log10(AirohaPEQ.frequencyRange.lowerBound)...log10(AirohaPEQ.frequencyRange.upperBound))
            }
            row(String(localized: "Gain"), band.gainText,
                field: NumberField(value: band.gain, unit: "dB", fraction: 1,
                                   step: { g, up in ((g + (up ? 0.5 : -0.5)) * 2).rounded() / 2 },
                                   help: String(localized: "Gain, ±12 dB. Arrows: 0.5 dB")) { v in
                                       update { $0.gain = (v * 10).rounded() / 10 } }) {
                // No ticks: iOS would snap to them, and the gain goes in 0.1 dB steps here.
                DBSlider(value: Binding(get: { band.gain }, set: { v in update { $0.gain = (v * 10).rounded() / 10 } }),
                         range: AirohaPEQ.gainRange, onDrag: { sliding = $0 }) {
                    Text("Gain")
                }
                .labelsHidden()
                // Not for the curve's points, which change the same gain and have their own.
                .dragFeedback(sliding ? band.gain : nil, ticks: false) { old, new in
                    guard let old, let new else { return false }
                    return reachesZero(old, new)
                }
            }
            row(String(localized: "Q"), band.qText,
                field: NumberField(value: band.q, unit: "Q", fraction: 2,
                                   step: { q, up in ((q + (up ? 0.1 : -0.1)) * 100).rounded() / 100 },
                                   help: String(localized: "Q: higher is narrower. Arrows: 0.1")) { v in
                                       update { $0.q = (v * 100).rounded() / 100 } }) {
                Slider(value: Binding(
                    get: { log10(band.q) },
                    set: { v in update { $0.q = (pow(10, v) * 100).rounded() / 100 } }),
                    in: log10(AirohaPEQ.qRange.lowerBound)...log10(AirohaPEQ.qRange.upperBound))
            }
        }
        .padding(14)
        .background(AppColor.card, in: .rect(cornerRadius: 20))
    }

    private func update(_ change: (inout PEQBand) -> Void) {
        var b = band
        change(&b)
        onChange(b.clamped)
    }

    private func row<S: View>(_ title: String, _ value: String, field: NumberField,
                              @ViewBuilder slider: () -> S) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.app(.subheadline, weight: .demiBold))
                Spacer()
                #if os(macOS)
                field
                #else
                Text(value).font(.app(.subheadline, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                #endif
            }
            slider()
        }
    }
}

/// macOS: a number field with unit and stepper arrows, for typing exact values.
/// The value is committed on Return or when the field loses focus; out-of-range values are clamped by the band.
struct NumberField: View {
    let value: Double
    let unit: String
    let fraction: Int
    let step: (Double, Bool) -> Double
    let help: String
    let onCommit: (Double) -> Void

    var body: some View {
        HStack(spacing: 4) {
            TextField(unit, value: Binding(get: { value }, set: { onCommit($0) }),
                      format: .number.precision(.fractionLength(fraction)).grouping(.never))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 72)
            Text(unit)
                .font(.app(.subheadline))
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .leading)
            Stepper(unit, onIncrement: { onCommit(step(value, true)) },
                    onDecrement: { onCommit(step(value, false)) })
                .labelsHidden()
        }
        .help(help)
    }
}
