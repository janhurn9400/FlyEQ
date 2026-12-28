import RaceKit
import SwiftUI

extension HeadsetColor {
    var title: LocalizedStringResource {
        switch self {
        case .spaceGray: "Space Gray"
        case .silver: "Silver"
        case .green: "Green"
        case .skyBlue: "Sky Blue"
        case .pink: "Pink"
        case .midnight: "Midnight"
        case .starlight: "Starlight"
        case .blue: "Blue"
        case .orange: "Orange"
        case .purple: "Purple"
        }
    }

    /// Dark ones are lighter in dark mode and light ones deeper in light mode, else they would vanish against the background.
    func color(in scheme: ColorScheme) -> Color {
        let hex: UInt32 = switch self {
        case .spaceGray: scheme == .dark ? 0x85868A : 0x4A4B4E
        case .silver: scheme == .dark ? 0xDEDFDF : 0xBFC1C3
        case .green: scheme == .dark ? 0xC9D3C1 : 0xAEBDA2
        case .skyBlue: scheme == .dark ? 0x5F83A3 : 0x3F5F7C
        case .pink: 0xC95A4D
        case .midnight: scheme == .dark ? 0x7B838B : 0x353A3F
        case .starlight: scheme == .dark ? 0xD1C5B9 : 0xC6B5A4
        case .blue: 0x6F7D8B
        case .orange: scheme == .dark ? 0xFDC3A6 : 0xF3AC88
        case .purple: scheme == .dark ? 0xD8D2E1 : 0xBDB3CE
        }
        return Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The user's headphones in their colour, next to the battery. One flat shape (`HeadphonesShape`) for all colours.
struct HeadphonesPicture: View {
    @Environment(\.colorScheme) private var scheme
    let color: HeadsetColor

    var body: some View {
        Image("HeadphonesShape")
            .resizable()
            .scaledToFit()
            .foregroundStyle(color.color(in: scheme))
            .animation(.smooth, value: color)
            .accessibilityHidden(true)
    }
}

/// Profile menu: the reported colour, or one the user picks (the maker's value can be wrong).
struct HeadphonesColorPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Picker("Color", systemImage: "paintpalette", selection: Binding(get: { model.pickedColor }, set: { model.pickedColor = $0 })) {
            Text("Automatic").tag(HeadsetColor?.none)
            Divider()
            ForEach(HeadsetColor.allCases.suffix(5)) { Text($0.title).tag(Optional($0)) }
            Divider()
            ForEach(HeadsetColor.allCases.prefix(5)) { Text($0.title).tag(Optional($0)) }
        }
        .pickerStyle(.menu)
    }
}
