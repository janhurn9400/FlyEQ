import RaceKit
import SwiftUI

/// Opens the guided function test.
struct FunctionTestButton: View {
    @Environment(AppModel.self) private var model
    var prominent = true
    @State private var showing = false

    var body: some View {
        let button = Button { showing = true } label: {
            Label("Funktionstest starten", systemImage: "checklist").oneLine()
        }
        Group {
            if prominent { button.buttonStyle(.glassProminent) } else { button.glassButton() }
        }
        .disabled(!model.isReady)
        .sheet(isPresented: $showing) { FunctionTestView(test: FunctionTest(model: model)) }
    }
}

/// Intro, one step at a time, then a summary with the report to save. Answers are taps; typing is optional.
struct FunctionTestView: View {
    @State var test: FunctionTest
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    @State private var started = false
    @State private var document: DiagnosticsDocument?
    @State private var exporting = false
    @State private var saving = false
    @State private var restoring = false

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
        .interactiveDismissDisabled()
        // The setup forces dark text on its aura; the sheet gets a background that matches whatever scheme it inherits.
        .presentationBackground(scheme == .dark ? Color(red: 0.09, green: 0.09, blue: 0.12) : Color(red: 0.96, green: 0.96, blue: 0.98))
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
            Text("Funktionstest").font(.app(.headline, weight: .bold))
            Spacer()
            Button(test.isFinished ? String(localized: "Fertig") : String(localized: "Abbrechen")) {
                Task {
                    restoring = true
                    await test.restore()
                    dismiss()
                }
            }
            .glassButton()
            .disabled(test.isRunning || restoring)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }

    // MARK: Intro

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "checklist")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(AppColor.accent)
            Text("Hilf mit, diese Earbuds freizuschalten")
                .font(.app(.title2, weight: .bold))
            bullet("hand.tap", String(localized: "Du startest jeden Schritt selbst und beantwortest kurz, was du hörst. Tippen genügt, schreiben musst du nichts."))
            if test.writes {
                bullet("arrow.uturn.backward", String(localized: "FlyEQ nutzt nur Befehle, die es auch sonst sendet, liest jede Änderung zurück und stellt am Ende alles wieder her."))
            } else {
                bullet("eye", String(localized: "Diese Earbuds sind im Nur-lesen-Modus: FlyEQ sendet ihnen nichts und beobachtet nur, was sie melden."))
            }
            bullet("lock", String(localized: "Nichts wird automatisch hochgeladen. Am Ende speicherst du einen Bericht und hängst ihn, wenn du willst, an ein GitHub-Issue."))
            bullet("clock", String(localized: "Dauer: etwa \(max(1, test.steps.count / 3)) Minuten, \(test.steps.count) Schritte."))
            Button("Los geht's", systemImage: "play.fill") { started = true }
                .buttonStyle(.glassProminent)
                .padding(.top, 6)
        }
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.callout)).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(AppColor.accent)
        }
    }

    // MARK: Step

    private func stepView(_ step: FunctionTest.Step) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Schritt \(test.index + 1) von \(test.steps.count)")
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
                    Text(step.outcome == .pending ? test.actionTitle(step.kind) : String(localized: "Nochmal"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .disabled(step.outcome == .running)

            if step.outcome != .pending, step.outcome != .running {
                result(step)
            }
            if let q = test.question(step.kind), step.outcome == .ok || step.outcome == .info {
                VStack(alignment: .leading, spacing: 8) {
                    Text(q).font(.app(.callout, weight: .demiBold))
                    HStack(spacing: 8) {
                        answerButton(.yes, String(localized: "Ja"), step)
                        answerButton(.no, String(localized: "Nein"), step)
                        answerButton(.unsure, String(localized: "Weiß nicht"), step)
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
        case .ok: ("checkmark.circle.fill", AppColor.good, String(localized: "Übernommen (zurückgelesen)"))
        case .info: ("info.circle.fill", AppColor.accent, String(localized: "Gelesen"))
        case .observed: ("dot.radiowaves.left.and.right", AppColor.good, String(localized: "Von den Earbuds gemeldet"))
        case .notObserved: ("questionmark.circle", AppColor.warn, String(localized: "Keine Meldung empfangen"))
        case .notApplied: ("xmark.circle.fill", AppColor.low, String(localized: "Nicht übernommen"))
        case .rejected: ("xmark.octagon.fill", AppColor.low, String(localized: "Abgelehnt"))
        case .noAnswer: ("clock.badge.questionmark", AppColor.warn, String(localized: "Keine Antwort"))
        case .blocked: ("hand.raised.fill", .secondary, String(localized: "Nicht gesendet"))
        case .skipped: ("forward.fill", .secondary, String(localized: "Übersprungen"))
        case .pending, .running: ("circle", .secondary, "")
        }
    }

    private var footer: some View {
        HStack {
            if let step = test.current {
                let done = step.outcome != .pending && step.outcome != .running
                Button(done ? String(localized: "Weiter") : String(localized: "Überspringen")) {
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
            Text("Danke!").font(.app(.title2, weight: .bold))
            if restoring {
                Label("Stelle den vorherigen Zustand wieder her …", systemImage: "arrow.uturn.backward")
                    .font(.app(.callout)).foregroundStyle(.secondary)
            } else if test.writes {
                Label(test.restored ? String(localized: "Vorheriger Zustand wiederhergestellt.") : String(localized: "Nicht alles ließ sich zurückstellen. Prüfe Noise Control und EQ."),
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
                            Text(a == .yes ? String(localized: "Ja") : a == .no ? String(localized: "Nein") : String(localized: "Weiß nicht"))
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
                    ModelPicker(key: key, candidates: CloneModels.candidates(chipName: test.model.session.chip?.name))
                        .padding(12)
                        .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
                }
                TextField("Modell und Kaufquelle", text: $test.earbuds)
                    .padding(12)
                    .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
                TextField("Anmerkungen", text: $test.comment, axis: .vertical)
                    .lineLimit(2...5)
                    .padding(12)
                    .background(AppColor.card, in: .rect(cornerRadius: 12, style: .continuous))
            }
            .textFieldStyle(.plain)

            Text("Der Bericht enthält Chip, Firmware, die Antworten der Earbuds, das Log und deine Antworten. Er wird nur gespeichert, nicht gesendet.")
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
                    Label(saving ? String(localized: "Wird gelesen …") : String(localized: "Bericht speichern …"), systemImage: "square.and.arrow.down")
                        .oneLine().frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(saving || restoring || !model.isReady)
                Button { openURL(AppLinks.newIssue) } label: {
                    Label("Issue öffnen", systemImage: "arrow.up.right.square").oneLine().frame(maxWidth: .infinity)
                }
                .glassButton()
            }
            .controlSize(.large)
        }
    }
}
