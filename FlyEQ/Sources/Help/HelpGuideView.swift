import RaceKit
import SwiftUI

/// One guide, step by step, with the headphones in 3D. FlyEQ counts along where something has to be held or left alone; it
/// sends nothing to the headphones.
struct HelpGuideView: View {
    let guide: HelpGuide
    let color: HeadsetColor

    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    /// Since when it counts.
    @State private var since: Date?
    @State private var counted = false

    private var now: HelpGuide.Step { guide.steps[step] }
    private var isLast: Bool { step == guide.steps.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            GuidePicture(picture: now.picture, color: color, since: since, seconds: now.seconds)
                .frame(minHeight: 180, maxHeight: 340)
            VStack(spacing: 8) {
                if guide.steps.count > 1 {
                    Text("Step \(step + 1) of \(guide.steps.count)")
                        .font(.app(.footnote, weight: .demiBold))
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Text(now.title)
                    .font(.app(.title2, weight: .bold))
                    .contentTransition(.numericText())
                Text(now.text)
                    .font(.app(.subheadline))
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .top)
            .accessibilityElement(children: .combine)
            counter.frame(height: now.seconds == nil ? 0 : 64)
            Spacer(minLength: 12)
            HelpOriginLabel(origin: guide.origin).padding(.bottom, 14)
            buttons
        }
        .padding(24)
        .animation(.smooth, value: step)
        .animation(.smooth, value: since)
        .animation(.smooth, value: counted)
        #if os(macOS)
        .frame(width: 440, height: 660)
        #else
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        #endif
        .onChange(of: step) { since = nil; counted = false }
        .task(id: since) {
            guard let since, let seconds = now.seconds else { return }
            try? await Task.sleep(until: .now + .seconds(Double(seconds) - Date.now.timeIntervalSince(since)))
            guard !Task.isCancelled else { return }
            counted = true
            self.since = nil
        }
        .sensoryFeedback(trigger: counted) { _, done in done ? .success : nil }
        .sensoryFeedback(.impact(weight: .medium), trigger: since) { _, new in new != nil }
        #if os(iOS)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        #endif
    }

    // MARK: Counting along

    @ViewBuilder private var counter: some View {
        if let seconds = now.seconds {
            ZStack {
                if let since {
                    TimelineView(.periodic(from: since, by: 1)) { t in
                        let left = max(1, seconds - Int(t.date.timeIntervalSince(since) + 0.05))
                        Text(verbatim: "\(left)")
                            .font(.app(.largeTitle, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.smooth, value: left)
                            .accessibilityLabel("\(left) seconds left")
                    }
                    .transition(.blurReplace)
                } else if counted {
                    Label(holds ? "You Can Let Go" : "Time Is Up", systemImage: "checkmark.circle.fill")
                        .font(.app(.headline))
                        .foregroundStyle(AppColor.good)
                        .transition(.blurReplace)
                } else {
                    Button { since = .now } label: {
                        Label("Count \(seconds) Seconds", systemImage: "timer").padding(.horizontal, 6)
                    }
                    .glassButton()
                    .transition(.blurReplace)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var holds: Bool { if case .hold = now.picture { true } else { false } }

    private var buttons: some View {
        HStack(spacing: 10) {
            if step > 0 {
                Button { step -= 1 } label: { Text("Back").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .glassButton()
                    .transition(.blurReplace)
            }
            Button { if isLast { dismiss() } else { step += 1 } } label: {
                Text(isLast ? "Done" : "Next")
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .prominentButton()
            .keyboardShortcut(.defaultAction)
        }
        .font(.app(.body, weight: .demiBold))
        .controlSize(.large)
        #if os(macOS)
        .overlay { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        #endif
    }
}

/// Everything that moves in a guide's picture, as numbers.
struct GuidePose: Equatable {
    /// See `GuideScene`.
    var near = 0.0, slid = 0.0, worn = 0.0, pressed = 0.0
    /// See `CaseScene.way`; the rest is 0 meanwhile.
    var way = 0.0
    /// The headphones step back between the Mac and the iPhone.
    var devices = 0.0
    /// The held controls light up.
    var glow = 0.0

    func toward(_ to: GuidePose, _ t: Double) -> GuidePose {
        func at(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        return GuidePose(near: at(near, to.near), slid: at(slid, to.slid), worn: at(worn, to.worn), pressed: at(pressed, to.pressed),
                         way: at(way, to.way), devices: at(devices, to.devices), glow: at(glow, to.glow))
    }
}

/// The way from any pose to a step's picture, one leg after the other. A function of time instead of SwiftUI animations: a step
/// can be left halfway, and the next way has to start exactly there. (An interrupted timing curve goes on underneath the new one,
/// and two views fading over each other showed the headphones twice.)
struct GuidePath {
    private struct Leg { let to: GuidePose, seconds: Double, runsOut: Bool }

    private let from: GuidePose
    private var legs: [Leg] = []
    let start = Date.now

    init(at pose: GuidePose) { from = pose }

    init(from pose: GuidePose, to picture: HelpGuide.Step.Picture) {
        from = pose
        var now = pose
        func go(_ seconds: Double, runsOut: Bool = false, _ set: (inout GuidePose) -> Void) -> Leg? {
            let old = now
            set(&now)
            return old == now ? nil : Leg(to: now, seconds: seconds, runsOut: runsOut)
        }
        func rest(_ seconds: Double) -> Leg { Leg(to: now, seconds: seconds, runsOut: false) }
        func add(_ leg: Leg?) { if let leg { legs.append(leg) } }

        // The light first: it belongs to where they are now.
        add(go(0.2) { $0.glow = 0 })
        if picture == .intoCase || picture == .outOfCase {
            add(go(1.1) { $0 = GuidePose(way: $0.way) })
            if picture == .intoCase {
                if now.way == 0 { add(rest(0.4)) }
                add(go(max(1.5, 6 * (1 - now.way)), runsOut: true) { $0.way = 1 })
            } else {
                add(go(1 + 2.5 * now.way) { $0.way = 0 })
            }
            return
        }
        // Out of the case before anything else.
        add(go(0.6 + 1.4 * now.way) { $0.way = 0 })
        switch picture {
        case .hold:
            // The light comes on while the last bit of the way runs out, not after it.
            add(go(0.35 + 1.25 * (1 - now.near)) { $0 = GuidePose(near: 1, glow: 1) })
        case .devices: add(go(1.2) { $0 = GuidePose(devices: 1) })
        case .slideIn:
            add(go(1.1) { $0 = GuidePose(slid: -1) })
            add(rest(0.5))
            add(go(1.4) { $0.slid = 1 })
        case .pressOn:
            add(go(1.6) { $0 = GuidePose(slid: 1, worn: 1) })
            for _ in 0..<3 {
                add(rest(0.6))
                add(go(0.9) { $0.pressed = 1 })
                add(rest(0.7))
                add(go(0.9) { $0.pressed = 0 })
            }
        default: add(go(1.2) { $0 = GuidePose() })
        }
    }

    var end: GuidePose { legs.last?.to ?? from }
    var seconds: Double { legs.reduce(0) { $0 + $1.seconds } }

    func pose(at date: Date) -> GuidePose {
        var t = date.timeIntervalSince(start), pose = from
        for leg in legs {
            if t < leg.seconds {
                let x = max(0, t / leg.seconds)
                // Soft at both ends, or running out for long like the case closing.
                return pose.toward(leg.to, leg.runsOut ? 1 - pow(1 - x, 2) * (1 - 0.35 * x * (1 - x)) : x * x * x * (10 - 15 * x + 6 * x * x))
            }
            t -= leg.seconds
            pose = leg.to
        }
        return pose
    }
}

/// The picture above a step. One pair of headphones for the whole guide: from step to step it moves on from wherever it is.
struct GuidePicture: View {
    let picture: HelpGuide.Step.Picture
    let color: HeadsetColor
    var since: Date?
    var seconds: Int?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path = GuidePath(at: GuidePose())
    @State private var arrived = true
    /// What was lit and shown last, while it fades away.
    @State private var held: [GuideScene.Control] = []
    @State private var devices: (mac: HelpGuide.Step.Device, phone: HelpGuide.Step.Device) = (.off, .waiting)

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            TimelineView(.animation(paused: arrived)) { t in
                drawing(arrived ? path.end : path.pose(at: t.date), side: side)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
        .onChange(of: picture, initial: true) { go() }
        .task(id: path.start) {
            try? await Task.sleep(for: .seconds(path.seconds + 0.05))
            if !Task.isCancelled { arrived = true }
        }
    }

    private func go() {
        let target = GuidePath(from: arrived ? path.end : path.pose(at: .now), to: picture)
        path = reduceMotion ? GuidePath(at: target.end) : target
        arrived = reduceMotion
        if case .hold(let controls) = picture { held = controls }
        if case .devices(let mac, let phone) = picture { withAnimation(.smooth) { devices = (mac, phone) } }
    }

    private func drawing(_ pose: GuidePose, side: CGFloat) -> some View {
        let guide = GuideScene(color: color, near: pose.near, slid: pose.slid, worn: pose.worn, pressed: pose.pressed)
        let cased = CaseScene(color: color, way: pose.way, alone: 1, closer: CaseScene.frame / GuideScene.wholeFrame - 1)
        return ZStack {
            ZStack {
                if pose.worn > 0 { GuideHead(scene: guide, side: side).opacity(max(0, 2 * pose.worn - 1)) }
                ScenePicture(pose.way > 0 ? .scene(cased) : .guide(guide), side: side)
                if pose.glow > 0 {
                    ForEach(held, id: \.self) { control in
                        let spot = guide.spot(control)
                        HeldMark(control: control, side: side, since: since, seconds: seconds ?? 5, start: path.start)
                            .position(x: spot.x * side, y: spot.y * side)
                    }
                    .opacity(min(1, max(0, (pose.glow - 0.6) / 0.4)))
                }
            }
            .frame(width: side, height: side)
            .mask { SoftEdges(height: max(0.12 * pose.near, 0.16 * pose.worn, cased.fade * min(1, pose.way * 5))) }
            // On the way closer they are wider than the picture.
            .mask { SoftEdges(height: min(0.14, 1.2 * pose.near * (1 - pose.near))).rotationEffect(.degrees(90)) }
            .scaleEffect(1 - 0.56 * pose.devices)
            if pose.devices > 0 {
                GuideDevices(mac: devices.mac, phone: devices.phone, gap: side * 0.42).opacity(max(0, 3 * pose.devices - 2))
            }
        }
    }
}

/// Fades out at the top and bottom instead of cutting off.
struct SoftEdges: View {
    let height: Double

    var body: some View {
        let soft = (0...6).map { i in let t = Double(i) / 6; return (at: t * height, color: Color.black.opacity(height > 0 ? t * t * (3 - 2 * t) : 1)) }
        LinearGradient(stops: soft.map { .init(color: $0.color, location: $0.at) } + soft.reversed().map { .init(color: $0.color, location: 1 - $0.at) },
                       startPoint: .top, endPoint: .bottom)
    }
}

/// A control in the accent colour, as if lit from inside.
struct HeldGlow: View {
    let control: GuideScene.Control
    let side: CGFloat

    var body: some View {
        Capsule().fill(AppColor.accent.opacity(0.75))
            .frame(width: side * (control == .button ? 0.1 : 0.072), height: side * (control == .button ? 0.036 : 0.066))
            .rotationEffect(.degrees(control == .button ? 13 : 0))
            .blur(radius: side * 0.008)
            .shadow(color: AppColor.accent, radius: side * 0.03)
    }
}

/// Lies over a control that is held: it glows, a ring closes around it while FlyEQ counts, else waves run out from it.
private struct HeldMark: View {
    let control: GuideScene.Control
    let side: CGFloat
    let since: Date?
    let seconds: Int
    /// The waves of all controls run by this one clock.
    let start: Date

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let ring = side * 0.17
        ZStack {
            HeldGlow(control: control, side: side)
            if let since {
                TimelineView(.animation) { t in
                    let part = min(1, t.date.timeIntervalSince(since) / Double(seconds))
                    Circle().trim(from: 0, to: part)
                        .stroke(AppColor.accent, style: StrokeStyle(lineWidth: side * 0.014, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .background(Circle().stroke(AppColor.accent.opacity(0.2), lineWidth: side * 0.014))
                }
                .frame(width: ring, height: ring)
                .transition(.opacity)
            } else if !reduceMotion {
                TimelineView(.animation) { t in
                    let part = (t.date.timeIntervalSince(start) / 1.6).truncatingRemainder(dividingBy: 1), out = 1 - pow(1 - max(0, part), 2)
                    Circle().stroke(AppColor.accent, lineWidth: side * 0.008)
                        .scaleEffect(0.5 + 0.65 * out)
                        .opacity(0.8 * (1 - out))
                }
                .frame(width: ring, height: ring)
                .transition(.opacity)
            }
        }
        .animation(.smooth, value: since)
    }
}

/// Whoever wears the headphones: a plain figure like in a symbol, and two arrows where the ear cups are pressed.
private struct GuideHead: View {
    @Environment(\.colorScheme) private var scheme
    let scene: GuideScene
    let side: CGFloat

    var body: some View {
        ZStack {
            Canvas { context, _ in
                func at(_ x: Float, _ y: Float) -> CGPoint { let p = scene.place(x, y); return CGPoint(x: p.x * side, y: p.y * side) }
                let w = GuideScene.head
                var body = Path()
                body.move(to: at(-54, 110))
                body.addCurve(to: at(-92, 196), control1: at(-54, 166), control2: at(-58, 184))
                body.addCurve(to: at(-200, 280), control1: at(-150, 214), control2: at(-196, 222))
                body.addLine(to: at(200, 280))
                body.addCurve(to: at(92, 196), control1: at(196, 222), control2: at(150, 214))
                body.addCurve(to: at(54, 110), control1: at(58, 184), control2: at(54, 166))
                body.closeSubpath()
                // A little wider than between the cushions, which lie in front of its edge: no gap, however flat they are.
                var head = Path()
                head.move(to: at(0, -114))
                head.addCurve(to: at(w + 7, 14), control1: at(72, -114), control2: at(w + 7, -62))
                head.addCurve(to: at(w - 7, 110), control1: at(w + 7, 52), control2: at(w + 1, 86))
                head.addCurve(to: at(0, 180), control1: at(w - 22, 154), control2: at(42, 180))
                head.addCurve(to: at(7 - w, 110), control1: at(-42, 180), control2: at(22 - w, 154))
                head.addCurve(to: at(-w - 7, 14), control1: at(-w - 1, 86), control2: at(-w - 7, 52))
                head.addCurve(to: at(0, -114), control1: at(-w - 7, -62), control2: at(-72, -114))
                context.fill(body, with: .linearGradient(Gradient(colors: [skin(0.42), skin(0.2)]), startPoint: at(0, 140), endPoint: at(0, 260)))
                context.fill(head, with: .linearGradient(Gradient(colors: [skin(0.14), skin(0.30)]), startPoint: at(0, -114), endPoint: at(0, 180)))
            }
            ForEach([-1.0, 1.0], id: \.self) { way in
                let p = scene.place(Float(way) * (188 - 12 * Float(scene.pressed)), 71)
                Image(systemName: "arrow.right")
                    .font(.system(size: side * 0.05, weight: .bold))
                    .foregroundStyle(AppColor.accent)
                    .scaleEffect(x: -way)
                    .position(x: p.x * side, y: p.y * side)
                    .opacity(0.35 + 0.65 * scene.pressed)
            }
        }
        .frame(width: side, height: side)
    }

    /// Solid, so that the neck does not show through the chin.
    private func skin(_ depth: Double) -> Color {
        let light = scheme == .dark ? 0.2 + 0.5 * depth : 1 - 0.5 * depth
        return Color(red: light, green: light + 0.005, blue: light + 0.018)
    }
}

/// Mac and iPhone beside the headphones: what is on, what is connected.
private struct GuideDevices: View {
    let mac: HelpGuide.Step.Device
    let phone: HelpGuide.Step.Device
    /// Room for the headphones.
    let gap: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            device("laptopcomputer", mac)
            wire(mac)
            Color.clear.frame(width: gap, height: 1)
            wire(phone)
            device("iphone", phone)
        }
        .animation(.smooth, value: mac)
        .animation(.smooth, value: phone)
    }

    private func device(_ symbol: String, _ state: HelpGuide.Step.Device) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(state == .off ? .tertiary : .primary)
                .frame(height: 54)
            Image(systemName: mark(state))
                .font(.title3)
                .foregroundStyle(state == .connected ? AnyShapeStyle(AppColor.good) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 66)
    }

    private func mark(_ state: HelpGuide.Step.Device) -> String {
        switch state {
        case .off: "poweroff"
        case .removed: "minus.circle.fill"
        case .waiting: "ellipsis.circle"
        case .connected: "checkmark.circle.fill"
        }
    }

    private func wire(_ state: HelpGuide.Step.Device) -> some View {
        Capsule().fill(state == .connected ? AnyShapeStyle(AppColor.good) : AnyShapeStyle(.quaternary))
            .frame(width: state == .connected ? 26 : 10, height: 3)
            .frame(width: 26)
            .padding(.bottom, 34)
    }
}
