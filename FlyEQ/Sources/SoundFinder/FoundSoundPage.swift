import SwiftUI
import RaceKit

/// The first page of an EQ that "Find my sound" made: the result as found, not the controls. "Adjust" in the
/// editor switches to the normal controls; this page then tells that the EQ was adjusted and can go back.
struct FoundSoundPage: View {
    @Environment(AppModel.self) private var model
    let eq: CustomEQ
    let found: FoundSound
    @State private var comparing = false
    /// The comparison was used, so its preview has to end (also when "Your sound" is the side playing last).
    @State private var compared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            hero

            EQGraph(bands: eq.bands, selected: .constant(-1), showsPoints: false) { _, _ in }
                .frame(height: 150)
                .padding(.vertical, 4)
                .animation(.smooth, value: eq.bands)

            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: 2) {
                        Text(found.names[safe: i] ?? "").font(.app(.caption, weight: .demiBold)).foregroundStyle(.secondary)
                        Text(Self.db(found.tone[safe: i] ?? 0))
                            .font(.app(.title3, weight: .bold))
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 10)
            .appGlass(.regular, in: .rect(cornerRadius: 18, style: .continuous))

            // Recorded since 2026-12-16; only for the bass/vocals/treble axes.
            if let chosen = found.chosen, found.axes == 2, chosen.contains(where: { $0 != 0 }) {
                FoundChoices(found: chosen)
            }

            Picker("Compare", selection: Binding(get: { comparing }, set: { factory in
                comparing = factory
                compared = true
                model.compareFound(eq.id, factory: factory)
            })) {
                Text("Your sound").tag(false)
                Text("Factory tuning").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(!model.canWrite)

            if model.tuningChanged(found) {
                VStack(alignment: .leading, spacing: 10) {
                    note("ear", found.tuning?.isEmpty == true
                         ? String(localized: "You found this sound without Personal Tuning; it is on now and adds to it. Find your sound again so the two fit together.")
                         : String(localized: "Personal Tuning has changed since you found this sound, so the two no longer fit together. Find your sound again with the tuning as it is now."))
                    Button("Find Again", systemImage: FoundSound.symbol) { SoundFinder.open(model) }
                        .glassButton()
                        .disabled(!model.canUseHearing)
                }
            }

            if eq.isUnchangedFind {
                note("slider.horizontal.3", String(localized: "Switch to Adjust to shape it like any other EQ. This page keeps your result."))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    note("pencil", String(localized: "You adjusted this EQ since the test. The curve above is how it sounds now; the values are what you found."))
                    Button("Back to Your Result", systemImage: "arrow.uturn.backward") { restore() }
                        .glassButton()
                }
            }
        }
        .onDisappear { if compared { model.compareFound(eq.id, factory: nil) } }
    }

    private var hero: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: FoundSound.symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(.tint, in: .rect(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("Your sound").font(.app(.title2, weight: .bold))
                Text("Found with Find My Sound on \(found.date.formatted(date: .abbreviated, time: .omitted)), built on \(model.presetName(found.base)).")
                    .font(.app(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func restore() {
        var c = eq
        c.base = found.base
        c.mode = found.mode
        if found.axes == 1 { c.tone = found.tone }
        c.bands = found.bands
        comparing = false
        compared = false
        model.compareFound(eq.id, factory: nil)
        withAnimation(.smooth) { model.updateCustom(c) }
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.app(.caption)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }

    private static func db(_ v: Double) -> String {
        v == 0 ? "0 dB" : String(format: "%+d dB", Int(v))
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
