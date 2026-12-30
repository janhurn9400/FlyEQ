import RaceKit
import simd
import SwiftUI

/// FlyEQ's own drawn 3D models of the earbuds, their case and the headphones (`docs/models.md`). The meshes lie in
/// `shared/assets/models`. Units: the pair is about 280 wide. Mirror of Android's BudsModel.kt.
struct BudsModel: Hashable {
    enum Part: Hashable { case pair, `case`, headphones, smartCase }

    let part: Part
    /// Earbuds without silicone tips.
    var open = false
    var color = HeadsetColor.silver

    var mesh: String {
        switch part {
        case .pair: open ? "earbud_open" : "earbud_tips"
        case .case: open ? "case_open" : "case_tips"
        case .headphones: "headphones"
        case .smartCase: "smart_case"
        }
    }

    /// What only one of the two halves has: button, crown, port and slots of the headphones.
    func details(mirror: Float) -> String? { part == .headphones ? (mirror > 0 ? "headphones_left" : "headphones_right") : nil }

    /// Degrees. Earbuds with tips rest with their outer side to the viewer, the tips point to each other.
    var rest: Double { part == .pair && !open ? 180 : 0 }
    /// The mesh of a pair is one half.
    var mirrors: [Float] { part == .case || part == .smartCase ? [1] : [1, -1] }
    /// What fits into the height of the place it stands in.
    var span: CGFloat { switch part { case .pair: 166; case .case: 202; case .headphones, .smartCase: 282 } }
    /// The square that is drawn: room for the model in every position.
    var frame: CGFloat { switch part { case .pair: 292; case .case: 274; case .headphones, .smartCase: 304 } }

    /// The line around the case where it opens, and the metal ring at the end of the stem.
    var seam: Float? { part == .case ? (open ? -34.4 : -33) : nil }
    var ring: Float? { part == .pair && !open ? 73 : nil }

    /// By part of the mesh: body, silicone, sensors, metal, light, ear cup, cushion, headband, its net.
    var colors: [SIMD3<Float>] {
        let t = color.tones
        // The soft case: outside, seams, lines, lining. The suede inside is darker.
        if part == .smartCase { return [rgb(t.band), rgb(t.band) * 0.84, rgb(t.opening)] + Array(repeating: rgb(t.net) * [0.87, 0.85, 0.83], count: 6) }
        return [0xEEF0F5, 0xEEF0F5, 0x3C3C3F, 0xB3B4B8, open ? 0x6ED985 : 0x1FDB3B, t.cup, t.cushion, t.band, t.net].map(rgb)
    }
    var opening: SIMD3<Float> { rgb(color.tones.opening) }
}

private func rgb(_ c: UInt32) -> SIMD3<Float> {
    SIMD3(Float(c >> 16 & 255), Float(c >> 8 & 255), Float(c & 255)) / 255
}

private struct Tones { let cup, cushion, opening, band, net: UInt32 }

extension HeadsetColor {
    /// The ear cups' colour, for swatches next to the model.
    var cup: Color {
        let c = rgb(tones.cup)
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }

    fileprivate var tones: Tones {
        switch self {
        case .spaceGray: Tones(cup: 0x565656, cushion: 0x272827, opening: 0x0E0E0E, band: 0x383838, net: 0x2F302D)
        case .silver: Tones(cup: 0xD8DBDA, cushion: 0xA4A7A6, opening: 0x545756, band: 0xC7C8C3, net: 0xB9BAB4)
        case .green: Tones(cup: 0xB5C7B1, cushion: 0x6F776A, opening: 0x1A2016, band: 0xCED4C9, net: 0xC8CEC1)
        case .skyBlue: Tones(cup: 0xA9BAC9, cushion: 0x52616D, opening: 0x10212E, band: 0x2B495D, net: 0x2D4355)
        case .pink: Tones(cup: 0xE5BFB3, cushion: 0xAD615A, opening: 0x571E19, band: 0xC23D32, net: 0x903733)
        case .midnight: Tones(cup: 0x4C5258, cushion: 0x393B41, opening: 0x14161B, band: 0x37393D, net: 0x4F5053)
        case .starlight: Tones(cup: 0xDCD3C9, cushion: 0xD0C3B4, opening: 0x766C64, band: 0xEFE8E0, net: 0xD6CCC0)
        case .blue: Tones(cup: 0xB0C4CA, cushion: 0x5F757F, opening: 0x172129, band: 0x6E7E8A, net: 0x616D76)
        case .orange: Tones(cup: 0xE0B198, cushion: 0xF2B298, opening: 0x8D3B17, band: 0xFBC1A5, net: 0xE2AA91)
        case .purple: Tones(cup: 0xCDC6D4, cushion: 0xA9A2BD, opening: 0x39354C, band: 0xDDD9E1, net: 0xD5CED7)
        }
    }
}

/// Degrees: `yaw` to the right around the upright axis (`BudsModel.rest` is the front), `pitch` tips the lower side forward.
struct ModelPose: Equatable {
    var yaw: Double
    var pitch = 0.0
}
