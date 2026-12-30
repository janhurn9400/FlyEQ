import RaceKit
import simd
import SwiftUI

/// The headphones as the guides on the help page show them: whole, or turned so that the button and the crown face the viewer,
/// with the camera close to them. Every number in between is a picture too, so one animation leads from one to the other.
struct GuideScene: Equatable {
    var color: HeadsetColor
    /// 0: the whole headphones from the front, 1: close to the button and the crown.
    var near = 0.0
    /// The arms slide in, 0 to 1.
    var slid = 0.0
    /// The ear cups are pressed on, 0 to 1.
    var pressed = 0.0
    /// A slow swing while nothing else moves, in degrees.
    var swing = 0.0

    enum Control { case button, crown }

    /// Where they sit, in the model's units: x to the right, y down, z to the viewer (measured in headphones_right.mesh).
    private static func place(_ control: Control) -> SIMD3<Float> { control == .button ? [108, 8, -25.6] : [109, 8.4, 25.8] }
    private static let whole = SIMD3<Float>(0, 0, 0), close = SIMD3<Float>(104, 34, 0)

    private var at: Float { let t = Float(min(max(near, 0), 1)); return t * t * (3 - 2 * t) }
    var frame: Float { 316 + (150 - 316) * at }
    private var center: SIMD3<Float> { Self.whole + (Self.close - Self.whole) * at }
    private var turn: simd_float3x3 {
        let yaw = (Float(swing) + (-90 - Float(swing)) * at + 22 * (1 - at)) * .pi / 180, pitch = (-6 - 22 * at) * Float.pi / 180
        let (cy, sy, cp, sp) = (cos(yaw), sin(yaw), cos(pitch), sin(pitch))
        return simd_float3x3([cy, sp * sy, -cp * sy], [0, cp, sp], [sy, -sp * cy, cp * cy])
    }

    var pieces: [ModelPiece] {
        let model = BudsModel(part: .headphones, color: color), turn = turn, center = center
        return ([1, -1] as [Float]).flatMap { mirror in
            // The left half is the mesh, at negative x; its mirror the right one.
            let shift = SIMD3<Float>(6 * Float(pressed) * mirror, -15 * Float(slid) + 7, 0)
            return [ModelPiece(model: model, mesh: model.mesh, range: .frame, mirror: mirror, turn: turn, middle: center),
                    ModelPiece(model: model, mesh: model.mesh, range: .cups, mirror: mirror, turn: turn, middle: center - shift)]
                + (model.details(mirror: mirror).map { [ModelPiece(model: model, mesh: $0, mirror: mirror, turn: turn, middle: center - shift)] } ?? [])
        }
    }

    /// Where a control is in the square drawing, 0 to 1 from the top left.
    func spot(_ control: Control) -> UnitPoint {
        let p = turn * (Self.place(control) + [0, -15 * Float(slid) + 7, 0] - center) / frame
        return UnitPoint(x: 0.5 + Double(p.x), y: 0.5 + Double(p.y))
    }
}
