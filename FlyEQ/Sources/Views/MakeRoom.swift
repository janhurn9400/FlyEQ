import RaceKit
import SwiftUI

/// The list is full (`AppModel.maxEQs`) and something new should be saved (a found sound, an imported preset):
/// instead of a greyed-out button, the user picks one EQ to delete and the new one is saved in its place. Whatever
/// was about to be saved stays open until then, so nothing is lost by hitting the limit.
struct MakeRoomView: View {
    @Environment(AppModel.self) private var model
    let onCancel: () -> Void
    let onSave: () -> Void
    @State private var pick: UUID?

    /// EQs only in the app first: deleting those does not touch the earbuds.
    private var candidates: [CustomEQ] { model.appOnlyEQs + model.budsEQs }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Make Room")
                    .font(.app(.title2, weight: .bold))
                // More than one only with a list from before the limit.
                let need = model.customEQs.count - AppModel.maxEQs + 1
                Text(need > 1
                     ? String(localized: "FlyEQ keeps up to \(AppModel.maxEQs) EQs. Delete \(need) more, one at a time, to save the new EQ.")
                     : String(localized: "FlyEQ keeps up to \(AppModel.maxEQs) EQs. Choose one to delete and the new EQ is saved in its place."))
                    .font(.app(.subheadline))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(candidates) { eq in row(eq) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 10) {
                Button("Cancel") { onCancel() }
                    .glassButton()
                Spacer(minLength: 0)
                Button("Delete and Save", systemImage: "trash", role: .destructive) {
                    guard let pick else { return }
                    withAnimation(.smooth) { model.deleteCustom(pick, undoable: false) }
                    self.pick = nil
                    // A list from before the limit can hold more: the sheet stays until there is room.
                    if model.canAddEQ { onSave() }
                }
                .prominentButton()
                .tint(.red)
                .disabled(pick == nil)
            }
            .controlSize(.large)
        }
        .padding(20)
    }

    private func row(_ eq: CustomEQ) -> some View {
        let selected = pick == eq.id
        let playing = model.eqChoice == .custom(eq.id)
        let onBuds = model.isOnBuds(eq)
        return Button {
            withAnimation(.snappy) { pick = eq.id }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? AnyShapeStyle(.red) : AnyShapeStyle(.tertiary))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    Text(eq.name).font(.app(.body)).lineLimit(1)
                    if playing || onBuds {
                        Text(playing ? String(localized: "Playing now") : model.canUseSlots ? String(localized: "On the earbuds: its slot is freed")
                             : String(localized: "Also on the earbuds: it stays there while they are not connected"))
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                MiniCurve(response: AirohaPEQ.responseDB(eq.bands, at: PEQFit.grid), centered: false)
                    .stroke(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .frame(width: 50, height: 20)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(selected ? AnyShapeStyle(Color.red.opacity(0.12)) : AnyShapeStyle(.clear),
                        in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#if os(macOS)
/// "New EQ" in the Mac menu with the list full: a page over the bubble, a sheet in the menu's own window (that one
/// scrolls, so a page over its top could be out of sight).
struct MakeRoomInMenu: ViewModifier {
    @Binding var isPresented: Bool
    let inWindow: Bool
    let save: () -> Void

    func body(content: Content) -> some View {
        if inWindow {
            content.sheet(isPresented: $isPresented) {
                MakeRoomView { isPresented = false } onSave: {
                    isPresented = false
                    save()
                }
                .frame(width: 400, height: 460)
            }
        } else {
            content.makeRoom($isPresented, save: save)
        }
    }
}
#endif

extension View {
    /// Shows `MakeRoomView` while `isPresented`; `save` runs after the chosen EQ is deleted. A sheet on iOS; on the
    /// Mac a page over the content, because the menu bubble is a borderless panel that does not host sheets.
    func makeRoom(_ isPresented: Binding<Bool>, save: @escaping () -> Void) -> some View {
        modifier(MakeRoomModifier(isPresented: isPresented, save: save))
    }
}

private struct MakeRoomModifier: ViewModifier {
    @Binding var isPresented: Bool
    let save: () -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.sheet(isPresented: $isPresented) {
            MakeRoomView { isPresented = false } onSave: {
                isPresented = false
                save()
            }
            .presentationDetents([.medium, .large])
        }
        #else
        content
            .overlay {
                if isPresented {
                    MakeRoomView { isPresented = false } onSave: {
                        isPresented = false
                        save()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(.regularMaterial)
                    .transition(.opacity)
                }
            }
            .animation(.smooth(duration: 0.25), value: isPresented)
        #endif
    }
}
