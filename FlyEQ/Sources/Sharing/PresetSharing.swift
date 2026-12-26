import CoreTransferable
import ImageIO
import RaceKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - CustomEQ ↔ SharedPreset

extension CustomEQ {
    /// The theme the share card uses: the chosen one, else a stable pick from the id.
    var effectiveTheme: Int {
        theme ?? Int(id.uuid.0 % UInt8(SharedPreset.auraThemeCount))
    }

    /// Only parameters of the active editing mode go into the preset, so it opens in the same mode.
    /// As a shared preset; `origin` says which earbuds it was made on (only for presets shared with others).
    func shared(author: String?, origin: SharedPreset.Origin? = nil) -> SharedPreset {
        let curve: SharedPreset.Curve = switch mode {
        case .basic: .basic(tone.map { Int($0.rounded()) })
        // The shared 10-band format holds whole dB only; typed decimals travel as the same bands in parametric form.
        case .graphic where bands.contains { $0.gain != $0.gain.rounded() }: .parametric(bands)
        case .graphic: .graphic(bands.map { Int($0.gain) })
        case .parametric: .parametric(bands)
        }
        return SharedPreset(name: name, author: author, base: base?.rawValue, curve: curve, theme: effectiveTheme, origin: origin)
    }

    init(_ p: SharedPreset) {
        let base = p.base.flatMap(EQPreset.init(rawValue:))
        switch p.curve {
        case .basic(let tone):
            let t = tone.map(Double.init)
            self.init(name: p.name, bands: ToneEQ.bands(t), mode: .basic, tone: t, base: base)
        case .graphic(let gains):
            self.init(name: p.name, bands: GraphicEQ.bands(gains.map(Double.init)), mode: .graphic, base: base)
        case .parametric(let bands):
            self.init(name: p.name, bands: bands, mode: .parametric, base: base)
        }
        theme = p.theme
        self = sanitized
    }
}

extension SharedPreset {
    var modeTitle: String {
        switch curve {
        case .basic: EQMode.basic.title
        case .graphic: EQMode.graphic.title
        case .parametric(let b): String(localized: "\(EQMode.parametric.title) · \(b.count) bands")
        }
    }

    /// English labels for everything that leaves the app (image), since presets are shared internationally.
    var posterModeTitle: String {
        switch curve {
        case .basic: "Basic"
        case .graphic: "10-Band"
        case .parametric(let b): "Parametric · \(b.count) \(b.count == 1 ? "band" : "bands")"
        }
    }

    var posterBaseTitle: String { base.flatMap(EQPreset.init(rawValue:))?.displayName ?? "Flat" }

    var baseTitle: String { base.flatMap(EQPreset.init(rawValue:))?.displayName ?? String(localized: "Flat") }

    /// The bands as the editor builds them (for the curve on the card).
    var displayBands: [PEQBand] { CustomEQ(self).bands }

    static func message(for error: PresetError) -> String {
        switch error {
        case .notAPreset: String(localized: "This is not a FlyEQ preset.")
        case .checksum: String(localized: "The code is damaged or incomplete. Please scan it again.")
        case .unsupportedVersion(let v): String(localized: "This preset comes from a newer FlyEQ version (format \(v)). Please update FlyEQ.")
        case .invalid(let why): String(localized: "The preset is invalid: \(L(why)).")
        }
    }
}

// MARK: - Themes

/// Colour themes for the share card: mesh gradients with a bright and a deep end, never black.
struct PresetTheme {
    let name: String
    /// Nine colours, row by row, for the 3 × 3 mesh.
    let colors: [Color]
    /// Dark colour for QR modules (high contrast on white).
    let ink: Color
    /// Plain light or dark card without the aura (themes 8 and 9); nil for the colour themes.
    var plain: ColorScheme? = nil

    static let all: [PresetTheme] = [
        PresetTheme(name: String(localized: "Aurora"), colors: [c(0x3A7BFF), c(0x6A5CFF), c(0x9B5CFF), c(0x2EC5FF), c(0x5E8BFF), c(0xC55CFF), c(0x29E0C0), c(0x4D7CFF), c(0xFF6FD8)], ink: c(0x1B2A6B)),
        PresetTheme(name: String(localized: "Sunset"), colors: [c(0xFF7A59), c(0xFF5E7E), c(0xC94BFF), c(0xFFB347), c(0xFF6A6A), c(0xE0509F), c(0xFFD36E), c(0xFF8C5A), c(0xFF5E9A)], ink: c(0x6B1F3A)),
        PresetTheme(name: String(localized: "Ocean"), colors: [c(0x00C6FF), c(0x0072FF), c(0x3A47D5), c(0x00E0D3), c(0x00A3FF), c(0x4F6BFF), c(0x5CF2C6), c(0x00B4D8), c(0x6A7DFF)], ink: c(0x0B2E5C)),
        PresetTheme(name: String(localized: "Lagoon"), colors: [c(0x43E97B), c(0x38F9D7), c(0x2BC0E4), c(0x8CF5A0), c(0x3DD9C1), c(0x45A8FF), c(0xD4FC79), c(0x5EE7B5), c(0x4FACFE)], ink: c(0x0E4A43)),
        PresetTheme(name: String(localized: "Neon"), colors: [c(0xFF2E93), c(0xA933FF), c(0x2E5BFF), c(0xFF5EC4), c(0x7B3CFF), c(0x00D4FF), c(0xFF8A3D), c(0xD43CFF), c(0x3CFFD0)], ink: c(0x3A0C5E)),
        PresetTheme(name: String(localized: "Ember"), colors: [c(0xFF512F), c(0xF09819), c(0xFF3D6E), c(0xFF7B2E), c(0xFFB72E), c(0xE8335E), c(0xFFC93C), c(0xFF6B3D), c(0xC2275C)], ink: c(0x5C1A0B)),
        PresetTheme(name: String(localized: "Lavender"), colors: [c(0xB79CFF), c(0xE1A8FF), c(0x8EC5FC), c(0xC6A6FF), c(0xF3B8E8), c(0xA0B8FF), c(0xE0C3FC), c(0xB6A4FF), c(0x9AD0FF)], ink: c(0x3B2A73)),
        PresetTheme(name: String(localized: "Forest"), colors: [c(0x11998E), c(0x38EF7D), c(0x0F9B8E), c(0x56AB2F), c(0x2FCF8F), c(0x1A8F7A), c(0xA8E063), c(0x3BB78F), c(0x0BAB64)], ink: c(0x0D3B2E)),
    ]

    /// Plain cards: the device's light or dark background, the curve in the Aurora colours.
    static let plainLight = PresetTheme(name: String(localized: "Light"), colors: all[0].colors, ink: all[0].ink, plain: .light)
    static let plainDark = PresetTheme(name: String(localized: "Dark"), colors: all[0].colors, ink: all[0].ink, plain: .dark)

    static func at(_ i: Int) -> PresetTheme {
        switch i {
        case SharedPreset.plainLightTheme: plainLight
        case SharedPreset.plainDarkTheme: plainDark
        default: all[min(max(i, 0), all.count - 1)]
        }
    }

    private static func c(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - Transfer types

extension UTType {
    /// `.flyeq`, declared in Info.plist (UTExportedTypeDeclarations).
    static let flyeqPreset = UTType(exportedAs: SharedPreset.typeIdentifier, conformingTo: .json)
}

/// The preset as a `.flyeq` file for the share sheet.
struct PresetFile: Transferable {
    let preset: SharedPreset

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .flyeqPreset) { file in
            try file.preset.fileData()
        }
        .suggestedFileName { "\($0.preset.fileBaseName).flyeq" }
    }
}

extension SharedPreset {
    /// A file name without characters Finder or Files would reject.
    var fileBaseName: String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let s = name.unicodeScalars.map { bad.contains($0) ? "-" : String($0) }.joined()
        return s.isEmpty ? "FlyEQ-Preset" : s
    }
}

extension CGImage {
    var pngData: Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, self, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}

/// For `.sheet(item:)` with a custom EQ id.
extension UUID: @retroactive Identifiable {
    public var id: UUID { self }
}
