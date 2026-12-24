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
                            basePicker(eq)
                            modePicker(eq)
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
            }
            #if os(iOS)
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
            .sheet(isPresented: $describing) { DescribeEQView(id: id) }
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
            // Known earbuds that connect meanwhile are offered, not switched to under the editor.
            .onDisappear {
                model.isEditing = false
                model.discardUntouchedDraft(id)
            }
            .confirmationDialog(pendingMode.map { String(localized: "Switch to \($0.title)?") } ?? "",
                                isPresented: Binding(get: { pendingMode != nil }, set: { if !$0 { pendingMode = nil } }),
                                titleVisibility: .visible) {
                Button("Switch") {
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
        return Button {
            #if os(macOS)
            // Own window on the Mac — a sheet here would dim the menu bubble behind it grey.
            MenuBarController.shared?.showDescribe(id)
            #else
            describing = true
            #endif
        } label: {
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
                .transaction { $0.animation = nil }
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
            .sensoryFeedback(.selection, trigger: gain)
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
        .transaction { $0.animation = nil }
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

            explanation(focusedBand.map { i in
                let region = GraphicEQ.regions[i]
                return "\(GraphicEQ.labels[i]) Hz · \(L(region)): \(GraphicEQ.regionDetails[region] ?? "")"
            })
            resetRow(eq)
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
                set: { var c = eq; c.name = $0; model.updateCustom(c) }))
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
                c.bands = c.bands.map { PEQBand(frequency: $0.frequency, gain: 0, q: $0.q) }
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
                    c.bands.remove(at: selected)
                    model.updateCustom(c)
                    selected = max(0, selected - 1)
                }
                .disabled(eq.bands.count <= 1)
                Button("All to 0 dB", systemImage: "arrow.counterclockwise") {
                    var c = eq
                    c.bands = c.bands.map { PEQBand(frequency: $0.frequency, gain: 0, q: $0.q) }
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
                        let f = freq(v.location.x, size.width)
                        let g = gain(v.location.y, size.height)
                        let snappedF = f >= 1000 ? (f / 10).rounded() * 10 : f.rounded()
                        var moved = band
                        moved.frequency = snappedF
                        moved.gain = (g * 10).rounded() / 10
                        onChange(i, moved.clamped)
                    }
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

/// Ten vertical sliders, like a classic graphic EQ. Whole dB steps, haptic tick per step.
struct GraphicEQSliders: View {
    let gains: [Double]
    var onChange: (Int, Double) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(GraphicEQ.frequencies.indices, id: \.self) { i in
                VerticalGainSlider(gain: gains.indices.contains(i) ? gains[i] : 0,
                                   label: GraphicEQ.labels[i]) { onChange(i, $0) }
                    .frame(maxWidth: .infinity)
                    .help("\(GraphicEQ.labels[i]) Hz · \(L(GraphicEQ.regions[i]))")
            }
        }
    }
}

/// The native (Liquid Glass) slider turned upright: fill from the 0 dB neutral point, ticks every 3 dB.
struct VerticalGainSlider: View {
    let gain: Double
    let label: String
    var onChange: (Double) -> Void

    private static let length: CGFloat = 200

    var body: some View {
        VStack(spacing: 8) {
            Text(gain == 0 ? "0" : "\(gain > 0 ? "+" : "−")\(Int(abs(gain)))")
                .font(.app(.caption, weight: .demiBold))
                .monospacedDigit()
                .foregroundStyle(gain == 0 ? .secondary : .primary)
                .contentTransition(.numericText(value: gain))
                .animation(.snappy, value: gain)
            #if os(macOS)
            // AppKit's own vertical slider: a rotated SwiftUI slider gets its mouse input in the wrong axis.
            MacVerticalSlider(value: gain, range: GraphicEQ.gainRange, onChange: onChange)
                .frame(width: 32, height: Self.length)
            #else
            // iOS snaps to the ticks: one per dB gives whole-dB steps.
            DBSlider(
                value: Binding(get: { gain }, set: { v in
                    let g = v.rounded()
                    if g != gain { onChange(g) }
                }),
                range: GraphicEQ.gainRange,
                ticks: stride(from: -12.0, through: 12, by: 1).map { $0 }
            ) {
                Text("\(label) Hz")
            }
            .labelsHidden()
            .tint(AppColor.accent)
            .frame(width: Self.length)
            .rotationEffect(.degrees(-90))
            .frame(width: 32, height: Self.length)
            #endif
            Text(label)
                .font(.app(.caption2, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .sensoryFeedback(.selection, trigger: gain)
    }
}

#if os(macOS)
/// Native vertical NSSlider in whole dB steps, with tick marks every 6 dB.
struct MacVerticalSlider: NSViewRepresentable {
    let value: Double
    let range: ClosedRange<Double>
    var onChange: (Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(value: value, onChange: onChange) }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound,
                              target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        slider.isVertical = true
        slider.isContinuous = true
        slider.numberOfTickMarks = Int((range.upperBound - range.lowerBound) / 6) + 1
        slider.tickMarkPosition = .trailing
        slider.trackFillColor = NSColor(AppColor.accent)
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.value = value
        if slider.doubleValue.rounded() != value { slider.doubleValue = value }
    }

    final class Coordinator: NSObject {
        var value: Double
        var onChange: (Double) -> Void
        init(value: Double, onChange: @escaping (Double) -> Void) { (self.value, self.onChange) = (value, onChange) }

        @objc func changed(_ slider: NSSlider) {
            let g = slider.doubleValue.rounded()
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
                         range: AirohaPEQ.gainRange) {
                    Text("Gain")
                }
                .labelsHidden()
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
