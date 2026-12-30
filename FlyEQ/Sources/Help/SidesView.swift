import RaceKit
import SwiftUI

/// "Check Left and Right": test tones and one question after the other (`SideCheck`), while FlyEQ compares what both ear cups
/// have stored (`BudsSession.compareSides`, read only). Runs only when it was opened; nothing on the headphones changes.
struct SidesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var started = false
    @State private var check = SideCheck()
    /// The answers before each question, for "Back".
    @State private var before: [SideCheck] = []
    @State private var report = SidesReport()
    @State private var comparing = false
    @State private var player = HearingTonePlayer()
    @State private var plays: HearingEar?
    /// How often this question's tones were asked for again.
    @State private var again = 0
    @State private var heard = false

    /// Quiet enough next to music, and well within what every ear hears.
    private static let tone: (frequency: Double, level: Double?) = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-silentTones") { return (1000, nil) }
        #endif
        return (1000, -24)
    }()

    private var hasOutput: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { return true }
        #endif
        return SystemVolume.isBluetoothOutput
    }

    var body: some View {
        VStack(spacing: 0) {
            picture.frame(minHeight: 150, maxHeight: 260)
            Group {
                if !started { start } else {
                    switch check.next {
                    case .ask(let q): question(q)
                    case .done(let v): result(v)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: 12)
            buttons
        }
        .padding(24)
        .animation(.smooth, value: started)
        .animation(.smooth, value: check)
        .animation(.smooth, value: report)
        .animation(.smooth, value: comparing)
        #if os(macOS)
        .frame(width: 440, height: 700)
        #else
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        #endif
        .task(id: Turn(question: asked, again: again)) { await play() }
        .task(id: started) { if started { await compare() } }
        .onDisappear { player.stop() }
        .sensoryFeedback(.selection, trigger: check)
    }

    // MARK: Pictures

    /// Seen from behind, so the left ear cup is on the left.
    private var picture: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            Animated(animatableData: asked == .turned ? 154.0 : -26.0) { swing in
                ScenePicture(.guide(GuideScene(color: model.budsColor ?? .silver, swing: swing)), side: side)
            }
            .animation(reduceMotion ? nil : .smooth(duration: 1.6), value: asked)
            .overlay {
                HStack { waves(.left); Spacer(); waves(.right) }.padding(.horizontal, -side * 0.12).offset(y: side * 0.18)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }

    private func waves(_ ear: HearingEar) -> some View {
        // Turned around, the left ear cup is on the right.
        let at = asked == .turned ? (ear == .left ? HearingEar.right : .left) : ear
        // While it is asked where the tone is, the picture must not give it away.
        let active = plays != nil && (asked == .hearLeft || asked == .hearRight || plays == at)
        return Image(systemName: ear == .left ? "wave.3.left" : "wave.3.right")
            .font(.system(size: 30, weight: .medium))
            .foregroundStyle(.tint)
            .symbolEffect(.variableColor.iterative, isActive: active)
            .opacity(active ? 1 : 0)
            .animation(.smooth(duration: 0.25), value: active)
    }

    private var asked: SideCheck.Question? {
        guard started, case .ask(let q) = check.next else { return nil }
        return q
    }

    // MARK: Pages

    private var start: some View {
        VStack(spacing: 8) {
            title("Check Left and Right")
            text("Put your headphones on, pause the music and set a medium volume. FlyEQ plays tones and asks what you hear. Meanwhile it compares what both ear cups have stored.")
            if !hasOutput {
                Label("The sound does not go to Bluetooth headphones right now.", systemImage: "exclamationmark.triangle.fill")
                    .font(.app(.footnote)).foregroundStyle(AppColor.warn).padding(.top, 6)
            }
        }
    }

    private func question(_ q: SideCheck.Question) -> some View {
        VStack(spacing: 8) {
            title(words(q).0)
            text(words(q).1)
            if tones(q) != nil {
                Button { again += 1 } label: { Label(q == .turned && again == 0 ? "Play the Tones" : "Play Again", systemImage: "play.fill").contentTransition(.numericText()).padding(.horizontal, 6) }
                    .glassButton()
                    .disabled(plays != nil)
                    .padding(.top, 4)
            }
            VStack(spacing: 8) {
                ForEach(answers(q).indices, id: \.self) { i in
                    let a = answers(q)[i]
                    Button { answer(a.set) } label: { Text(a.title).frame(maxWidth: .infinity).padding(.vertical, 3) }
                        .glassButton()
                        // Nobody can say yet.
                        .disabled(tones(q) != nil && !heard)
                }
            }
            .font(.app(.body, weight: .demiBold))
            .padding(.top, 10)
        }
        .id(q)
        .transition(.blurReplace)
    }

    private func result(_ verdict: SideCheck.Verdict) -> some View {
        VStack(spacing: 8) {
            title(words(verdict).0)
            text(words(verdict).1)
            VStack(alignment: .leading, spacing: 10) {
                Text("What both ear cups have stored").font(.app(.subheadline, weight: .demiBold))
                if !model.isReady, report == SidesReport() {
                    Text("FlyEQ could not compare it: your headphones are not connected to it.").font(.app(.footnote)).foregroundStyle(.secondary)
                } else {
                    stored("Saved EQs", .equalizers)
                    stored("Bass Fix", .bassFix)
                    stored("Firmware", .firmware)
                    Text("FlyEQ cannot see whether a live EQ reached both sides, or measure the speakers.")
                        .font(.app(.caption)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(AppColor.card, in: .rect(cornerRadius: 18))
            .padding(.top, 10)
        }
        .transition(.blurReplace)
    }

    private func stored(_ name: LocalizedStringKey, _ part: SidesReport.Part) -> some View {
        HStack {
            Text(name)
            Spacer()
            switch report[part] {
            case .same: Label("The same", systemImage: "checkmark.circle.fill").foregroundStyle(AppColor.good)
            case .different: Label("Different", systemImage: "exclamationmark.triangle.fill").foregroundStyle(AppColor.warn)
            case .unread: Text("Not known").foregroundStyle(.secondary)
            case nil: if comparing { ProgressView().controlSize(.small) } else { Text("Not known").foregroundStyle(.secondary) }
            }
        }
        .font(.app(.subheadline))
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if !before.isEmpty {
                Button { again = 0; heard = false; check = before.removeLast() } label: { Text("Back").frame(maxWidth: .infinity).padding(.vertical, 4) }.glassButton()
            }
            if !started {
                Button { started = true } label: { Text("Start").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .prominentButton().disabled(!hasOutput).keyboardShortcut(.defaultAction)
            } else if case .done = check.next {
                Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .prominentButton().keyboardShortcut(.defaultAction)
            }
            #if os(macOS)
            if asked != nil || !started {
                Button(role: .cancel) { dismiss() } label: { Text("Cancel").frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .glassButton().keyboardShortcut(.cancelAction)
            }
            #endif
        }
        .font(.app(.body, weight: .demiBold))
        .controlSize(.large)
    }

    private func title(_ t: LocalizedStringKey) -> some View {
        Text(t).font(.app(.title2, weight: .bold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ t: LocalizedStringKey) -> some View {
        Text(t).font(.app(.subheadline)).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Words

    private var quiet: SideCheck.Side { check.louder == .left ? .right : .left }

    private func words(_ q: SideCheck.Question) -> (LocalizedStringKey, LocalizedStringKey) {
        switch q {
        case .hearLeft: ("Where Do You Hear It?", "Three short tones.")
        case .hearRight: ("And Now?", "Three short tones again.")
        case .louder: ("Which Side Is Louder?", "First the left side, then the right one, twice.")
        case .balance: ("Is the Balance in the Middle?", "Open the accessibility settings of this device, then Audio, and look at the slider between left and right.")
        case .elsewhere: ("Is It the Same Elsewhere?", "Listen to the same song on another device with these headphones.")
        case .turned: ("Turn Them Around", quiet == .left
                       ? "Put them on the other way round, the left ear cup on your right ear, then play the tones again. The left ear was the quieter one before. Which is it now?"
                       : "Put them on the other way round, the left ear cup on your right ear, then play the tones again. The right ear was the quieter one before. Which is it now?")
        }
    }

    private func answers(_ q: SideCheck.Question) -> [(title: LocalizedStringKey, set: (inout SideCheck) -> Void)] {
        switch q {
        case .hearLeft, .hearRight:
            let set = { (h: SideCheck.Heard) in { (c: inout SideCheck) in if q == .hearLeft { c.left = h } else { c.right = h } } }
            return [("Left", set(.left)), ("Right", set(.right)), ("On Both Sides", set(.both)), ("Nowhere", set(.nowhere)), ("I Don’t Know", set(.unsure))]
        case .louder:
            return [("Left", { $0.louder = .left }), ("Right", { $0.louder = .right }), ("Both the Same", { $0.louder = .same }), ("I Don’t Know", { $0.louder = .unsure })]
        case .balance:
            return [("In the Middle", { $0.balance = .middle }), ("It Was Moved", { $0.balance = .moved }), ("I Don’t Know", { $0.balance = .unsure })]
        case .elsewhere:
            return [("The Same There", { $0.elsewhere = .alsoThere }), ("Only on This Device", { $0.elsewhere = .onlyHere }), ("I Cannot Try It", { $0.elsewhere = .unsure })]
        case .turned:
            return [("The Other Ear", { $0.turned = .otherEar }), ("The Same Ear", { $0.turned = .sameEar }), ("I Don’t Know", { $0.turned = .unsure })]
        }
    }

    private func words(_ verdict: SideCheck.Verdict) -> (LocalizedStringKey, LocalizedStringKey) {
        // Something stored went apart: that is a reason that can be put right.
        if report[.equalizers] == .different, verdict != .balance, verdict != .fine {
            return ("The Ear Cups Hold Different EQs", "That alone can make one side louder. Save your EQ to the headphones again, then listen once more.")
        }
        if report[.bassFix] == .different, verdict != .balance, verdict != .fine {
            return ("The Bass Fix Is Only on One Side", "That can make one side louder with bass. You can finish it on the Bass Fix page in the settings.")
        }
        return switch verdict {
        case .fine: ("Both Sides Play Equally Loud", "If music still sounds one-sided, try another song: some are mixed that way.")
        case .mono: ("Both Sides Play the Same", "Mono audio is probably on. You find it in the accessibility settings of this device, under Audio.")
        case .swapped: ("Left and Right Are Swapped", "Check that you wear them the right way round: the crown belongs on the right ear.")
        case .balance: ("The Balance Is the Reason", "Move the slider back to the middle in the accessibility settings, under Audio, then listen again.")
        case .device: ("It Is This Device", "The headphones play fine elsewhere. Disconnect and connect them again, and restart the device if that does not help.")
        case .ear: ("It Is Not the Headphones", "The quieter side stayed at the same ear. Check the fit there: glasses, hair and a cushion that does not lie close take away a lot. If it stays with every pair of headphones, have your ear looked at.")
        case .quietCup(let side): (side == .left ? "The Left Ear Cup Is Quieter" : "The Right Ear Cup Is Quieter",
                                   "Restart them in the case and choose your EQ again: a live EQ sometimes reaches only one side. If it stays quieter after that, it is probably a defect no app can fix.")
        case .silentCup(let side): (side == .left ? "The Left Ear Cup Is Silent" : "The Right Ear Cup Is Silent",
                                    "Restart them in the case once. If it stays silent on every device, it is probably a defect no app can fix.")
        case .silent: ("No Sound at All", "Check that the sound goes to the headphones and turn up the volume, then start again.")
        case .unclear: ("Not Clear", "The answers do not point to one reason. Restart the headphones in the case, check the fit and try again another time.")
        }
    }

    // MARK: Work

    private func answer(_ set: (inout SideCheck) -> Void) {
        before.append(check)
        var next = check
        set(&next)
        heard = false
        again = 0
        check = next
    }

    private func tones(_ q: SideCheck.Question) -> [HearingEar]? {
        switch q {
        case .hearLeft: [.left]
        case .hearRight: [.right]
        case .louder, .turned: [.left, .right, .left, .right]
        case .balance, .elsewhere: nil
        }
    }

    private struct Turn: Equatable { let question: SideCheck.Question?, again: Int }

    private func play() async {
        guard let q = asked, let tones = tones(q) else { return }
        heard = false
        plays = nil
        // Turning them around takes a moment: there only the button plays.
        if q == .turned, again == 0 { return }
        try? await Task.sleep(for: .milliseconds(700))
        do { try player.start() } catch { heard = true; return }
        for ear in tones where !Task.isCancelled {
            plays = ear
            _ = await player.play(frequency: Self.tone.frequency, level: Self.tone.level, ear: ear)
            guard !Task.isCancelled else { return }
            plays = nil
            try? await Task.sleep(for: .milliseconds(250))
        }
        if !Task.isCancelled { plays = nil; heard = true }
    }

    private func compare() async {
        guard model.isReady, model.hasBassLimiter else { return }
        comparing = true
        _ = try? await model.compareSides { report = $0 }
        comparing = false
    }
}
