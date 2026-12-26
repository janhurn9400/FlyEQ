import RaceKit
import SwiftUI

/// Developer bench for the EQ Tuner recognition engine: type a wish, see which engine ran (on-device model vs.
/// the lexicon fallback) and the structured `Intent` it produced. This is NOT the final UI — it is a surface to
/// *feel* the engine on a real device before the polished tuner is built. Nothing is written to the earbuds here.
struct EQTunerTestButton: View {
    var prominent = false
    @State private var showing = false

    var body: some View {
        let button = Button { showing = true } label: {
            Label("EQ Tuner (test)", systemImage: "text.bubble").oneLine()
        }
        Group {
            if prominent { button.prominentButton() } else { button.glassButton() }
        }
        .sheet(isPresented: $showing) { EQTunerTestView() }
    }
}

struct EQTunerTestView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var result: TunerResult?
    @State private var running = false
    @State private var applied = false
    @FocusState private var focused: Bool

    private let examples = [
        "die Vocals sind mir zu schrill, vor allem das S",
        "zu viel Bass, zu wenig Höhen",
        "es klingt zu wenig räumlich",       // separation → muddiness cut
        "die Bühne ist zu klein",            // spatial → EQ can't
        "klingt blechern",                   // ambiguous → ask
        "mach die Stimmen klarer, aber nicht hart",
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    engineBadge
                    inputCard
                    if let result { resultCard(result) }
                    exampleSection
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .presentationBackground { SheetPageBackground() }
        .animation(.smooth, value: result)
        .animation(.smooth, value: running)
        #if os(macOS)
        .frame(width: 460, height: 600)
        #endif
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Text("EQ Tuner · Test")
                .font(.app(.headline))
            Spacer()
            Button("Done") { dismiss() }
                .glassButton()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Engine badge

    /// The lexicon always leads. The on-device model only assists phrasings the lexicon can't parse (and only focused
    /// answers), because an automated check showed it flips direction and over-generates.
    private var engineBadge: some View {
        let assists = EQTunerService.modelAssists
        return HStack(spacing: 8) {
            Image(systemName: "textformat.abc")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("Lexicon (primary)")
                    .font(.app(.subheadline))
                Text(assists
                     ? "Deterministic keyword engine. On-device AI only assists phrasings it can't parse."
                     : "Deterministic keyword engine. On-device AI unavailable on this device.")
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Input

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Describe what you don't like about the sound")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
            TextField("e.g. vocals too harsh, especially the S", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.app(.body))
                .lineLimit(1...4)
                .focused($focused)
                .onSubmit(run)
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            Button(action: run) {
                Label(running ? "Interpreting…" : "Interpret", systemImage: "wand.and.stars")
                    .oneLine()
            }
            .prominentButton()
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || running)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func run() {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        focused = false
        running = true
        result = nil
        applied = false
        Task {
            let r = await EQTunerService.interpret(input, presets: model.tunerPresetNames)
            await MainActor.run {
                result = r
                running = false
            }
        }
    }

    // MARK: - Result

    @ViewBuilder private func resultCard(_ r: TunerResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: r.engine == .onDevice ? "sparkles" : "textformat.abc")
                Text(r.engine == .onDevice ? "AI suggestion (unknown phrasing — please review)" : "Keyword engine")
                    .font(.app(.caption))
            }
            .foregroundStyle(.secondary)

            if r.intent.edits.isEmpty {
                let m = limitationMessage(r.intent.limitation)
                Label(m.text, systemImage: m.icon)
                    .font(.app(.subheadline))
                    .foregroundStyle(.secondary)
            } else {
                if r.intent.mode == .build, let base = r.intent.base {
                    Text("Build on base: \(base)")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(r.intent.edits.enumerated()), id: \.offset) { _, edit in
                    editRow(edit)
                }
                if r.intent.lowConfidence {
                    Label("Low confidence — shown for review.", systemImage: "exclamationmark.triangle")
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                }
                if let eq = model.tunerCurve(r.intent) { tunerApplySection(eq) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func editRow(_ edit: EQTuner.Edit) -> some View {
        let reduce = edit.direction == .reduce
        return HStack(spacing: 12) {
            Image(systemName: reduce ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                .font(.title3)
                .foregroundStyle(reduce ? Color.orange : Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(edit.target.label)
                    .font(.app(.subheadline))
                HStack(spacing: 6) {
                    Text(reduce ? "reduce" : "boost")
                    Text("·")
                    Text(intensityWord(edit.intensity))
                    if edit.gentle { Text("· gentle") }
                    Text("· ~\(frequencyWord(edit.target.centerHz))")
                }
                .font(.app(.caption))
                .foregroundStyle(.secondary)
                if let span = edit.span, let phrase = phrase(for: span) {
                    Text("recognized: “\(phrase)”")
                        .font(.app(.caption))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
        }
    }

    // MARK: - Examples

    private var exampleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Try an example")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
            ForEach(examples, id: \.self) { example in
                Button {
                    text = example
                    run()
                } label: {
                    Text(example)
                        .font(.app(.callout))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Apply (live, RAM)

    /// The suggested curve plus an "Apply live" button. Applying reuses the approved `0x0E03` path (RAM only); it is
    /// not saved to the earbuds or the library — a first, honest bridge from recognition to actually hearing it.
    @ViewBuilder private func tunerApplySection(_ eq: CustomEQ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().opacity(0.4)
            curveView(eq)
            HStack(spacing: 10) {
                Button {
                    model.previewTunerLive(eq)
                    applied = true
                } label: {
                    Label(applied ? "Re-apply live" : "Apply live", systemImage: "waveform").oneLine()
                }
                .prominentButton()
                .disabled(!model.canWrite)
                if applied {
                    Button {
                        model.endPreview()
                        applied = false
                    } label: {
                        Label("Stop", systemImage: "stop.fill").oneLine()
                    }
                    .glassButton()
                }
            }
            Text(model.canWrite
                 ? "Live only (RAM) — not saved to the earbuds or your library. Resets on a preset switch or power-off."
                 : "Connect earbuds to apply this live.")
                .font(.app(.caption))
                .foregroundStyle(.secondary)
        }
    }

    /// A minimal response curve of the suggested bands (±12 dB, flat line = no change), so the wish is visible.
    private func curveView(_ eq: CustomEQ) -> some View {
        let resp = AirohaPEQ.responseDB(eq.bands, at: PEQFit.grid)
        return ZStack {
            TunerCurveShape(response: resp, zeroLine: true)
                .stroke(.secondary.opacity(0.25), lineWidth: 1)
            TunerCurveShape(response: resp, zeroLine: false)
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
        .frame(height: 64)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Helpers

    /// Honest message when nothing maps: either a named limitation (EQ can't do it / ambiguous) or just unclear.
    private func limitationMessage(_ l: EQTuner.Limitation?) -> (text: String, icon: String) {
        switch l {
        case .spatial:
            return ("Soundstage / spaciousness isn't really an EQ thing — that's stereo width and the hardware. "
                    + "(For separation, try wording it as “muddy” or “not separated”.)", "info.circle")
        case .volume:
            return ("That's overall loudness, not tone — EQ won't change it.", "info.circle")
        case .ambiguous:
            return ("Ambiguous word — do you mean more body/warmth, or tame the hard mids? Say which.", "info.circle")
        case .distortion:
            return ("Distortion/clipping is the source or the volume — EQ can't clean that up. Try turning it down.", "info.circle")
        case .none:
            return ("Too unclear to map confidently — try shorter and more precise.", "questionmark.circle")
        }
    }

    private func intensityWord(_ i: EQTuner.Intensity) -> String {
        switch i {
        case .subtle: return "subtle"
        case .moderate: return "moderate"
        case .strong: return "strong"
        }
    }

    private func frequencyWord(_ hz: Double) -> String {
        hz >= 1000 ? String(format: "%.1f kHz", hz / 1000) : "\(Int(hz)) Hz"
    }

    private func phrase(for span: EQTuner.Span) -> String? {
        let chars = Array(text)
        guard span.start >= 0, span.length > 0, span.start + span.length <= chars.count else { return nil }
        return String(chars[span.start..<span.start + span.length])
    }
}

/// Draws the response curve (±12 dB, centred) of a Tuner suggestion, or just the flat zero line.
struct TunerCurveShape: Shape {
    let response: [Double]
    let zeroLine: Bool

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let h = rect.height, w = rect.width
        if zeroLine {
            p.move(to: CGPoint(x: 0, y: h / 2))
            p.addLine(to: CGPoint(x: w, y: h / 2))
            return p
        }
        guard response.count > 1 else { return p }
        let maxDB = 12.0
        func point(_ i: Int) -> CGPoint {
            let x = w * CGFloat(i) / CGFloat(response.count - 1)
            let y = h / 2 - CGFloat(response[i] / maxDB) * (h / 2 - 4)
            return CGPoint(x: x, y: max(2, min(h - 2, y)))
        }
        p.move(to: point(0))
        for i in 1..<response.count { p.addLine(to: point(i)) }
        return p
    }
}
