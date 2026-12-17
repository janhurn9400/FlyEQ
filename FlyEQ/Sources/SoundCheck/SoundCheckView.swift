import RaceKit
import SwiftUI

/// Sound check: test signals to hear what the earbuds do. A left/centre/right chime for balance, noise for noise
/// cancellation, transparency and the ear-tip seal, a sweep and single tones for the EQ. Only plays audio; nothing
/// is sent to the earbuds. Ported from AirReps Studio's sound check (MIT).
struct SoundCheckView: View {
    @Environment(AppModel.self) private var model
    @State private var player = SoundCheckPlayer()
    var onClose: (() -> Void)?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Slider(value: $player.volume, in: 0...1)
                        .frame(maxWidth: 220)
                } label: {
                    Label("Volume", systemImage: "speaker.wave.2.fill")
                }
                if !SystemVolume.isBluetoothOutput {
                    Label("The sound is not going to Bluetooth headphones.", systemImage: "exclamationmark.triangle.fill")
                        .font(.app(.footnote))
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("Test sounds for your ears, played quietly. Nothing is changed on the earbuds: you hear them with the EQ and noise control that are on now.")
            }

            Section {
                HStack(spacing: 8) {
                    ForEach(SoundCheck.Channel.allCases, id: \.self) { channel in
                        chip(Self.title(channel), active: isActive(channel)) { player.toggle(.chime(channel)) }
                    }
                }
                Button { player.toggle(.balanceSequence(.left)) } label: {
                    Label("Play Left, Centre, Right", systemImage: "arrow.left.and.right")
                }
            } header: {
                Text("Balance")
            } footer: {
                Text("The same chime on each side. If one side sounds quieter or duller, check the fit of that earbud.")
            }

            Section {
                ForEach(SoundCheck.Noise.allCases, id: \.self) { noise in
                    Button { player.toggle(.noise(noise)) } label: {
                        row(Self.title(noise), Self.detail(noise), active: player.playing == .noise(noise))
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Noise")
            } footer: {
                Text("Switch noise control while the noise plays to hear how much it removes or lets through.")
            }

            Section {
                Button { player.toggle(.sweep) } label: {
                    row(String(localized: "Sweep 20 Hz – 20 kHz"),
                        player.sweepHz.map { Self.hz($0) } ?? String(localized: "From the deepest bass to the highest treble in 12 seconds"),
                        active: player.playing == .sweep)
                }
                .buttonStyle(.plain)
                ForEach(SoundCheck.tones, id: \.self) { tone in
                    Button { player.toggle(.tone(tone.hz)) } label: {
                        row(Self.hz(tone.hz), Self.detail(tone.hz), active: player.playing == .tone(tone.hz))
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Frequencies")
            } footer: {
                Text("Where the sweep gets quiet or rattles, the EQ or the seal is worth a look.")
            }
        }
        .formStyle(.grouped)
        .auraPage()
        .navigationTitle("Sound Check")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .cancellationAction) { Button("Done", action: onClose) }
            }
        }
        .onDisappear { player.shutDown() }
    }

    private func isActive(_ channel: SoundCheck.Channel) -> Bool {
        player.playing == .chime(channel) || player.playing == .balanceSequence(channel)
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.app(.callout, weight: .demiBold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderless)
        .background(active ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12),
                    in: .rect(cornerRadius: 10, style: .continuous))
        .animation(.smooth(duration: 0.2), value: active)
    }

    private func row(_ title: String, _ detail: String, active: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                Text(detail).font(.app(.footnote)).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Image(systemName: active ? "stop.circle.fill" : "play.circle")
                .font(.title2)
                .foregroundStyle(active ? Color.accentColor : .secondary)
                .contentTransition(.symbolEffect(.replace))
        }
        .contentShape(.rect)
    }

    static func title(_ c: SoundCheck.Channel) -> String {
        switch c {
        case .left: String(localized: "Left")
        case .center: String(localized: "Centre")
        case .right: String(localized: "Right")
        }
    }

    static func title(_ n: SoundCheck.Noise) -> String {
        switch n {
        case .cabin: String(localized: "Aircraft Cabin")
        case .cafe: String(localized: "Café and Street")
        case .white: String(localized: "White Noise")
        }
    }

    static func detail(_ n: SoundCheck.Noise) -> String {
        switch n {
        case .cabin: String(localized: "Low rumble: noise cancellation should remove most of it")
        case .cafe: String(localized: "Voices and bustle: transparency should let it through")
        case .white: String(localized: "Full range: for the ear-tip seal and left/right balance")
        }
    }

    static func detail(_ hz: Double) -> String {
        switch hz {
        case ..<60: String(localized: "Deep bass: barely audible without a good seal")
        case ..<500: String(localized: "Punch and warmth")
        case ..<2000: String(localized: "Voices: should sound the same on both sides")
        case ..<8000: String(localized: "Presence and sharpness")
        default: String(localized: "Air: often quieter, that is normal")
        }
    }

    static func hz(_ hz: Double) -> String {
        hz >= 1000 ? "\((hz / 1000).formatted(.number.precision(.fractionLength(hz >= 10_000 ? 0 : 1)))) kHz"
            : "\(Int(hz.rounded())) Hz"
    }
}
