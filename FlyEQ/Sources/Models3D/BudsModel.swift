import RaceKit
import simd
import SwiftUI

/// FlyEQ's own drawn 3D models of the earbuds, their case and the headphones (`docs/models.md`). The meshes lie in
/// `shared/assets/models`. Units: the pair is about 280 wide. Mirror of Android's BudsModel.kt.
struct BudsModel: Hashable {
    enum Part: Hashable { case pair, `case`, headphones, smartCase }

    let part: Part
    var buds = EarbudShape.pro2
    var color = HeadsetColor.silver

    var mesh: String {
        switch part {
        case .pair: "earbud_\(file)"
        case .case: "case_\(file)"
        case .headphones: "headphones"
        case .smartCase: "smart_case"
        }
    }

    /// How the files of these earbuds end.
    private var file: String { switch buds { case .pro2: "tips"; case .pro3: "pro3"; case .open: "open" } }
    private var open: Bool { buds == .open }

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

    /// By part of the mesh: body, silicone, sensors, metal, light, ear cup, cushion, headband, its net.
    var colors: [SIMD3<Float>] {
        let t = color.tones
        // The soft case: outside, seams, lines, lining. The suede inside is darker.
        if part == .smartCase { return [rgb(t.band), rgb(t.band) * 0.84, rgb(t.opening)] + Array(repeating: rgb(t.net) * [0.87, 0.85, 0.83], count: 6) }
        // The case's light is off: here it always stands closed. Android lights it green when the lid opens (`lamp`).
        return [0xEEF0F5, 0xEEF0F5, 0x3C3C3F, 0xB3B4B8, 0xB9BBC1, t.cup, t.cushion, t.band, t.net].map(rgb)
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
        case .spaceGray: Tones(cup: 0x666467, cushion: 0x2F3031, opening: 0x0E0E0E, band: 0x484846, net: 0x3E3F3C)
        case .silver: Tones(cup: 0xDDDEE1, cushion: 0xD2D3D3, opening: 0x7C7F7E, band: 0xEEEDEB, net: 0xDEDDDB)
        case .green: Tones(cup: 0xBFD0BB, cushion: 0x8A9080, opening: 0x1F261B, band: 0xE3E9DF, net: 0xD9DFD3)
        case .skyBlue: Tones(cup: 0xB0C1D3, cushion: 0x6A7A8E, opening: 0x12263A, band: 0x30506B, net: 0x36536C)
        case .pink: Tones(cup: 0xE6C3BC, cushion: 0xCC736B, opening: 0x6A2520, band: 0xDA4E45, net: 0xAD443F)
        case .midnight: Tones(cup: 0x4C5258, cushion: 0x393B41, opening: 0x14161B, band: 0x37393D, net: 0x4F5053)
        case .starlight: Tones(cup: 0xDCD3C9, cushion: 0xD8CCBF, opening: 0x766C64, band: 0xEFE8E0, net: 0xDED5CB)
        case .blue: Tones(cup: 0xB0C4CA, cushion: 0x5F757F, opening: 0x172129, band: 0x6E7E8A, net: 0x616D76)
        case .orange: Tones(cup: 0xE0B198, cushion: 0xF2B298, opening: 0x8D3B17, band: 0xFBC1A5, net: 0xE2AA91)
        case .purple: Tones(cup: 0xCDC6D4, cushion: 0xB2ABC5, opening: 0x39354C, band: 0xDDD9E1, net: 0xD8D1DA)
        }
    }
}

/// Degrees: `yaw` to the right around the upright axis (`BudsModel.rest` is the front), `pitch` tips the lower side forward.
struct ModelPose: Equatable {
    var yaw: Double
    var pitch = 0.0
    /// 0: drawn, as it rests on the page, 1: lit like the real thing.
    var light = 0.0
}
