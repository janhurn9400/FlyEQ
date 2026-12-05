import SwiftUI

/// Basic mode as one control: three rails (bass, mids, treble), each with three dots for −6, 0 and +6 dB,
/// and a clear Liquid Glass blob that reaches out along each rail to its value.
/// Dragging moves only the rail you grabbed; the other two stay where they are. The rail being edited
/// lights up. The blob is one smooth drop through the three values (see `DropBlob`).
struct ToneBlob: View {
    /// Gains in dB for bass, mids, treble.
    let tone: [Double]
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

    var body: some View {
        GeometryReader { geo in
            // The rails form a Y: full length up, half the length down. Fit that, not a circle.
            let m = Metrics(railEnd: min((geo.size.width - 90) / (2 * cos(.pi / 6)), (geo.size.height - 70) / 1.75))
            let center = CGPoint(x: geo.size.width / 2, y: (geo.size.height - 1.75 * m.railEnd) / 2 + m.railEnd + 4)
            let reach = (0..<3).map { i -> CGFloat in
                m.reach(for: drag?.index == i ? drag!.gain : gain(i))
            }
            ZStack {
                pad(m, center: center)

                TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                    let shape = DropBlob(reach: reach, angles: Self.angles, center: center,
                                         time: context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
                    shape
                        .fill(.clear)
                        .glassEffect(.clear.tint(drag == nil ? .clear : AppColor.accent.opacity(0.12)).interactive(), in: shape)
                }
                .allowsHitTesting(false)
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { value in
                        let index = drag?.index ?? nearestRail(to: value.startLocation, center: center)
                        let along = (value.location.x - center.x) * Self.units[index].dx
                            + (value.location.y - center.y) * Self.units[index].dy
                        let g = min(max(m.gain(at: along), -Self.maxGain - 0.6), Self.maxGain + 0.6)
                        if drag == nil { onFocus(index) }
                        drag = (index, g)
                        let stepped = min(max(g.rounded(), -Self.maxGain), Self.maxGain)
                        if stepped != gain(index) {
                            var gains = (0..<3).map(gain)
                            gains[index] = stepped
                            onChange(gains)
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.spring(duration: 0.55, bounce: 0.45)) { drag = nil }
                    }
            )
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    withAnimation(.spring(duration: 0.5, bounce: 0.4)) { onChange([0, 0, 0]) }
                }
            )
            .animation(.spring(duration: 0.45, bounce: 0.35), value: tone)
            .animation(.smooth(duration: 0.2), value: drag?.index)
            .sensoryFeedback(.selection, trigger: tone)
        }
        .aspectRatio(1.25, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Klang"))
        .accessibilityValue(Text((0..<3).map { "\(ToneEQ.names[$0]) \(Int(gain($0))) dB" }.joined(separator: ", ")))
        .accessibilityHint(Text("Eine Achse entlang ziehen, doppelt tippen zum Zurücksetzen."))
        .accessibilityActions {
            ForEach(0..<3, id: \.self) { i in
                Button("Mehr \(ToneEQ.names[i])") { set(i, gain(i) + 1) }
                Button("Weniger \(ToneEQ.names[i])") { set(i, gain(i) - 1) }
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
                    Text(ToneEQ.names[i].uppercased())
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
                .position(x: c.x + Self.units[i].dx * (m.railEnd + 26), y: c.y + Self.units[i].dy * (m.railEnd + 26))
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
        let railEnd, minus, zero, plus: CGFloat

        init(railEnd: CGFloat) {
            self.railEnd = railEnd
            minus = railEnd * 0.16
            zero = railEnd * 0.52
            plus = railEnd - 9
        }

        /// How far the blob reaches along a rail for a gain: just past that gain's position on the rail,
        /// so the dot stays visible under the glass edge.
        func reach(for gain: Double) -> CGFloat { position(for: gain) + 10 }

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

/// The blob outline, traced like the reference drops: one smooth closed curve, not lobes along the rails.
/// The radius eases smoothly from rail to rail (a round drop when all three are equal, leaning towards the
/// rails that are up, never past them); small 3rd–5th harmonics make it a bit squarish and
/// uneven like a real drop, and their phases drift slowly so it looks liquid.
struct DropBlob: Shape {
    var reach: [CGFloat]
    let angles: [Double]
    let center: CGPoint
    /// Slowly increasing time (seconds) for the drift.
    var time: Double

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(reach[0], AnimatablePair(reach[1], reach[2])) }
        set { reach = [newValue.first, newValue.second.first, newValue.second.second] }
    }

    func path(in rect: CGRect) -> Path {
        // Rails sorted by angle; between two neighbours the radius eases from one value to the other
        // (cosine ease, flat at each rail), so the drop never reaches further than the rails it lies between.
        let order = angles.indices.sorted { wrapped(angles[$0]) < wrapped(angles[$1]) }
        func base(_ t: Double) -> Double {
            for k in 0..<3 {
                let i = order[k], j = order[(k + 1) % 3]
                var span = wrapped(angles[j]) - wrapped(angles[i])
                if span <= 0 { span += 2 * .pi }
                var d = wrapped(t) - wrapped(angles[i])
                if d < 0 { d += 2 * .pi }
                if d <= span {
                    let e = (1 - cos(.pi * d / span)) / 2
                    return Double(reach[i]) * (1 - e) + Double(reach[j]) * e
                }
            }
            return Double(reach[0])
        }
        // Sample, then blur the radius around the circle (Gaussian, ~25°): turns the dent at a low rail into a
        // soft dip and keeps the curve within the rail values.
        let steps = 180
        let raw = (0..<steps).map { base(Double($0) / Double(steps) * 2 * .pi) }
        let sigma = 12.5, reachK = 30
        let kernel = (-reachK...reachK).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        let kernelSum = kernel.reduce(0, +)
        var path = Path()
        for s in 0..<steps {
            let t = Double(s) / Double(steps) * 2 * .pi
            var smooth = 0.0
            for (k, w) in kernel.enumerated() {
                smooth += raw[(s + k - reachK + steps) % steps] * w
            }
            smooth /= kernelSum
            let organic = 1
                + 0.032 * cos(4 * t + 0.6 + time * 0.31)
                + 0.022 * cos(3 * t + 2.1 - time * 0.23)
                + 0.012 * cos(5 * t + 4.0 + time * 0.17)
            let r = max(8, smooth * organic)
            let p = CGPoint(x: center.x + r * cos(t), y: center.y + r * sin(t))
            s == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        return path
    }

    private func wrapped(_ a: Double) -> Double {
        let r = a.truncatingRemainder(dividingBy: 2 * .pi)
        return r < 0 ? r + 2 * .pi : r
    }
}
