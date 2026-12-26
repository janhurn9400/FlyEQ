import RaceKit
import SwiftUI

/// The write-up of the Max V3 TB's bass: cause, tests, wrong turns, risks.
enum LimiterAnalysis {
    static let url = URL(string: "https://github.com/janhurn9400/FlyEQ/blob/main/docs/max-v3-bass.md")!
}

/// All 960 bytes of the headphones' music limiter (`0xE106`) as they were read, in a box to scroll through, and a
/// second tab with what the write would make of them. The bytes that change are coloured; a tap says what they do.
struct LimiterDataPanel: View {
    let reading: MusicLimiterReading
    @State private var secondCup = false
    /// The other version instead of what is on the headphones.
    @State private var showsOther = false
    #if DEBUG
    var sampleVersions: (original: [UInt8], fixed: [UInt8])?
    #endif

    private var value: [UInt8] { secondCup ? reading.partner ?? reading.agent : reading.agent }

    private var versions: (original: [UInt8], fixed: [UInt8])? {
        #if DEBUG
        if let sampleVersions { return sampleVersions }
        #endif
        return MusicLimiterFix.versions(of: value)
    }

    private var holdsFix: Bool { versions.map { $0.fixed == value } ?? false }
    private var showsFix: Bool { holdsFix != showsOther }

    private var shown: [UInt8] {
        guard let versions else { return value }
        return showsFix ? versions.fixed : versions.original
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if versions != nil {
                Picker("Version", selection: $showsOther.animation(.smooth)) {
                    Text("On the Headphones").tag(false)
                    Text(holdsFix ? "Factory Values" : "With Bass Fix").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            ScrollView {
                HexBytes(value: shown, other: versions, fixed: showsFix)
            }
            .frame(height: 250)
            .background(AppColor.card, in: .rect(cornerRadius: 14, style: .continuous))
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            if reading.partner != nil {
                Picker("Ear Cup", selection: $secondCup) {
                    Text("Connected Cup").tag(false)
                    Text("Other Cup").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Group {
                if versions == nil {
                    Text("Unknown data: FlyEQ only shows it and changes nothing.")
                } else {
                    Text(showsOther ? "Calculated, not on the headphones. 16 of \(value.count) bytes change: tap a coloured one."
                                    : "Read from your headphones. 16 of \(value.count) bytes would change: tap a coloured one.")
                }
            }
            .font(.app(.footnote))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        // After a write the tabs start again with what the headphones hold.
        .onChange(of: reading) { showsOther = false }
    }
}

/// The bytes in rows with their address, in groups of four (the size of one level).
private struct HexBytes: View {
    let value: [UInt8]
    let other: (original: [UInt8], fixed: [UInt8])?
    let fixed: Bool

    #if os(iOS)
    private static let columns = 8
    #else
    private static let columns = 16
    #endif

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 3) {
            ForEach(Array(stride(from: 0, to: value.count, by: Self.columns)), id: \.self) { row in
                HStack(spacing: 10) {
                    Text(verbatim: String(format: "%03X", row))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                    ForEach(Array(stride(from: row, to: min(row + Self.columns, value.count), by: 4)), id: \.self) { at in
                        let bytes = Array(value[at..<min(at + 4, value.count)])
                        if let other, let field = MusicLimiterFix.fields.first(where: { $0.offset == at }) {
                            LevelBytes(field: field, bytes: bytes, original: other.original, changed: other.fixed, fixed: fixed)
                        } else {
                            HexGroup(bytes: bytes).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .font(.system(.footnote, design: .monospaced))
        // One look on every phone: larger text would break the rows.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

private struct HexGroup: View {
    let bytes: [UInt8]

    var body: some View {
        Text(verbatim: bytes.map { String(format: "%02X", $0) }.joined(separator: " "))
            .fixedSize()
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
    }
}

/// One level the fix changes: coloured, with its explanation in a popover (Liquid Glass from iOS 26 / macOS 26).
private struct LevelBytes: View {
    let field: MusicLimiterFix.Field
    let bytes: [UInt8]
    let original: [UInt8]
    let changed: [UInt8]
    let fixed: Bool
    @State private var explains = false

    private var color: Color { fixed ? AppColor.good : AppColor.warn }

    private func level(_ value: [UInt8]) -> String {
        let db = field.levelDB(in: value) ?? 0
        return db.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .automatic)) + " dB"
    }

    var body: some View {
        Button { explains = true } label: {
            HexGroup(bytes: bytes)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .background(color.opacity(explains ? 0.55 : 0.3), in: .rect(cornerRadius: 7, style: .continuous))
                .contentTransition(.numericText())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(title): \(level(original)) becomes \(level(changed))"))
        .popover(isPresented: $explains) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.app(.subheadline, weight: .demiBold))
                Text(verbatim: "\(level(original))  →  \(level(changed))")
                    .font(.app(.title3, weight: .demiBold))
                    .monospacedDigit()
                Text(explanation)
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                Text(verbatim: "0x\(String(format: "%02X", field.offset))  \(hex(original))  →  \(hex(changed))")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 270, alignment: .leading)
            .padding(16)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func hex(_ value: [UInt8]) -> String {
        value[field.bytes].map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    private var title: String {
        switch field.role {
        case .threshold: String(localized: "Threshold")
        case .output: String(localized: "Highest Level")
        case .undecoded: String(localized: "Another Level")
        }
    }

    private var explanation: LocalizedStringKey {
        switch field.role {
        case .threshold: "From this level on the limiter works. With the fix it only does so at full scale, the loudest a digital signal can be."
        case .output: "The loudest the limiter lets music through. With the fix that is full scale, so loud bass no longer pulls the whole song down."
        case .undecoded: "Belongs to the same limiter; what exactly it does is not decoded. The fix raises it along with the others."
        }
    }
}

#if DEBUG
/// `-showLimiterData`: the byte view on made-up data with the real limits, one cup with and one without the fix.
struct LimiterDataDemo: View {
    private static let original: [UInt8] = {
        var v = (0..<960).map { UInt8(truncatingIfNeeded: $0 * 37 % 251) }
        v[0] = 1
        v.replaceSubrange(0x44..<0x54, with: [0xCF, 0xAC, 0x7F, 0x04, 0xE9, 0x8F, 0xA4, 0x00, 0x48, 0x88, 0x51, 0x00, 0xCF, 0xAC, 0x7F, 0x04])
        return v
    }()
    private static let fixed: [UInt8] = {
        var v = original
        v.replaceSubrange(0x44..<0x54, with: (0..<4).flatMap { _ in [0, 0, 0, 8] as [UInt8] })
        return v
    }()

    var body: some View {
        LimiterDataPanel(reading: MusicLimiterReading(agent: Self.fixed, partner: Self.original),
                         sampleVersions: (Self.original, Self.fixed))
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
    }
}
#endif
