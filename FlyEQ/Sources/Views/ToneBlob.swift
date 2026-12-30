import SwiftUI

/// Basic mode as one control: three rails (bass, mids, treble), each with three dots for −6, 0 and +6 dB,
/// and a clear Liquid Glass blob that reaches out along each rail to its value.
/// Dragging moves only the rail you grabbed; the other two stay where they are. The rail being edited
/// lights up. The blob is a metaball shape (a centre ball plus one ball per rail, melted together).
struct ToneBlob: View {
    /// Gains in dB for bass, mids, treble.
    let tone: [Double]
    /// Rail labels (the three controls).
    var names: [String] = ToneEQ.names
    /// Called with all three gains whenever the dragged rail crosses a whole-dB step.
    let onChange: ([Double]) -> Void
    /// The rail last grabbed (for the explanation below the control).
    var onFocus: (Int?) -> Void = { _ in }

    /// Rail directions (screen angles): bass lower left, mids top, treble lower right.
    static let angles: [Double] = [150, 270, 30].map { $0 * .pi / 180 }
    private static let units = angles.map { CGVector(dx: cos($0), dy: sin($0)) }
    private static let maxGain = ToneEQ.range.upperBound

    /// The rail being dragged and its live, unrounded gain.
    @State private var drag: (index: Int, gain: Double)?
    /// How much the drop magnifies the rails beneath it.
    private static let magnification: CGFloat = 1.22
    private static let rimWidth: CGFloat = 28
    /// The glow under the drop on a plain page: the default aura's colours (also the gallery tiles' glow).
    static let glowColors: [Color] = [
        Color(red: 0.35, green: 0.80, blue: 1.0), Color(red: 0.36, green: 0.52, blue: 1.0),
        Color(red: 0.70, green: 0.48, blue: 1.0), Color(red: 1.0, green: 0.55, blue: 0.85),
        Color(red: 0.35, green: 0.80, blue: 1.0),
    ]
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.auraActive) private var auraActive
    #else
    @AppStorage(AppStyle.styleKey) private var style: AppStyle = .standard
    private var auraActive: Bool { style == .aura }
    #endif

    var body: some View {
        GeometryReader { geo in
            // The rails form a Y: full length up, half the length down. Fit that, not a circle.
            let m = Metrics(railEnd: min((geo.size.width - 90) / (2 * cos(.pi / 6)), (geo.size.height - 70) / 1.6))
            let center = CGPoint(x: geo.size.width / 2, y: (geo.size.height - 1.6 * m.railEnd) / 2 + m.railEnd + 4)
            let reach = (0..<3).map { i -> CGFloat in
                m.reach(for: drag?.index == i ? drag!.gain : gain(i))
            }
            let shape = MetaBlob(reach: reach, angles: Self.angles, core: m.core, lobe: m.lobe, center: center)
            let anchor = UnitPoint(x: center.x / max(geo.size.width, 1), y: center.y / max(geo.size.height, 1))
            ZStack {
                // Clear glass needs light to bend: a soft colour glow under the drop. On the aura the drop sits on a
                // plain light or dark pane (below), so the glow looks the same with or without the aura.
                shape
                    .fill(AngularGradient(colors: Self.glowColors, center: anchor))
                    .scaleEffect(1.08, anchor: anchor)
                    .blur(radius: 22)
                    .opacity(scheme == .dark ? 0.3 : 0.45)
                    .allowsHitTesting(false)
                // The drop is a lens: outside it the pad as is, inside it magnified around the centre, so the rails
                // bend at the rim like through thick glass.
                pad(m, center: center)
                    .mask {
                        Rectangle().overlay { shape.fill(.black).blendMode(.destinationOut) }.compositingGroup()
                    }
                pad(m, center: center)
                    .scaleEffect(Self.magnification, anchor: anchor)
                    .mask { shape }
                    .allowsHitTesting(false)

                // Liquid Glass over the drop, fading out towards the middle: the rim bends and lights like thick
                // glass, the inside stays clear instead of taking the glass's milky veil.
                shape
                    .fill(.clear)
                    .appGlass(.clear, in: shape)
                    .mask { shape.stroke(lineWidth: Self.rimWidth).blur(radius: Self.rimWidth / 3) }
                    .allowsHitTesting(false)
                // Blue light from the grabbed rail's value, only inside the glass.
                if let drag {
                    let u = Self.units[drag.index]
                    let r = m.position(for: drag.gain)
                    let glow = UnitPoint(x: (center.x + u.dx * r) / max(geo.size.width, 1),
                                         y: (center.y + u.dy * r) / max(geo.size.height, 1))
                    shape
                        .fill(RadialGradient(colors: [AppColor.accent.opacity(scheme == .dark ? 0.5 : 0.4), AppColor.accent.opacity(0)],
                                             center: glow, startRadius: 0, endRadius: m.railEnd * 0.8))
                        // Adding light only shows on a dark backdrop; on a light one the blue is laid on instead.
                        .blendMode(scheme == .dark ? .plusLighter : .normal)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            // Only a band around the rails takes touches, so a swipe beside the blob (going back, closing a
            // sheet) is left to the system instead of moving the nearest rail.
            .contentShape(RailsHitArea(center: center, length: m.railEnd + 24, width: 64, units: Self.units))
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { value in
                        let index = drag?.index ?? nearestRail(to: value.startLocation, center: center)
                        let along = (value.location.x - center.x) * Self.units[index].dx
                            + (value.location.y - center.y) * Self.units[index].dy
                        let g = min(max(m.gain(at: along), -Self.maxGain - 0.6), Self.maxGain + 0.6)
                        if drag == nil { onFocus(index) }
                        // The drop trails the finger on a loose spring, so it sways while dragged and wobbles
                        // into place; the rails and dots (drawn in a canvas) follow the finger directly.
                        withAnimation(reduceMotion ? nil : .interactiveSpring(response: 0.42, dampingFraction: 0.38)) {
                            drag = (index, g)
                        }
                        let stepped = min(max(g.rounded(), -Self.maxGain), Self.maxGain)
                        if stepped != gain(index) {
                            var gains = (0..<3).map(gain)
                            gains[index] = stepped
                            onChange(gains)
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.spring(duration: 0.7, bounce: 0.6)) { drag = nil }
                    }
            )
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    withAnimation(.spring(duration: 0.5, bounce: 0.4)) { onChange([0, 0, 0]) }
                }
            )
            .animation(.spring(duration: 0.45, bounce: 0.35), value: tone)
            .animation(.smooth(duration: 0.2), value: drag?.index)
            .dragFeedback((0..<3).map(gain)) { old, new in zip(old, new).contains { reachesZero($0, $1) } }
        }
        .aspectRatio(1.25, contentMode: .fit)
        // Room between the pane's edge and the labels.
        .padding(.horizontal, auraActive ? 18 : 0)
        .padding(.vertical, auraActive ? 14 : 0)
        .background {
            if auraActive {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(AuraBlobs.base(scheme).opacity(scheme == .dark ? 0.85 : 0.9))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Tone"))
        .accessibilityValue(Text((0..<3).map { "\(names[$0]) \(Int(gain($0))) dB" }.joined(separator: ", ")))
        .accessibilityHint(Text("Drag along an axis, double-tap to reset."))
        .accessibilityActions {
            ForEach(0..<3, id: \.self) { i in
                Button("More \(names[i])") { set(i, gain(i) + 1) }
                Button("Less \(names[i])") { set(i, gain(i) - 1) }
            }
        }
    }

    // MARK: Pad

    /// Three rails meeting in the centre as one outlined channel, a dot per dB (the ends ±6 dB in colour,
/// so the glass has something to refract), and labels.
    private func pad(_ m: Metrics, center c: CGPoint) -> some View {
        let active = drag?.index
        return ZStack {
            Canvas { context, _ in
                func rail(_ u: CGVector) -> Path {
                    var line = Path()
                    line.move(to: c)
                    line.addLine(to: CGPoint(x: c.x + u.dx * m.railEnd, y: c.y + u.dy * m.railEnd))
                    return line.strokedPath(StrokeStyle(lineWidth: 16, lineCap: .round))
                }
                let channel = Self.units.dropFirst().reduce(rail(Self.units[0])) { $0.union(rail($1)) }
                context.fill(channel, with: .style(.secondary.opacity(0.05)))
                context.stroke(channel, with: .style(.secondary.opacity(0.35)), lineWidth: 1)

                for (i, u) in Self.units.enumerated() {
                    let lit = i == active
                    if lit {
                        context.fill(rail(u), with: .style(AppColor.accent.opacity(0.22)))
                        context.stroke(rail(u), with: .style(AppColor.accent.opacity(0.8)), lineWidth: 1)
                    }
                    for db in -6...6 {
                        let r = m.position(for: Double(db))
                        let p = CGPoint(x: c.x + u.dx * r, y: c.y + u.dy * r)
                        let end = abs(db) == 6
                        let d: CGFloat = end ? 6 : db == 0 ? 4.5 : 2.5
                        let style: AnyShapeStyle = end || lit
                            ? AnyShapeStyle(AppColor.accent.opacity(end ? 1 : 0.8))
                            : AnyShapeStyle(.secondary.opacity(db == 0 ? 0.9 : 0.5))
                        context.fill(Path(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)), with: .style(style))
                    }
                }
            }

            ForEach(0..<3, id: \.self) { i in
                let g = gain(i)
                VStack(spacing: 0) {
                    Text(names[i].uppercased())
                        .font(.app(.caption2, weight: .demiBold))
                        .tracking(1.2)
                        .foregroundStyle(i == active ? AnyShapeStyle(AppColor.accent) : AnyShapeStyle(.secondary))
                    Text(g == 0 ? "0 dB" : String(format: "%+.0f dB", g))
                        .font(.app(.caption2))
                        .monospacedDigit()
                        .foregroundStyle(g == 0 ? .tertiary : .primary)
                        .contentTransition(.numericText(value: g))
                }
                .fixedSize()
                .position(x: c.x + Self.units[i].dx * (m.railEnd + (i == 1 ? 26 : 44)), y: c.y + Self.units[i].dy * (m.railEnd + (i == 1 ? 26 : 44)))
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Helpers

    private func gain(_ i: Int) -> Double { tone.indices.contains(i) ? tone[i].rounded() : 0 }

    private func set(_ i: Int, _ g: Double) {
        var gains = (0..<3).map(gain)
        gains[i] = min(max(g, -Self.maxGain), Self.maxGain)
        onChange(gains)
    }

    private func nearestRail(to p: CGPoint, center c: CGPoint) -> Int {
        let a = atan2(p.y - c.y, p.x - c.x)
        func distance(_ i: Int) -> Double {
            var d = (a - Self.angles[i]).truncatingRemainder(dividingBy: 2 * .pi)
            if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
            return abs(d)
        }
        return (0..<3).min { distance($0) < distance($1) } ?? 0
    }

    /// Radii on the pad, from its size (room left past the rail ends for the labels).
    struct Metrics {
        let railEnd, minus, zero, plus, core, lobe: CGFloat

        init(railEnd: CGFloat) {
            self.railEnd = railEnd
            minus = railEnd * 0.16
            zero = railEnd * 0.52
            plus = railEnd - 9
            // Same proportions as the first blob (balls 0.3 of the rail).
            core = railEnd * 0.3
            lobe = railEnd * 0.3
        }

        /// How far the blob reaches along a rail for a gain: just past that gain's position on the rail,
        /// so the dot stays visible under the glass edge.
        func reach(for gain: Double) -> CGFloat { position(for: gain) + 14 }

        func position(for gain: Double) -> CGFloat {
            gain >= 0 ? zero + CGFloat(gain / ToneEQ.range.upperBound) * (plus - zero)
                      : zero + CGFloat(gain / ToneEQ.range.upperBound) * (zero - minus)
        }

        func gain(at along: CGFloat) -> Double {
            let g = along >= zero ? (along - zero) / (plus - zero) : (along - zero) / (zero - minus)
            return Double(g) * ToneEQ.range.upperBound
        }
    }
}

/// Metaball outline: a ball in the centre plus one ball per rail, placed so the outline reaches `reach[i]`
/// along rail i. Their fields add up (Σ r²/d²), and the outline is where the sum is 1, which melts the balls
/// into one soft drop. Traced in polar form from the centre (the shape is star-shaped around it).
struct MetaBlob: Shape {
    var reach: [CGFloat]
    let angles: [Double]
    let core: CGFloat
    let lobe: CGFloat
    let center: CGPoint
    /// How much the edges between rails bend in (fraction of the radius).
    var sag: CGFloat = 0.28

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(reach[0], AnimatablePair(reach[1], reach[2])) }
        set { reach = [newValue.first, newValue.second.first, newValue.second.second] }
    }

    func path(in rect: CGRect) -> Path {
        let c = center
        // Ball centres along each rail. The summed field pushes the outline a bit past a single ball's
        // edge, so pull each ball in by its lobe radius and a little more.
        let balls: [(CGPoint, CGFloat)] = [(CGPoint.zero, core)] + zip(angles, reach).map { a, r in
            let d = max(0, r - lobe * 1.18)
            return (CGPoint(x: cos(a) * d, y: sin(a) * d), lobe)
        }
        func field(_ p: CGPoint) -> CGFloat {
            balls.reduce(0) { sum, ball in
                let dx = p.x - ball.0.x, dy = p.y - ball.0.y
                return sum + ball.1 * ball.1 / max(dx * dx + dy * dy, 0.01)
            }
        }
        let limit = max(rect.width, rect.height)
        var path = Path()
        let steps = 160
        for s in 0..<steps {
            let t = Double(s) / Double(steps) * 2 * .pi
            let dir = CGPoint(x: cos(t), y: sin(t))
            // Walk in from the edge to the first point inside, then bisect.
            var outer = limit, inner = limit
            while inner > 1, field(CGPoint(x: dir.x * inner, y: dir.y * inner)) < 1 { outer = inner; inner -= 6 }
            for _ in 0..<12 {
                let mid = (inner + outer) / 2
                if field(CGPoint(x: dir.x * mid, y: dir.y * mid)) >= 1 { inner = mid } else { outer = mid }
            }
            // Edges between two rails bend in towards the centre (0 at a rail, `sag` midway).
            let between = angles.map { abs(remainder(t - $0, 2 * .pi)) }.min() ?? 0
            let r = (inner + outer) / 2 * (1 - sag * pow(sin(between * 1.5), 2))
            let p = CGPoint(x: c.x + dir.x * r, y: c.y + dir.y * r)
            s == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        return path
    }
}

/// The rails as thick capsules from the centre outward: the blob's touch area.
private struct RailsHitArea: Shape {
    let center: CGPoint
    let length, width: CGFloat
    let units: [CGVector]

    func path(in rect: CGRect) -> Path {
        var path = Path(ellipseIn: CGRect(x: center.x - width, y: center.y - width, width: width * 2, height: width * 2))
        for u in units {
            let capsule = Path(roundedRect: CGRect(x: 0, y: -width / 2, width: length, height: width), cornerRadius: width / 2)
            path.addPath(capsule, transform: CGAffineTransform(a: u.dx, b: u.dy, c: -u.dy, d: u.dx, tx: center.x, ty: center.y))
        }
        return path
    }
}
