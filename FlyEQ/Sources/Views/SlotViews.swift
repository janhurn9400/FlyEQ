import RaceKit
import SwiftUI

/// The buds icon next to an own EQ: on the buds, outdated there, or only in the app. Tapping writes or updates it;
/// the explanation shows as tooltip (Mac) or, for a saved EQ, on tap (iPhone).
struct BudsStatusButton: View {
    @Environment(AppModel.self) private var model
    let eq: CustomEQ
    @State private var explaining = false

    private var state: AppModel.BudsState { model.budsState(eq) }

    private var symbol: String {
        switch state {
        case .saved: "earbuds"
        case .outdated: "arrow.triangle.2.circlepath"
        default: model.slotsFull ? "arrow.up.arrow.down" : "arrow.down.to.line"
        }
    }

    private var explanation: String {
        switch state {
        case .saved(let n):
            String(localized: "Auf den Buds gespeichert (Platz \(n + 1)). Der EQ klingt auch ohne App und nach einem Neustart der Buds so.")
        case .outdated:
            String(localized: "Auf den Buds liegt eine ältere Version. Tippen, um sie zu aktualisieren.")
        case .saving:
            String(localized: "Wird auf die Buds geschrieben …")
        default:
            model.slotsFull
                ? String(localized: "Nur in der App: läuft nur, solange FlyEQ verbunden ist. Tippen, um ihn mit einem EQ auf den Buds zu tauschen.")
                : String(localized: "Nur in der App: läuft nur, solange FlyEQ verbunden ist. Tippen, um ihn auf die Buds zu schreiben.")
        }
    }

    var body: some View {
        switch state {
        case .unknown:
            EmptyView()
        case .saving:
            ProgressView().controlSize(.small).help(explanation)
        case .saved:
            #if os(iOS)
            Button { explaining = true } label: { icon }
                .buttonStyle(.plain)
                .popover(isPresented: $explaining) {
                    Text(explanation)
                        .font(.app(.footnote))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 260)
                        .padding()
                        .presentationCompactAdaptation(.popover)
                }
                .accessibilityLabel(Text(explanation))
            #else
            icon.help(explanation)
            #endif
        case .appOnly, .outdated:
            Button { model.writeToBuds(eq.id) } label: { icon }
                .buttonStyle(.plain)
                .disabled(!model.canUseSlots)
                .help(explanation)
                .accessibilityLabel(Text(explanation))
        }
    }

    private var icon: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(state == .appOnly ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            .frame(width: 22, height: 22)
            .contentShape(.rect)
    }
}

/// Context-menu entry matching the icon.
struct WriteToBudsButton: View {
    @Environment(AppModel.self) private var model
    let eq: CustomEQ

    var body: some View {
        switch model.budsState(eq) {
        case .appOnly:
            Button(model.slotsFull ? "Mit EQ auf den Buds tauschen …" : "Auf die Buds schreiben",
                   systemImage: model.slotsFull ? "arrow.up.arrow.down" : "arrow.down.to.line") { model.writeToBuds(eq.id) }
                .disabled(!model.canUseSlots)
        case .outdated:
            Button("Auf den Buds aktualisieren", systemImage: "arrow.triangle.2.circlepath") { model.writeToBuds(eq.id) }
                .disabled(!model.canUseSlots)
        default:
            EmptyView()
        }
    }
}

/// "Write the new EQ to the buds?" and, when all four slots are taken, which one to replace.
private struct BudsDialogs: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                Text("„\(model.budsPrompt.flatMap { model.customEQ($0)?.name } ?? "")“ auf die Buds schreiben?"),
                isPresented: Binding(get: { model.budsPrompt != nil }, set: { if !$0 { model.budsPrompt = nil } }),
                titleVisibility: .visible,
                presenting: model.budsPrompt
            ) { id in
                Button("Auf die Buds schreiben") {
                    // Let this dialog close first: writing may need the next one (all slots taken).
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        model.writeToBuds(id)
                    }
                }
                Button("Nur in der App (zum Ausprobieren)", role: .cancel) {}
            } message: { _ in
                Text("Auf den Buds klingt er auch ohne App und nach einem Neustart so. Sonst bleibt er unter „Nur in der App“; du kannst ihn jederzeit über das Symbol daneben auf die Buds holen.")
            }
            .background {
                Color.clear.confirmationDialog(
                    "Mit welchem EQ auf den Buds tauschen?",
                    isPresented: Binding(get: { model.slotChoice != nil }, set: { if !$0 { model.slotChoice = nil } }),
                    titleVisibility: .visible,
                    presenting: model.slotChoice
                ) { choice in
                    ForEach(model.slots) { slot in
                        Button(model.slotDescription(slot), role: .destructive) { model.saveToSlot(choice.eqID, slot.index) }
                    }
                    Button("Nur in der App lassen", role: .cancel) {}
                } message: { _ in
                    Text("Auf den Buds ist Platz für 4 EQs. Der getauschte EQ bleibt in der App unter „Nur in der App“. Ein EQ einer anderen App ist danach weg.")
                }
            }
    }
}

extension View {
    func budsDialogs() -> some View { modifier(BudsDialogs()) }
}
