import RaceKit
import SwiftUI

/// After a write to the music limiter: shows how to put the headphones into their case, counts down, asks to take them out
/// and says whether the value is in use then (`RestartGuide`). Everything follows the connection.
struct RestartGuideSheet: View {
    @Environment(AppModel.self) private var model
    @State private var guide: RestartGuide

    init(fixed: Bool, connected: Bool) {
        _guide = State(initialValue: RestartGuide(fixed: fixed, connected: connected, at: .now))
    }

    var body: some View {
        RestartGuideView(guide: guide, color: model.budsColor ?? .silver) { Task { await model.bassFix.read(model) } }
            .task(id: model.isReady) { if model.isReady, model.bassFix.reading == nil { await model.bassFix.read(model) } }
            .task {
                while !Task.isCancelled {
                    follow()
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
            #if os(iOS)
            // The way through takes longer than the screen stays on.
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            #endif
    }

    private func follow() {
        let fix = model.bassFix
        var next = guide
        next.update(connected: model.isReady, at: .now)
        if !fix.isReading {
            if let state = fix.state { next.read(state) } else if fix.readFailed { next.read(nil) }
        }
        if next != guide { guide = next }
    }
}

struct RestartGuideView: View {
    let guide: RestartGuide
    let color: HeadsetColor
    let again: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// See `CaseScene.way`.
    @State private var way = 0.0
    /// See `CaseScene.alone`.
    @State private var alone = 0.0
    /// While they wait in the case the picture sways from side to side.
    @State private var sway = 0.0
    /// Asked to put them in for a while, and they are still connected.
    @State private var lingers = false

    var body: some View {
        VStack(spacing: 0) {
            picture
            VStack(spacing: 8) {
                Text(title)
                    .font(.app(.title2, weight: .bold))
                    .contentTransition(.numericText())
                Text(text)
                    .font(.app(.subheadline))
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .top)
            .accessibilityElement(children: .combine)
            progress.frame(height: 76)
            Spacer(minLength: 12)
            buttons
        }
        .padding(24)
        .animation(.smooth, value: guide)
        .animation(.smooth, value: lingers)
        #if os(macOS)
        .frame(width: 420, height: 580)
        #else
        .presentationDetents([.fraction(0.8), .large])
        .presentationDragIndicator(.visible)
        #endif
        .task(id: guide.step) { await play() }
        .task(id: guide.step) {
            lingers = false
            guard guide.step == .putIn else { return }
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled { lingers = true }
        }
        .sensoryFeedback(trigger: guide.step) { _, step in
            switch step {
            case .waiting: .impact(weight: .medium)
            case .takeOut, .done(.active): .success
            case .done: .warning
            default: nil
            }
        }
    }

    // MARK: The headphones and their case

    private var picture: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            Animated(animatableData: AnimatablePair(AnimatablePair(way, alone), sway)) { at in
                let scene = CaseScene(color: color, way: at.first.first, yaw: at.second, alone: at.first.second)
                CasePicture(scene: scene, side: side).mask { edges(scene.fade) }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minHeight: 160, maxHeight: 300)
        .accessibilityHidden(true)
    }

    /// What comes from above and below appears out of nothing instead of being cut off at the edge.
    private func edges(_ height: Double) -> LinearGradient {
        let soft = (0...6).map { i in let t = Double(i) / 6; return (at: t * height, color: Color.black.opacity(t * t * (3 - 2 * t))) }
        return LinearGradient(stops: soft.map { .init(color: $0.color, location: $0.at) } + soft.reversed().map { .init(color: $0.color, location: 1 - $0.at) },
                              startPoint: .top, endPoint: .bottom)
    }

    /// Shows what to do, over and over, until it is done.
    private func play() async {
        if sway != 0 { withAnimation(reduceMotion ? nil : .smooth(duration: 0.8)) { sway = 0 } }
        switch guide.step {
        case .putIn: await loop(from: 0, to: 1)
        case .waiting:
            move(to: 1, 4)
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3).repeatForever(autoreverses: true)) { sway = 36 }
        case .takeOut: await loop(from: 1, to: 0)
        case .checking, .done: move(to: 0, 4, alone: 1)
        }
    }

    private func loop(from start: Double, to end: Double) async {
        guard !reduceMotion else { way = end; alone = 1 - end; return }
        while !Task.isCancelled {
            move(to: end, 4.5)
            try? await Task.sleep(for: .seconds(5.5))
            guard !Task.isCancelled else { return }
            move(to: start, 4.5)
            try? await Task.sleep(for: .seconds(5))
        }
    }

    private func move(to end: Double, _ duration: Double, alone goal: Double = 0) {
        // One clock for all of it: a soft start and a long run-out.
        withAnimation(reduceMotion ? nil : .timingCurve(0.35, 0, 0.6, 1, duration: duration)) { way = end; alone = goal }
    }

    // MARK: Words

    private var title: LocalizedStringKey {
        switch guide.step {
        case .putIn: "Put Them in the Case"
        case .waiting: "Leave Them in the Case"
        case .takeOut: "Take Them Out"
        case .checking: "Checking …"
        case .done(.active): guide.fixed ? "Bass Fix Is Active" : "Factory Values Are Active"
        case .done(.missing): "Something Is Different"
        case .done(.oneCup): "Only One Ear Cup Is Done"
        case .done(.unread): "Could Not Read the Data"
        }
    }

    private var text: LocalizedStringKey {
        switch guide.step {
        case .putIn where guide.tooEarly: "That was a little too early. Put them back in and leave them there until the time is over."
        case .putIn where lingers: "FlyEQ still sees your headphones. Close the case all the way: its magnets switch them off."
        case .putIn: "Your headphones use the new values only after a restart. They restart in their case."
        case .waiting: "Your headphones are switching off."
        case .takeOut: "FlyEQ checks both ear cups as soon as your headphones are connected again."
        case .checking: "Both ear cups are being checked."
        case .done(.active) where guide.fixed: "Your headphones restarted, and both ear cups hold the fix. Start quietly: your EQs can play up to 5 dB louder than before."
        case .done(.active): "Your headphones restarted, and both ear cups hold the factory values."
        case .done(.missing): "Your headphones restarted, but they do not hold what FlyEQ wrote. The Bass Fix page shows what they hold now."
        case .done(.oneCup): "Your headphones restarted, but the ear cups hold different values. You can finish it on the Bass Fix page."
        case .done(.unread): "Both ear cups have to be on and connected."
        }
    }

    // MARK: Time and result

    @ViewBuilder private var progress: some View {
        ZStack {
            switch guide.step {
            case .putIn, .takeOut: EmptyView()
            case .waiting(let end): countdown(to: end).transition(.blurReplace)
            case .checking: ProgressView().transition(.blurReplace)
            case .done(let result):
                Image(systemName: result == .active ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(result == .active ? AppColor.good : AppColor.warn)
                    .transition(.blurReplace)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func countdown(to end: Date) -> some View {
        VStack(spacing: 8) {
            TimelineView(.periodic(from: end.addingTimeInterval(-RestartGuide.wait), by: 1)) { t in
                let left = max(0, Int(end.timeIntervalSince(t.date).rounded()))
                Text(verbatim: "\(left)")
                    .font(.app(.largeTitle, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.smooth, value: left)
                    .accessibilityLabel("\(left) seconds left")
            }
            ProgressView(timerInterval: end.addingTimeInterval(-RestartGuide.wait)...end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                .frame(maxWidth: 220)
                .accessibilityHidden(true)
        }
    }

    private var isDone: Bool { if case .done = guide.step { true } else { false } }

    private var buttons: some View {
        HStack(spacing: 10) {
            if guide.step == .done(.unread) {
                Button(action: again) { Text("Try Again").frame(maxWidth: .infinity).padding(.vertical, 4) }.glassButton()
            }
            if isDone {
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .prominentButton()
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(role: .cancel) { dismiss() } label: { Text("Do It Later").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .glassButton()
            }
        }
        .font(.app(.body, weight: .demiBold))
        .controlSize(.large)
    }
}

#if DEBUG
/// Debug launch argument `-showRestartGuide`: the whole way without headphones.
struct RestartGuideDemo: View {
    @State private var shows = true
    @State private var guide = RestartGuide(fixed: true, connected: true, at: .now)

    var body: some View {
        Color.clear.allowsHitTesting(false)
            .sheet(isPresented: $shows) { RestartGuideView(guide: guide, color: .starlight) {} }
            .task {
                let start = Date()
                while !Task.isCancelled {
                    let t = Date().timeIntervalSince(start)
                    guide.update(connected: t < 9 || t > 38, at: .now)
                    if t > 40 { guide.read(.fixed) }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
    }
}
#endif
