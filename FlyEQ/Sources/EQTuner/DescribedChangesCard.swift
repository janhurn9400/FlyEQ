import RaceKit
import SwiftUI

/// What "Describe a change" did to this EQ, newest first. Every change can be switched off and on, made gentler or
/// stronger, reworded or removed (also with a swipe), on its own and at any time later.
struct DescribedChangesCard: View {
    @Environment(AppModel.self) private var model
    let eq: CustomEQ
    let log: EQChangeLog
    /// Opens the wish again to word it differently.
    let onReword: (EQChange) -> Void
    @State private var open = false

    var body: some View {
        DisclosureGroup(isExpanded: $open.animation(.smooth)) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(log.changes.reversed()) { change in
                    Divider().padding(.horizontal, 14)
                    row(change)
                        .padding(.horizontal, 14)   // the row reaches the card's edges, so its button slides in from there
                        .contentShape(.rect)
                        .rowSwipeActions {
                            Button("Remove", systemImage: "trash", role: .destructive) { model.removeDescribed(change.id, from: eq.id) }
                                .tint(.red)
                        }
                        .transition(.blurReplace)
                }
                if log.isEditedByHand(eq.bands) {
                    Text("You also changed this EQ by hand. That stays, whatever you switch off here.")
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                }
            }
            .padding(.top, 12)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath").font(.title3).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Described Changes").font(.app(.body, weight: .demiBold))
                    Text(status)
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.primary)
        }
        .disclosureGroupStyle(CardDisclosure())
        .animation(.smooth, value: log)
        .padding(.vertical, 12)
        .background(AppColor.card)
        .clipShape(.rect(cornerRadius: 18))
    }

    private var status: String {
        let on = log.changes.filter(\.isOn).count, all = log.changes.count
        return on == all ? String(localized: "\(all) in this EQ") : String(localized: "\(on) of \(all) switched on")
    }

    private func row(_ change: EQChange) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { change.isOn }, set: { on in edit(change.id) { $0.isOn = on } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("“\(change.text)”")
                        .font(.app(.callout, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(change.edits.map { EQTunerCopy.phrase($0, de: change.german) }.joined(separator: " · "))
                        .font(.app(.footnote))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .opacity(change.isOn ? 1 : 0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            HStack(spacing: 12) {
                Stepper(onIncrement: change.strength >= EQChange.strengthRange.upperBound - 0.01 ? nil : { nudge(change, 1.25) },
                        onDecrement: change.strength <= EQChange.strengthRange.lowerBound + 0.01 ? nil : { nudge(change, 0.8) }) {
                    HStack(spacing: 6) {
                        Text("Strength").foregroundStyle(.secondary)
                        Text("\(Int((change.strength * 100).rounded())) %")
                            .monospacedDigit()
                            .contentTransition(.numericText(value: change.strength))
                    }
                    .font(.app(.footnote))
                }
                .disabled(!change.isOn)
                .sensoryFeedback(.selection, trigger: change.strength)
                #if os(macOS)
                Spacer(minLength: 0)   // the Mac's stepper is only as wide as its label
                #endif
                Menu {
                    Button("Edit Wish", systemImage: "pencil") { onReword(change) }
                    Button("Remove", systemImage: "trash", role: .destructive) { model.removeDescribed(change.id, from: eq.id) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(.rect)
                }
                .menuIndicator(.hidden)
                .buttonStyle(.borderless)
                .fixedSize()
                .accessibilityLabel("More")
            }
        }
        .animation(.smooth, value: change)
    }

    private func nudge(_ change: EQChange, _ factor: Double) {
        let range = EQChange.strengthRange
        edit(change.id) { $0.strength = min(range.upperBound, max(range.lowerBound, $0.strength * factor)) }
    }

    private func edit(_ change: UUID, _ apply: (inout EQChange) -> Void) {
        model.editDescribed(eq.id) { list in
            guard let i = list.firstIndex(where: { $0.id == change }) else { return }
            apply(&list[i])
        }
    }
}

/// The system's disclosure group with its arrow on the right, like the card above it: on the Mac the standard one hangs
/// it in the left margin, onto the symbol.
private struct CardDisclosure: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.smooth) { configuration.isExpanded.toggle() } } label: {
                HStack {
                    configuration.label
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 14)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? Text("Expanded") : Text("Collapsed"))
            if configuration.isExpanded { configuration.content.transition(.blurReplace) }
        }
    }
}

extension CustomEQ {
    /// Changes the described changes and the curve with them. With all of them off, the way of editing the EQ had
    /// before the first one comes back too. `room`: Clean Bass is on, "more bass" fills in next to the bass peak first.
    mutating func updateChanges(room: BassRoom? = nil, _ change: (inout [EQChange]) -> Void) {
        var log = changes ?? EQChangeLog(origin: bands)
        if changes == nil { modeBeforeChanges = mode }
        bands = log.update(bands, room: room, change)
        mode = !log.hasActive && bands == log.origin ? modeBeforeChanges ?? .parametric : .parametric
        changes = log.changes.isEmpty ? nil : log
        if changes == nil { modeBeforeChanges = nil }
    }
}

extension AppModel {
    /// Edits the described changes of an EQ; stored and, while it plays, heard at once.
    func editDescribed(_ id: UUID, _ change: (inout [EQChange]) -> Void) {
        guard var eq = customEQ(id) else { return }
        eq.updateChanges(room: bassRoom(base: eq.base), change)
        updateCustom(eq)
    }

    func removeDescribed(_ change: UUID, from id: UUID) {
        guard let before = customEQ(id) else { return }
        editDescribed(id) { $0.removeAll { $0.id == change } }
        offerUndoDescribed(String(localized: "Change removed"), before)
    }

    /// Ten seconds to take back what a wish just did to an EQ. Anything else the user does to the EQ meanwhile ends
    /// the offer, so an undo never throws away newer work.
    func offerUndoDescribed(_ title: String, _ before: CustomEQ) {
        guard let after = customEQ(before.id) else { return }
        offerUndo(title) { [weak self] in
            guard let self, let now = self.customEQ(before.id), now.bands == after.bands else { return }
            var old = before
            old.slotBands = now.slotBands; old.slotSource = now.slotSource; old.slotBase = now.slotBase
            old.slotHearing = now.slotHearing; old.slotLimit = now.slotLimit; old.slotCoef = now.slotCoef
            self.updateCustom(old)
        }
        undoWatches = (before.id, after.bands)
    }
}
