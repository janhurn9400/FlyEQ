import SwiftUI

/// Basic mode as one control: a clear Liquid Glass drop on a pad with three rails (bass, mids, treble).
/// The drop's position sets the tone: towards a rail raises that range and lowers the other two
/// (gain of rail i = 6 dB × projection of the offset onto rail i). While dragged the drop stretches
/// in the direction of motion and wobbles back when released.
struct ToneBlob: View {
    /// Gains in dB for bass, mids, treble.
    let tone: [Double]
    /// Called with all three gains whenever one crosses a whole-dB step.
    let onChange: ([Double]) -> Void

    /// Rail directions (screen angles): bass lower left, mids top, treble lower right.
    static let angles: [Double] = [150, 270, 30].map { $0 * .pi / 180 }
    private static let units = angles.map { CGVector(dx: cos($0), dy: sin($0)) }
    private static let maxGain = ToneEQ.range.upperBound

    /// Drop offset from the centre, as a fraction of the travel (|offset| ≤ 1). Nil: follow `tone`.
    @State private var live: CGPoint?
    @State private var dragStart: CGPoint?
    /// Stretch amount (0…0.3) and its direction.
    @State private var stretch: CGFloat = 0
    @State private var stretchAngle: Double = 0

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let ring = size / 2 - 34
            let travel = ring * 0.42
            let dropRadius = ring * 0.44
            let offset = live ?? Self.offset(for: tone)
            let dropCenter = CGPoint(x: center.x + offset.x * travel, y: center.y + offset.y * travel)

            ZStack {
                pad(center: center, ring: ring)

                DropShape(stretch: stretch, stretchAngle: stretchAngle)
                    .fill(.clear)
                    .frame(width: dropRadius * 2, height: dropRadius * 2)
                    .glassEffect(.clear.interactive(), in: DropShape(stretch: stretch, stretchAngle: stretchAngle))
                    .position(dropCenter)
                    .allowsHitTesting(false)
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let start = dragStart ?? offset
                        if dragStart == nil { dragStart = start }
                        var p = CGPoint(x: start.x + value.translation.width / travel,
                                        y: start.y + value.translation.height / travel)
                        let length = hypot(p.x, p.y)
                        if length > 1 { p = CGPoint(x: p.x / length, y: p.y / length) }
                        live = p

                        let v = value.velocity
                        let speed = hypot(v.width, v.height)
                        withAnimation(.interactiveSpring(duration: 0.25)) {
                            stretch = min(speed / 3000, 0.28)
                            if speed > 30 { stretchAngle = atan2(v.height, v.width) }
                        }

                        let gains = Self.gains(for: p)
                        if gains != rounded(tone) { onChange(gains) }
                    }
                    .onEnded { _ in
                        dragStart = nil
                        withAnimation(.spring(duration: 0.6, bounce: 0.55)) {
                            stretch = 0
                            live = nil   // settle on the whole-dB position of the new tone
                        }
                    }
            )
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    withAnimation(.spring(duration: 0.5, bounce: 0.4)) { onChange([0, 0, 0]) }
                }
            )
            .animation(.spring(duration: 0.5, bounce: 0.4), value: tone)
            .sensoryFeedback(.selection, trigger: tone)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Klang"))
        .accessibilityValue(Text((0..<3).map { "\(ToneEQ.names[$0]) \(Int(gain($0))) dB" }.joined(separator: ", ")))
        .accessibilityHint(Text("Zum Verschieben ziehen, doppelt tippen zum Zurücksetzen."))
        .accessibilityActions {
            ForEach(0..<3, id: \.self) { i in
                Button("Mehr \(ToneEQ.names[i])") { nudge(i, by: 1) }
                Button("Weniger \(ToneEQ.names[i])") { nudge(i, by: -1) }
            }
        }
    }

    // MARK: Pad

    /// Outer ring, three rails meeting in the centre (as one outlined channel) with grid dots, and labels.
    private func pad(center c: CGPoint, ring: CGFloat) -> some View {
        let railLength = ring * 0.8
        let railWidth: CGFloat = 14
        return ZStack {
            Canvas { context, _ in
                context.stroke(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: 2 * ring, height: 2 * ring)),
                               with: .style(.secondary.opacity(0.35)), lineWidth: 1)

                var channel = Path()
                for u in Self.units {
                    var rail = Path()
                    rail.move(to: c)
                    rail.addLine(to: CGPoint(x: c.x + u.dx * railLength, y: c.y + u.dy * railLength))
                    let capsule = rail.strokedPath(StrokeStyle(lineWidth: railWidth, lineCap: .round))
                    channel = channel.isEmpty ? capsule : channel.union(capsule)
                }
                context.fill(channel, with: .style(.secondary.opacity(0.06)))
                context.stroke(channel, with: .style(.secondary.opacity(0.4)), lineWidth: 1)

                for u in Self.units {
                    for f in [0.36, 0.64, 0.92] as [CGFloat] {
                        let p = CGPoint(x: c.x + u.dx * railLength * f, y: c.y + u.dy * railLength * f)
                        context.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)),
                                     with: .style(.secondary.opacity(0.7)))
                    }
                }
            }

            ForEach(0..<3, id: \.self) { i in
                let g = gain(i)
                VStack(spacing: 0) {
                    Text(ToneEQ.names[i].uppercased())
                        .font(.app(.caption2, weight: .demiBold))
                        .tracking(1.2)
                        .foregroundStyle(.secondary)
                    Text(g == 0 ? "0 dB" : String(format: "%+.0f dB", g))
                        .font(.app(.caption2))
                        .monospacedDigit()
                        .foregroundStyle(g == 0 ? .tertiary : .primary)
                        .contentTransition(.numericText(value: g))
                }
                .fixedSize()
                .position(x: c.x + Self.units[i].dx * (ring + 20), y: c.y + Self.units[i].dy * (ring + 20))
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Mapping

    private func gain(_ i: Int) -> Double { tone.indices.contains(i) ? tone[i] : 0 }

    private func rounded(_ t: [Double]) -> [Double] { (0..<3).map { t.indices.contains($0) ? t[$0].rounded() : 0 } }

    /// Gains for an offset (|p| ≤ 1): projection onto each rail, whole dB.
    static func gains(for p: CGPoint) -> [Double] {
        units.map { u in
            let g = Double(p.x * u.dx + p.y * u.dy) * maxGain
            return min(max(g.rounded(), -maxGain), maxGain)
        }
    }

    /// The offset that gives a tone (least squares; a tone whose gains don't sum to zero lands on the
    /// nearest position, the common part is only overall loudness).
    static func offset(for tone: [Double]) -> CGPoint {
        var x = 0.0, y = 0.0
        for (i, u) in units.enumerated() where tone.indices.contains(i) {
            x += tone[i] * Double(u.dx)
            y += tone[i] * Double(u.dy)
        }
        let k = 2.0 / 3.0 / maxGain
        var p = CGPoint(x: x * k, y: y * k)
        let length = hypot(p.x, p.y)
        if length > 1 { p = CGPoint(x: p.x / length, y: p.y / length) }
        return p
    }

    private func nudge(_ i: Int, by step: CGFloat) {
        var p = Self.offset(for: tone)
        p.x += Self.units[i].dx * step / CGFloat(Self.maxGain)
        p.y += Self.units[i].dy * step / CGFloat(Self.maxGain)
        onChange(Self.gains(for: p))
    }
}

/// A soft, slightly squarish drop that stretches along a direction.
/// r(θ) = 1 + small 4th harmonic (organic, not a perfect circle), times an elliptic stretch.
struct DropShape: Shape {
    var stretch: CGFloat
    var stretchAngle: Double

    var animatableData: AnimatablePair<CGFloat, Double> {
        get { AnimatablePair(stretch, stretchAngle) }
        set { stretch = newValue.first; stretchAngle = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let base = min(rect.width, rect.height) / 2
        var path = Path()
        let steps = 120
        for s in 0...steps {
            let t = Double(s) / Double(steps) * 2 * .pi
            let organic = 1 + 0.055 * cos(4 * (t - 0.35)) + 0.02 * cos(3 * t + 1)
            // Longer along the motion, a bit narrower across it (area stays about the same).
            let along = cos(t - stretchAngle)
            let elastic = 1 + Double(stretch) * (along * along * 2 - 1)
            let r = base * organic * elastic * 0.92
            let p = CGPoint(x: c.x + r * cos(t), y: c.y + r * sin(t))
            s == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        return path
    }
}
