import RaceKit
import SwiftUI

/// App typography: Avenir Next (ships with iOS and macOS) instead of the system
/// font, per the project's naming/branding rules. Scales with Dynamic Type.
extension Font {
    static func app(_ style: Font.TextStyle, weight: AppWeight = .regular) -> Font {
        .custom(weight.postScriptName, size: style.baseSize, relativeTo: style)
    }

    enum AppWeight {
        case regular, medium, demiBold, bold
        var postScriptName: String {
            switch self {
            case .regular: "AvenirNext-Regular"
            case .medium: "AvenirNext-Medium"
            case .demiBold: "AvenirNext-DemiBold"
            case .bold: "AvenirNext-Bold"
            }
        }
    }
}

extension Font.TextStyle {
    var baseSize: CGFloat {
        #if os(macOS)
        switch self {
        case .largeTitle: 26
        case .title: 22
        case .title2: 17
        case .title3: 15
        case .headline: 13
        case .body: 13
        case .callout: 12
        case .subheadline: 11
        case .footnote: 10
        case .caption, .caption2: 10
        @unknown default: 13
        }
        #else
        switch self {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline: 17
        case .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
        #endif
    }
}

enum AppColor {
    static let accent = Color(red: 0.20, green: 0.45, blue: 0.95)
    static let good = Color(red: 0.16, green: 0.66, blue: 0.42)
    static let warn = Color(red: 0.93, green: 0.62, blue: 0.13)
    static let low = Color(red: 0.88, green: 0.27, blue: 0.24)

    /// Soft card fill. A plain translucent colour on purpose: the vibrant `.fill` styles go almost black on the
    /// Mac when they sit inside a ScrollView on glass (the vibrancy blending breaks there).
    static let card = Color.primary.opacity(0.07)

    static func battery(_ percent: Int) -> Color {
        percent <= 15 ? low : percent <= 30 ? warn : good
    }
}

extension NoiseControl {
    var symbol: String {
        switch self {
        case .off: "person"
        case .anc: "person.and.background.striped.horizontal"
        case .transparency: "person.and.background.dotted"
        case .adaptive: "sparkles"
        }
    }
}

extension EQPreset {
    var symbol: String {
        switch self {
        case .slEQ: "slider.horizontal.3"
        case .pureVoice: "person.wave.2"
        case .electricSound: "bolt"
        case .hiFi: "music.note"
        case .ultraBass: "speaker.wave.3"
        }
    }
}

/// Looks up a text that is not a literal in the app (names from RaceKit, keys built at runtime) in the string
/// catalog. Falls back to the text itself.
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}
