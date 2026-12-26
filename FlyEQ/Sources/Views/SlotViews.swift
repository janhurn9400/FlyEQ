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
        case .saved: model.budsSymbol
        case .outdated: "arrow.triangle.2.circlepath"
        default: model.slotsFull ? "arrow.up.arrow.down" : "arrow.down.to.line"
        }
    }

    private var explanation: String {
        switch state {
        case .saved(let n):
            String(localized: "Saved on the earbuds (slot \(n + 1)). The EQ sounds like this even without the app and after the earbuds restart.")
        case .outdated:
            String(localized: "The earbuds hold an older version. Tap to update it.")
        case .saving:
            String(localized: "Writing to the earbuds …")
        default:
            model.slotsFull
                ? String(localized: "Only in the app: plays only while FlyEQ is connected. Tap to swap it with an EQ on the earbuds.")
                : String(localized: "Only in the app: plays only while FlyEQ is connected. Tap to write it to the earbuds.")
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
            Button(model.slotsFull ? "Swap with EQ on Earbuds …" : "Write to Earbuds",
                   systemImage: model.slotsFull ? "arrow.up.arrow.down" : "arrow.down.to.line") { model.writeToBuds(eq.id) }
                .disabled(!model.canUseSlots)
        case .outdated:
            Button("Update on Earbuds", systemImage: "arrow.triangle.2.circlepath") { model.writeToBuds(eq.id) }
                .disabled(!model.canUseSlots)
        default:
            EmptyView()
        }
    }
}

/// When all four slots are taken: which one to replace.
private struct BudsDialogs: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Swap with Which EQ on the Earbuds?",
            isPresented: Binding(get: { model.slotChoice != nil }, set: { if !$0 { model.slotChoice = nil } }),
            titleVisibility: .visible,
            presenting: model.slotChoice
        ) { choice in
            ForEach(model.slots) { slot in
                Button(model.slotDescription(slot), role: .destructive) { model.saveToSlot(choice.eqID, slot.index) }
            }
            Button("Keep Only in the App", role: .cancel) {}
        } message: { _ in
            Text("The earbuds have room for 4 EQs. The swapped EQ stays in the app under “Only in the App”. An EQ from another app will be gone.")
        }
    }
}

extension View {
    func budsDialogs() -> some View { modifier(BudsDialogs()) }
}
