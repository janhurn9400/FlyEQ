import RaceKit
import SwiftUI

/// Opens the guided function test.
struct FunctionTestButton: View {
    @Environment(AppModel.self) private var model
    var prominent = true
    @State private var showing = false

    var body: some View {
        let button = Button { showing = true } label: {
            Label("Start function test", systemImage: "checklist").oneLine()
        }
        Group {
            if prominent { button.prominentButton() } else { button.glassButton() }
        }
        .disabled(!model.isReady)
        .zoomSource("functiontest")
        .sheet(isPresented: $showing) { FunctionTestView(test: FunctionTest(model: model)).zoomed(from: "functiontest") }
    }
}

/// Intro, one step at a time, then a summary with the report to save. Answers are taps; typing is optional.
struct FunctionTestView: View {
    @State var test: FunctionTest
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var started = false
    @State private var document: DiagnosticsDocument?
    @State private var exporting = false
    @State private var saving = false
    @State private var restoring = false
    /// A swipe (iPhone) or the window's close button (Mac) asked to close mid-test; ask before restoring and leaving.
    @State private var confirmCancel = false

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                Group {
                    if !started { intro } else if let step = test.current { stepView(step) } else { summary }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            if started, !test.isFinished { footer }
        }
        // Swipe to close (iPhone) / close the window (Mac): at the intro nothing was sent and on the summary the test
        // is done, so it closes and restores at once; mid-test it asks first, like the hearing test and Find My Sound.
        .sheetDismissal(allowed: !started || test.isFinished) {
            confirmCancel = true
        } onDismiss: {
            // Closed by a swipe: put the earbuds back (a no-op when nothing was written).
            Task { await test.restore() }
        }
        // The setup forces dark text on its aura; the sheet gets a background that matches whatever scheme it inherits.
        .presentationBackground { SheetPageBackground() }
        .animation(.smooth, value: test.index)
        .animation(.smooth, value: started)
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: document?.fileName) { _ in }
        #if os(macOS)
        .frame(width: 460, height: 580)
        #endif
    }

    private var header: some View {
        HStack {
            Text("Function test").font(.app(.headline, weight: .bold))
            Spacer()
            Button(test.isFinished ? String(localized: "Done") : String(localized: "Cancel")) { closeTapped() }
            .glassButton()
            .disabled(test.isRunning || restoring)
            // A swipe asks here too, so the question grows out of the button that does the same.
            .confirmationDialog("Cancel the function test?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Cancel Test", role: .destructive) { finishAndClose() }
                Button("Continue Test", role: .cancel) {}
            } message: {
                Text(test.writes
                     ? String(localized: "Your answers so far are lost. FlyEQ sets the earbuds back as they were.")
                     : String(localized: "Your answers so far are lost."))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }

    /// The header button and a swipe share this: mid-test it asks, at the intro or on the summary it just leaves.
    private func closeTapped() {
        if started, !test.isFinished { confirmCancel = true } else { finishAndClose() }
    }

    private func finishAndClose() {
        Task {
            restoring = true
            await test.restore()
            dismiss()
        }
    }

    // MARK: Intro

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "checklist")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(AppColor.accent)
            Text("Help unlock these earbuds")
                .font(.app(.title2, weight: .bold))
            bullet("hand.tap", String(localized: "You start each step yourself and briefly answer what you hear. Tapping is enough, no typing needed."))
            if test.writes {
                bullet("arrow.uturn.backward", String(localized: "FlyEQ only uses commands it sends anyway, reads every change back and restores everything at the end."))
            } else {
                bullet("eye", String(localized: "These earbuds are in read-only mode: FlyEQ sends them nothing and only watches what they report."))
            }
            bullet("lock", String(localized: "Nothing is uploaded automatically. At the end you save a report and, if you like, attach it to a GitHub issue."))
            bullet("clock", String(localized: "Takes about \(max(1, test.steps.count / 3)) minutes, \(test.steps.count) steps."))
            Button("Let's go", systemImage: "play.fill") { started = true }
                .prominentButton()
                .padding(.top, 6)
        }
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.callout)).fixedSize(horizontal: false, vertical: true)
        } icon: {
            // One width for every symbol, so all texts start in one line.
            Image(systemName: symbol).foregroundStyle(AppColor.accent).frame(width: 28)
        }
    }

    // MARK: Step

    private func stepView(_ step: FunctionTest.Step) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Step \(test.index + 1) of \(test.steps.count)")
                .font(.app(.caption, weight: .demiBold))
                .foregroundStyle(.secondary)
            ProgressView(value: Double(test.index), total: Double(test.steps.count))
                .tint(AppColor.accent)
            Text(test.title(step.kind)).font(.app(.title3, weight: .bold))
            Text(test.instruction(step.kind))
                .font(.app(.callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                Task { await test.run() }
            } label: {
                HStack(spacing: 8) {
                    if step.outcome == .running { ProgressView().controlSize(.small) }
                    Text(step.outcome == .pending ? test.actionTitle(step.kind) : String(localized: "Again"))
                }
                .frame(maxWidth: .infinity)
            }
            .prominentButton()
            .disabled(step.outcome == .running)

            if step.outcome != .pending, step.outcome != .running {
                result(step)
            }
            if let q = test.question(step.kind), step.outcome == .ok || step.outcome == .info {
                VStack(alignment: .leading, spacing: 8) {
                    Text(q).font(.app(.callout, weight: .demiBold))
                    HStack(spacing: 8) {
                        answerButton(.yes, String(localized: "Yes"), step)
                        answerButton(.no, String(localized: "No"), step)
                        answerButton(.unsure, String(localized: "Not sure"), step)
                    }
                }
                .padding(.top, 4)
            }
        }
        .id(step.id)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
    }

    private func answerButton(_ a: FunctionTest.Answer, _ title: String, _ step: FunctionTest.Step) -> some View {
        Button { test.answer(a) } label: {
            Text(title).oneLine().frame(maxWidth: .infinity)
        }
            .glassButton()
            .tint(step.answer == a ? AppColor.accent : nil)
            .fontWeight(step.answer == a ? .bold : .regular)
            .overlay {
                if step.answer == a {
                    Capsule().strokeBorder(AppColor.accent, lineWidth: 2).allowsHitTesting(false)
                }
            }
    }

    private func result(_ step: FunctionTest.Step) -> some View {
        let (symbol, color, text) = Self.look(step.outcome)
        return VStack(alignment: .leading, spacing: 6) {
            Label(text, systemImage: symbol)
                .font(.app(.callout, weight: .demiBold))
                .foregroundStyle(color)
            if let detail = step.detail {
                Text(detail)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.card, in: .rect(cornerRadius: 14, style: .continuous))
    }

    static func look(_ o: FunctionTest.Outcome) -> (String, Color, String) {
        switch o {
        case .ok: ("checkmark.circle.fill", AppColor.good, String(localized: "Applied (read back)"))
        case .info: ("info.circle.fill", AppColor.accent, String(localized: "Data read"))
        case .observed: ("dot.radiowaves.left.and.right", AppColor.good, String(localized: "Reported by the earbuds"))
        case .notObserved: ("questionmark.circle", AppColor.warn, String(localized: "Nothing received"))
        case .notApplied: ("xmark.circle.fill", AppColor.low, String(localized: "Not applied"))
        case .rejected: ("xmark.octagon.fill", AppColor.low, String(localized: "Rejected"))
        case .noAnswer: ("clock.badge.questionmark", AppColor.warn, String(localized: "No answer"))
        case .blocked: ("hand.raised.fill", .secondary, String(localized: "Not sent"))
        case .skipped: ("forward.fill", .secondary, String(localized: "Skipped"))
        case .pending, .running: ("circle", .secondary, "")
        }
    }

    private var footer: some View {
        HStack {
            if let step = test.current {
                let done = step.outcome != .pending && step.outcome != .running
                Button(done ? String(localized: "Continue") : String(localized: "Skip")) {
                    test.next()
                    if test.isFinished {
                        Task {
                            restoring = true
                            await test.restore()
                            restoring = false
                        }
                    }
                }
                .glassButton()
                .disabled(step.outcome == .running)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(20)
    }

    // MARK: Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Thank you!").font(.app(.title2, weight: .bold))
            if restoring {
                Label("Restoring the previous state …", systemImage: "arrow.uturn.backward")
                    .font(.app(.callout)).foregroundStyle(.secondary)
            } else if test.writes {
                Label(test.restored ? String(localized: "Previous state restored.") : String(localized: "Not everything could be set back. Check noise control and EQ."),
                      systemImage: test.restored ? "checkmark.circle" : "exclamationmark.triangle")
                    .font(.app(.callout))
                    .foregroundStyle(test.restored ? AppColor.good : AppColor.warn)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(test.steps) { step in
                    let (symbol, color, _) = Self.look(step.outcome)
                    HStack(spacing: 8) {
                        Image(systemName: symbol).foregroundStyle(color).frame(width: 20)
                        Text(test.title(step.kind)).font(.app(.callout))
                        Spacer()
                        if let a = step.answer {
                            Text(a == .yes ? String(localized: "Yes") : a == .no ? String(localized: "No") : String(localized: "Not sure"))
                                .font(.app(.caption, weight: .demiBold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(12)
            .background(AppColor.card, in: .rect(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text("Optional").font(.app(.caption, weight: .demiBold)).foregroundStyle(.secondary)
                if let key = CloneModels.key(chipName: test.model.session.chip?.name) {
                    ModelPicker(key: key, candidates: CloneModels.candidates(chipName: test.model.session.chip?.name),
                                detected: test.model.detectedModel)
                        .padding(12)
                        .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
                }
                TextField("Model and where you bought it", text: $test.earbuds)
                    .padding(12)
                    .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
                TextField("Notes", text: $test.comment, axis: .vertical)
                    .lineLimit(2...5)
                    .padding(12)
                    .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
            }
            .textFieldStyle(.plain)

            Text("The report contains the chip, firmware, the earbuds' answers, the log and your answers. It is only saved, not sent.")
                .font(.app(.footnote))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Button {
                    saving = true
                    Task {
                        document = await model.makeDiagnostics(functionTest: test.report)
                        saving = false
                        exporting = document != nil
                    }
                } label: {
                    Label(saving ? String(localized: "Reading …") : String(localized: "Save report …"), systemImage: "square.and.arrow.down")
                        .oneLine().frame(maxWidth: .infinity)
                }
                .prominentButton()
                .disabled(saving || restoring || !model.isReady)
                Button { openURL(AppLinks.newIssue) } label: {
                    Label("Open issue", systemImage: "arrow.up.right.square").oneLine().frame(maxWidth: .infinity)
                }
                .glassButton()
            }
            .controlSize(.large)
        }
    }
}
