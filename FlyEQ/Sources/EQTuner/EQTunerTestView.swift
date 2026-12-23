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
    @State private var text = ""
    @State private var result: TunerResult?
    @State private var running = false
    @FocusState private var focused: Bool

    private let examples = [
        "die Vocals sind mir zu schrill, vor allem das S",
        "zu viel Bass, zu wenig Höhen",
        "sounds veiled and dull",
        "mach die Stimmen klarer, aber nicht hart",
        "cut 3 dB at 3 kHz",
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

    /// What will run right now — before any input. On-device when Apple Intelligence is available, else the lexicon.
    private var engineBadge: some View {
        let onDevice = EQTunerService.availableEngine == .onDevice
        return HStack(spacing: 8) {
            Image(systemName: onDevice ? "sparkles" : "textformat.abc")
                .foregroundStyle(onDevice ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(onDevice ? "On-Device AI" : "Basis (keywords)")
                    .font(.app(.subheadline))
                Text(onDevice
                     ? "Apple Foundation Models — interprets meaning."
                     : "Apple Intelligence off/unavailable — deterministic keyword engine.")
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
        Task {
            let r = await EQTunerService.interpret(input)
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
                Text(r.engine == .onDevice ? "Interpreted by on-device AI" : "Interpreted by keyword engine")
                    .font(.app(.caption))
            }
            .foregroundStyle(.secondary)

            if r.intent.lowConfidence && r.intent.edits.isEmpty {
                Label("Too unclear to map confidently — try shorter and more precise.",
                      systemImage: "questionmark.circle")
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

    // MARK: - Helpers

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
