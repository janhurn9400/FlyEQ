import RaceKit
import SwiftUI

/// Submenu for an EQ's context menu: save it to one of the four custom slots on the buds.
struct SlotSaveMenu: View {
    @Environment(AppModel.self) private var model
    let eqID: UUID

    var body: some View {
        if !model.slots.isEmpty {
            Menu("Auf den Buds speichern", systemImage: "arrow.down.to.line") {
                ForEach(model.slots) { slot in
                    Button(model.slotTitle(slot)) { model.requestSave(eqID, to: slot.index) }
                }
                if let eq = model.customEQ(eqID), let slot = model.savedSlot(eq) {
                    Divider()
                    Button("Platz \(slot.index + 1) zurücksetzen", systemImage: "arrow.counterclockwise") {
                        model.resetSlot(slot.index)
                    }
                }
            }
            .disabled(!model.canUseSlots)
        }
    }
}

/// Actions for a slot that holds a curve from another app.
struct ForeignSlotActions: View {
    @Environment(AppModel.self) private var model
    let slot: CustomSlot

    var body: some View {
        if case .bands = slot.content {
            Button("In FlyEQ übernehmen", systemImage: "square.and.arrow.down") { model.adoptSlot(slot.index) }
                .disabled(model.customEQs.count >= 30)
        }
        Button("Platz zurücksetzen", systemImage: "arrow.counterclockwise", role: .destructive) {
            model.resetSlot(slot.index)
        }
        .disabled(!model.canUseSlots)
    }
}

/// Asks before a save replaces a curve that is not this EQ's own.
struct SlotConfirmation: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Platz überschreiben?",
            isPresented: Binding(get: { model.slotToConfirm != nil }, set: { if !$0 { model.slotToConfirm = nil } }),
            presenting: model.slotToConfirm
        ) { save in
            Button("Überschreiben", role: .destructive) { model.saveToSlot(save.eqID, save.slot) }
            Button("Abbrechen", role: .cancel) {}
        } message: { save in
            Text("Auf Platz \(save.slot + 1) liegt \(save.replaces). Er wird ersetzt.")
        }
    }
}

extension View {
    func slotConfirmation() -> some View { modifier(SlotConfirmation()) }
}

/// Small tag on an EQ that sits on a slot of the buds; explains itself as tooltip (Mac) or on tap (iPhone).
struct SlotBadge: View {
    let slot: CustomSlot
    @State private var explaining = false

    private var explanation: String {
        String(localized: "Auf Platz \(slot.index + 1) der Buds gespeichert. FlyEQ hat die Werte dort wiedererkannt und zeigt sie unter diesem Namen. Die Kurve bleibt auch ohne App auf den Buds.")
    }

    private var tag: some View {
        Label(String(localized: "Platz \(slot.index + 1)"), systemImage: "earbuds")
            .labelStyle(.titleAndIcon)
            .font(.app(.caption2, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.quaternary, in: .capsule)
            .fixedSize()
            .accessibilityHint(explanation)
    }

    var body: some View {
        #if os(iOS)
        Button { explaining = true } label: { tag }
            .buttonStyle(.plain)
            .popover(isPresented: $explaining) {
                Text(explanation)
                    .font(.app(.footnote))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 260)
                    .padding()
                    .presentationCompactAdaptation(.popover)
            }
        #else
        tag.help(explanation)
        #endif
    }
}
