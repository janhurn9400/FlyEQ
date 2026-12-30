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

/// The picture above a step. From one to the next everything moves there: the headphones turn, the camera comes closer.
struct GuidePicture: View {
    let picture: HelpGuide.Step.Picture
    let color: HeadsetColor
    var since: Date?
    var seconds: Int?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var near = 0.0
    @State private var slid = 0.0
    @State private var pressed = 0.0
    @State private var way = 0.0
    @State private var shown = false

    private var usesCase: Bool { picture == .intoCase || picture == .outOfCase }
    private var held: [GuideScene.Control] { if case .hold(let c) = picture { c } else { [] } }

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            ZStack {
                if case .devices(let mac, let phone) = picture {
                    GuideDevices(mac: mac, phone: phone, color: color).transition(.blurReplace)
                } else if usesCase {
                    Animated(animatableData: way) { way in
                        let scene = CaseScene(color: color, way: way, alone: 1)
                        ScenePicture(.scene(scene), side: side).mask { SoftEdges(height: scene.fade) }
                    }
                    .animation(reduceMotion ? nil : .timingCurve(0.3, 0.25, 0.65, 1, duration: 6), value: way)
                    .transition(.blurReplace)
                } else {
                    Animated(animatableData: AnimatablePair(near, AnimatablePair(slid, pressed))) { at in
                        let scene = GuideScene(color: color, near: at.first, slid: at.second.first, pressed: at.second.second)
                        ZStack {
                            ScenePicture(.guide(scene), side: side)
                            ForEach([GuideScene.Control.button, .crown], id: \.self) { control in
                                let spot = scene.spot(control)
                                HeldMark(control: control, side: side, since: since, seconds: seconds ?? 5)
                                    .opacity(held.contains(control) && shown ? 1 : 0)
                                    .position(x: spot.x * side, y: spot.y * side)
                            }
                        }
                        .mask { SoftEdges(height: 0.12 * at.first) }
                    }
                    .animation(reduceMotion ? nil : .smooth(duration: 2.2), value: near)
                    .animation(reduceMotion ? nil : .smooth(duration: 1.4), value: slid)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: pressed)
                    .transition(.blurReplace)
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
        .task(id: picture) { await play() }
    }

    private func play() async {
        withAnimation(.smooth) { shown = false }
        near = held.isEmpty ? 0 : 1
        way = picture == .outOfCase ? 1 : 0
        slid = picture == .pressOn ? 1 : 0
        pressed = 0
        do {
            switch picture {
            case .intoCase, .outOfCase:
                try await Task.sleep(for: .milliseconds(500))
                way = picture == .intoCase ? 1 : 0
            case .hold:
                try await Task.sleep(for: .milliseconds(reduceMotion ? 100 : 1700))
                withAnimation(.smooth) { shown = true }
            case .slideIn:
                try await Task.sleep(for: .milliseconds(900))
                slid = 1
            case .pressOn:
                for _ in 0..<3 {
                    try await Task.sleep(for: .milliseconds(1000))
                    pressed = 1
                    try await Task.sleep(for: .milliseconds(1200))
                    pressed = 0
                }
            case .whole, .devices: break
            }
        } catch {}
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
            .frame(width: side * (control == .button ? 0.118 : 0.085), height: side * (control == .button ? 0.05 : 0.085))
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let ring = side * 0.2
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
                Circle().stroke(AppColor.accent, lineWidth: side * 0.008)
                    .frame(width: ring, height: ring)
                    .phaseAnimator([false, true]) { wave, out in
                        wave.scaleEffect(out ? 1.15 : 0.5).opacity(out ? 0 : 0.8)
                    } animation: { out in out ? .easeOut(duration: 1.5) : .linear(duration: 0.01) }
                    .transition(.opacity)
            }
        }
        .animation(.smooth, value: since)
    }
}

/// Mac and iPhone with the headphones between them: what is on, what is connected.
private struct GuideDevices: View {
    let mac: HelpGuide.Step.Device
    let phone: HelpGuide.Step.Device
    let color: HeadsetColor

    var body: some View {
        HStack(spacing: 6) {
            device("laptopcomputer", mac)
            wire(mac)
            ModelPicture(model: BudsModel(part: .headphones, color: color)) { Image(systemName: "headphones").font(.system(size: 60)) }
                .frame(width: 110, height: 110)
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
