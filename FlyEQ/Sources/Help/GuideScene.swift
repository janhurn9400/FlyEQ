import RaceKit
import simd
import SwiftUI

/// The headphones as the guides on the help page show them: whole, or turned so that the button and the crown face the viewer,
/// with the camera close to them. Every number in between is a picture too, so one animation leads from one to the other.
struct GuideScene: Equatable {
    var color: HeadsetColor
    /// 0: the whole headphones from the front, 1: close to the button and the crown.
    var near = 0.0
    /// The arms: -1 a little out, 0 as they rest, 1 slid in.
    var slid = 0.0
    /// On a head, 0 to 1: seen straight from the front, the ear cups upright beside it.
    var worn = 0.0
    /// The ear cups are pressed on, 0 to 1: the cushions get flat and the headband bends along.
    var pressed = 0.0
    /// A slow swing while nothing else moves, in degrees.
    var swing = 0.0

    enum Control { case button, crown }

    /// Where they sit, in the model's units: x to the right, y down, z to the viewer (measured in headphones_right.mesh).
    private static func place(_ control: Control) -> SIMD3<Float> { control == .button ? [108, 8, -25.6] : [109, 8.4, 25.8] }
    /// Seen whole they stand just like at the start of `CaseScene`: one goes over into the other without a jump.
    private static let whole = SIMD3<Float>(0, -6, -14), close = SIMD3<Float>(104, 51, 0)

    private var at: Float { let t = Float(min(max(near, 0), 1)); return t * t * (3 - 2 * t) }
    static let wholeFrame: Float = 316
    private var on: Float { Float(worn) }
    var frame: Float { Self.wholeFrame + (176 - Self.wholeFrame) * at + (404 - Self.wholeFrame) * on }
    private var center: SIMD3<Float> { Self.whole + (Self.close - Self.whole) * at + [0, 42, 0] * on }

    /// Half of the head's width between the ear cups, in the model's units.
    static let head: Float = 100
    /// As the shader wants it. An ear cup is 48.6 from its hinge to the face of its cushion, which is 30 thick and sinks in by up to 9; the hinges are 113 from
    /// the middle. However flat the cushions are, their faces stay on the head;
    /// the ear cups lean in a little at the bottom, as a head does.
    private func wear(cup: Bool) -> SIMD4<Float> {
        let flat = 0.08 + 0.36 * Float(pressed)
        return [(Self.head + 48.6 - 39 * flat - 113) * on, 0.4 * on, flat * on, cup ? 1 : 0]
    }
    private var turn: simd_float3x3 {
        let yaw = (Float(swing) + (-90 - Float(swing)) * at + 26 * (1 - at) * (1 - on)) * .pi / 180, pitch = (-15 * at) * Float.pi / 180
        let (cy, sy, cp, sp) = (cos(yaw), sin(yaw), cos(pitch), sin(pitch))
        return simd_float3x3([cy, sp * sy, -cp * sy], [0, cp, sp], [sy, -sp * cy, cp * cy])
    }

    var pieces: [ModelPiece] {
        let model = BudsModel(part: .headphones, color: color), turn = turn, center = center
        return ([1, -1] as [Float]).flatMap { mirror in
            // The left half is the mesh, at negative x; its mirror the right one.
            let shift = SIMD3<Float>(0, -7.5 * Float(slid), 0)
            return [ModelPiece(model: model, mesh: model.mesh, range: .frame, mirror: mirror, turn: turn, middle: center, wear: wear(cup: false)),
                    ModelPiece(model: model, mesh: model.mesh, range: .cups, mirror: mirror, turn: turn, middle: center - shift, wear: wear(cup: true))]
                + (model.details(mirror: mirror).map { [ModelPiece(model: model, mesh: $0, mirror: mirror, turn: turn, middle: center - shift, wear: wear(cup: true))] } ?? [])
        }
    }

    /// Where a place in the model's units is in the square drawing while they are worn.
    func place(_ x: Float, _ y: Float) -> UnitPoint { UnitPoint(x: 0.5 + Double((x - center.x) / frame), y: 0.5 + Double((y - center.y) / frame)) }

    /// Where a control is in the square drawing, 0 to 1 from the top left.
    func spot(_ control: Control) -> UnitPoint {
        let p = turn * (Self.place(control) + [0, -7.5 * Float(slid), 0] - center) / frame
        return UnitPoint(x: 0.5 + Double(p.x), y: 0.5 + Double(p.y))
    }
}
