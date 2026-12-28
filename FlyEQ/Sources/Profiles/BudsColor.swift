import RaceKit
import SwiftUI

/// The colour of the user's headphones, picked per profile (`DeviceProfile.color`): the header then shows them in it
/// instead of the grey symbol. One flat shape (`HeadphonesShape`) for all colours.
enum BudsColor: String, CaseIterable, Identifiable {
    case starlight, midnight, blue, orange, purple

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .starlight: "Starlight"
        case .midnight: "Midnight"
        case .blue: "Blue"
        case .orange: "Orange"
        case .purple: "Purple"
        }
    }

    /// Midnight is lighter in dark mode, else it would vanish against the background.
    func color(in scheme: ColorScheme) -> Color {
        switch self {
        case .starlight: Self.rgb(0xD1C5B9)
        case .midnight: scheme == .dark ? Self.rgb(0x7B838B) : Self.rgb(0x353A3F)
        case .blue: Self.rgb(0x6F7D8B)
        case .orange: Self.rgb(0xFDC3A6)
        case .purple: Self.rgb(0xD8D2E1)
        }
    }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The earbuds in the header: the headphones in their colour when one is picked, else the symbol.
struct BudsBadge: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let color = model.budsColor {
                Image("HeadphonesShape")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(color.color(in: scheme))
                    // Light colours keep an edge on a light background.
                    .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.35), radius: 0.6)
                    .frame(width: 27, height: 27)
                    .opacity(model.isReady ? 1 : 0.45)
                    .transition(.blurReplace)
            } else {
                Image(systemName: model.budsSymbol)
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(model.isReady ? AppColor.accent : .secondary)
                    .symbolEffect(.pulse, isActive: !model.isReady)
                    // One bounce when the connection is up.
                    .symbolEffect(.bounce, options: .nonRepeating, value: model.isReady)
                    .transition(.blurReplace)
            }
        }
        .frame(width: 42, height: 42)
        .appGlass(.regular, in: .circle)
        .animation(.smooth, value: model.budsColor)
        .animation(.smooth, value: model.isReady)
    }
}
