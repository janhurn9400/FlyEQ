import SwiftUI

/// Basic mode as one control: three arms (bass, mids, treble) and a Liquid Glass blob through their handles.
/// Dragging a handle along its arm sets that tone (−6…+6 dB); on release it snaps to whole dB with a little wobble.
struct ToneBlob: View {
    /// Gains in dB for bass, mids, treble.
    let tone: [Double]
    /// Called with (index, new gain) whenever a whole-dB step is crossed.
    let onChange: (Int, Double) -> Void
    /// Index of the arm being dragged (for the explanation below the control).
    var onFocus: (Int) -> Void = { _ in }

    /// Arm directions (screen angles): bass lower left, mids top, treble lower right.
    static let angles: [Double] = [150, 270, 30].map { $0 * .pi / 180 }
    private static let range = ToneEQ.range

    /// Live, unrounded radius of the arm being dragged.
    @State private var drag: (index: Int, radius: CGFloat)?

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let metrics = Metrics(size: size)
            let radii = (0..<3).map { i -> CGFloat in
                if let drag, drag.index == i { return drag.radius }
                return metrics.radius(for: gain(i))
            }

            ZStack {
                arms(metrics, center: center)

                GlassEffectContainer(spacing: 18) {
                    ZStack {
                        BlobShape(radii: radii, angles: Self.angles)
                            .fill(.clear)
                            .glassEffect(.regular.tint(AppColor.accent.opacity(0.25)).interactive(), in: BlobShape(radii: radii, angles: Self.angles))
                        ForEach(0..<3, id: \.self) { i in
                            Circle()
                                .fill(.clear)
                                .frame(width: 30, height: 30)
                                .glassEffect(.regular.tint(drag?.index == i ? AppColor.accent.opacity(0.5) : .clear).interactive(), in: .circle)
                                .position(point(center, radius: radii[i], arm: i))
                        }
                    }
                }

                ForEach(0..<3, id: \.self) { i in label(i, metrics: metrics, center: center) }
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let index = drag?.index ?? nearestArm(to: value.startLocation, center: center)
                        let r = projected(value.location, center: center, arm: index)
                        let clamped = min(max(r, metrics.inner - 10), metrics.outer + 10)
                        drag = (index, clamped)
                        onFocus(index)
                        let g = metrics.gain(for: clamped).rounded()
                        if g != gain(index) { onChange(index, g) }
                    }
                    .onEnded { _ in
                        withAnimation(.spring(duration: 0.5, bounce: 0.45)) { drag = nil }
                    }
            )
            .animation(.spring(duration: 0.45, bounce: 0.35), value: tone)
            .sensoryFeedback(.selection, trigger: tone)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Klang"))
        .accessibilityValue(Text((0..<3).map { "\(ToneEQ.names[$0]) \(Int(gain($0))) dB" }.joined(separator: ", ")))
        .accessibilityActions {
            ForEach(0..<3, id: \.self) { i in
                Button("\(ToneEQ.names[i]) +1 dB") { onChange(i, min(gain(i) + 1, Self.range.upperBound)) }
                Button("\(ToneEQ.names[i]) −1 dB") { onChange(i, max(gain(i) - 1, Self.range.lowerBound)) }
            }
        }
    }

    // MARK: Parts

    private func arms(_ m: Metrics, center: CGPoint) -> some View {
        Canvas { context, _ in
            // 0 dB ring, ±6 dB rings.
            for (r, dash) in [(m.zero, [4.0, 5.0]), (m.inner, []), (m.outer, [])] as [(CGFloat, [CGFloat])] {
                let ring = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
                context.stroke(ring, with: .style(.secondary.opacity(dash.isEmpty ? 0.12 : 0.3)),
                               style: StrokeStyle(lineWidth: 1, dash: dash))
            }
            for i in 0..<3 {
                var line = Path()
                line.move(to: point(center, radius: m.inner, arm: i))
                line.addLine(to: point(center, radius: m.outer, arm: i))
                context.stroke(line, with: .style(.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }

    private func label(_ i: Int, metrics m: Metrics, center: CGPoint) -> some View {
        let g = gain(i)
        return VStack(spacing: 1) {
            Text(ToneEQ.names[i]).font(.app(.footnote, weight: .demiBold))
            Text(g == 0 ? "0 dB" : String(format: "%+.0f dB", g))
                .font(.app(.caption))
                .monospacedDigit()
                .foregroundStyle(g == 0 ? .secondary : .primary)
                .contentTransition(.numericText(value: g))
        }
        .fixedSize()
        .position(point(center, radius: m.outer + 30, arm: i))
        .allowsHitTesting(false)
    }

    // MARK: Geometry

    private func gain(_ i: Int) -> Double { tone.indices.contains(i) ? tone[i] : 0 }

    private func point(_ c: CGPoint, radius: CGFloat, arm i: Int) -> CGPoint {
        CGPoint(x: c.x + radius * cos(Self.angles[i]), y: c.y + radius * sin(Self.angles[i]))
    }

    private func nearestArm(to p: CGPoint, center c: CGPoint) -> Int {
        let a = atan2(p.y - c.y, p.x - c.x)
        return (0..<3).min { abs(angleDistance(a, Self.angles[$0])) < abs(angleDistance(a, Self.angles[$1])) } ?? 0
    }

    private func angleDistance(_ a: Double, _ b: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
        return d
    }

    private func projected(_ p: CGPoint, center c: CGPoint, arm i: Int) -> CGFloat {
        (p.x - c.x) * cos(Self.angles[i]) + (p.y - c.y) * sin(Self.angles[i])
    }

    /// Radii for −6, 0 and +6 dB, from the control's size (room left for the labels).
    struct Metrics {
        let inner, zero, outer: CGFloat

        init(size: CGFloat) {
            outer = size / 2 - 40
            inner = outer * 0.12
            zero = (inner + outer) / 2
        }

        func radius(for gain: Double) -> CGFloat {
            zero + CGFloat(gain / ToneEQ.range.upperBound) * (outer - zero)
        }

        func gain(for radius: CGFloat) -> Double {
            min(max(Double((radius - zero) / (outer - zero)) * ToneEQ.range.upperBound, ToneEQ.range.lowerBound), ToneEQ.range.upperBound)
        }
    }
}

/// A soft closed curve around three arm radii: each arm pulls (or pushes) its own lobe.
/// r(θ) is a periodic, normalized blend of the three radii (von Mises weights), so it has no corners
/// and passes (almost exactly) through each handle.
struct BlobShape: Shape {
    var radii: [CGFloat]
    let angles: [Double]
    /// How narrow each lobe is.
    var sharpness = 3.2

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(radii[0], AnimatablePair(radii[1], radii[2])) }
        set { radii = [newValue.first, newValue.second.first, newValue.second.second] }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        let steps = 120
        for s in 0...steps {
            let t = Double(s) / Double(steps) * 2 * .pi
            let weights = angles.map { exp(sharpness * cos(t - $0)) }
            let r = max(6, zip(weights, radii).map { $0 * Double($1) }.reduce(0, +) / weights.reduce(0, +))
            let p = CGPoint(x: center.x + r * cos(t), y: center.y + r * sin(t))
            s == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        return path
    }
}
