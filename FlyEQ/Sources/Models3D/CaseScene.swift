import RaceKit
import simd
import SwiftUI

/// One mesh, or a part of it, at its place in a drawing.
struct ModelPiece {
    /// Of the headphones: the two ear cups come first in the mesh and can move on their own.
    enum Range { case all, cups, frame }

    let model: BudsModel
    let mesh: String
    var range = Range.all
    var mirror: Float = 1
    /// A corner's place is `turn * (corner - middle)`.
    let turn: simd_float3x3
    var middle: SIMD3<Float>
    /// Folds the flap: angle at its base, its two folds, how far it curls all along. See `roll` in BudsModel.metal.
    var bend = SIMD4<Float>()
    /// The headphones on a head, see `wearing` in BudsModel.metal.
    var wear = SIMD4<Float>()

    /// Turned by `own` and shifted by `place` on top of where it is, then seen from `view`, which looks at `center`.
    func moved(by view: simd_float3x3, _ own: simd_float3x3, _ place: SIMD3<Float>, _ center: SIMD3<Float>) -> ModelPiece {
        let all = own * turn
        return ModelPiece(model: model, mesh: mesh, range: range, mirror: mirror, turn: view * all, middle: middle + all.transpose * (center - place), bend: bend)
    }
}

/// The headphones on their way into their soft case, all of it from one number: 0 both out of the picture, 1 in the closed case.
/// The two find each other: the headphones float in from above and the case from below, a little askew, and straighten up against each
/// other as they meet. The ear cups turn on their hinges on the way and lie flat just as they slide in; the flap rolls over as that runs out. It is one gesture: every part of it only ever goes one way, and the one clock is the
/// animation of `way` itself, which starts softly and runs out for long.
/// Nothing is scaled or hidden: the case is hollow and the ear cups fit into it. Mirror of Android's CaseScene.kt.
struct CaseScene: Equatable {
    var color: HeadsetColor
    var way: Double
    /// 1: the headphones do not come from above, they are in the middle of the picture on their own at the start of the way.
    var alone = 0.0
    /// How much larger it starts; that is over halfway.
    var closer: Float = 0

    /// The square that is drawn, in the models' units.
    static let frame: Float = 396
    /// Where the left metal rod ends inside its ear cup. The cup turns there, around its own length, which leans inwards by
    /// `lean` all the time: measured in the model, and how the real ones lie flat.
    private static let hinge = SIMD3<Float>(-113, 17, 0)
    private static let lean: Float = 0.4962
    /// How the closed case is seen: degrees from the side and from above, how much larger it has become, and from where on the way it grows.
    private static let ending = (side: Float(0), above: Float(-9), grows: Float(1.2), from: 0.4)
    /// The base of the flap on the back of the case.
    private static let base = SIMD3<Float>(0, 21, -56.2)
    private static let center = SIMD3<Float>(0, 8, -14)

    /// How near the two are, 0 to 1: it gathers pace and settles softly.
    private var near: Float { Self.smoother(Float(min(max(way / 0.8, 0), 1))) }
    /// How much of the picture fades out at its top and bottom edge: wide while something comes in there, hardly any in the end.
    var fade: Double { 0.08 + 0.3 * Double(1 - near) * (1 - alone) }

    /// It comes a little closer to the viewer while it closes.
    var zoom: Float { (1 + (Self.ending.grows - 1) * Self.step(way, Self.ending.from, 1)) * (1 + closer * (1 - Self.step(way, 0, 0.5))) }

    private static func step(_ way: Double, _ from: Double, _ to: Double) -> Float {
        let t = Float(min(max((way - from) / (to - from), 0), 1))
        return t * t * (3 - 2 * t)
    }

    /// Like `step`, softer at both ends.
    private static func smoother(_ t: Float) -> Float { t * t * t * (10 - 15 * t + 6 * t * t) }

    /// The flap is stiff leather that wants to be round: it stands there bent forward a little and goes on bending in one sweep, over
    /// the ear cups and shut, without ever leaning back. A smooth curve through four poses (as `ModelPiece.bend`), found and checked by
    /// tools/buds-models/flap.py: nothing touches.
    private static let poses: [SIMD4<Float>] = [[-0.26, 0, 0.2, 0.42], [-0.01, 0.14, 1.14, 1.45], [-0.01, 1.06, 1.03, 0.16], [0, 1.309, 1.309, 0]]
    private static func flap(_ way: Double) -> SIMD4<Float> {
        let s = step(way, 0.55, 1), u = 1 - s
        let open = poses[0] * (u * u * u) + poses[1] * (3 * u * u * s)
        return open + poses[2] * (3 * u * s * s) + poses[3] * (s * s * s)
    }

    private static func turn(_ degrees: Float, _ axis: SIMD3<Float>) -> simd_float3x3 {
        simd_float3x3(simd_quatf(angle: degrees * .pi / 180, axis: axis))
    }

    var pieces: [ModelPiece] {
        // The ear cups turn all the way down, from when they appear, and lie flat when they slide in.
        let near = near, turned = Self.step(way, 0.12, 0.6), lean = 1 - Self.step(Double(near), 0.42, 0.883)
        let phones = BudsModel(part: .headphones, color: color), cover = BudsModel(part: .smartCase, color: color)
        // One slow swing until it faces the viewer, a little from above.
        let rest = Float(pow(1 - way, 1.6)), view = Self.turn(Self.ending.above * Self.step(way, 0, 1), [1, 0, 0]) * Self.turn(26 + (Self.ending.side - 26) * (1 - rest), [0, 1, 0])

        /// A corner goes to `own * corner + place`, then `moved` places the whole thing.
        func piece(_ model: BudsModel, _ mesh: String, _ range: ModelPiece.Range, mirror: Float = 1,
                   _ own: simd_float3x3 = matrix_identity_float3x3, _ place: SIMD3<Float> = .zero, bend: SIMD4<Float> = .zero) -> ModelPiece {
            ModelPiece(model: model, mesh: mesh, range: range, mirror: mirror, turn: own, middle: -own.transpose * place, bend: bend)
        }

        var all: [ModelPiece] = []
        let quarter = Self.turn(90 * turned, [sin(Self.lean), cos(Self.lean), 0])
        for mirror: Float in [1, -1] {
            let flip = simd_float3x3(diagonal: [mirror, 1, 1])
            all.append(piece(phones, phones.mesh, .frame, mirror: mirror))
            let place: SIMD3<Float> = Self.hinge - quarter * Self.hinge
            all.append(piece(phones, phones.mesh, .cups, mirror: mirror, flip * quarter * flip, flip * place))
            if let details = phones.details(mirror: mirror) { all.append(piece(phones, details, .all, mirror: mirror, flip * quarter * flip, flip * place)) }
        }
        // The two have 650 to go between them; what the headphones do not go when they are alone, the case does.
        let high = (14 * Float(alone) - 320 * Float(1 - alone)) * (1 - near), askew = 9 * (1 - Self.step(Double(near), 0, 0.55))
        all = all.map { $0.moved(by: view, Self.turn(-askew * Float(1 - alone), [0, 0, 1]), [0, high, 0], Self.center) }
        guard way > 0 else { return all }
        // The case leans back at first, so that the ear cups slide in past its flap, and straightens up as it rises.
        let own = Self.turn(askew, [0, 0, 1]) * Self.turn(14 * lean, [1, 0, 0]), pivot = SIMD3<Float>(0, 70, -20), place = pivot - own * pivot + [0, 7 + high + 650 * (1 - near), -8 * lean]
        all += [piece(cover, cover.mesh, .all), piece(cover, "smart_case_flap", .all, matrix_identity_float3x3, Self.base, bend: Self.flap(way))]
            .map { $0.moved(by: view, own, place, Self.center) }
        return all
    }
}

/// A scene, picture by picture. Not a `ModelCanvas`: on the Mac nothing drawn straight to the screen by Metal
/// shows up inside a sheet (macOS 27.2; the pictures are dropped, `presentedTime` stays 0).
struct ScenePicture: View {
    let subject: ModelRenderer.Subject
    let side: CGFloat

    init(_ subject: ModelRenderer.Subject, side: CGFloat) { self.subject = subject; self.side = side }

    @Environment(\.displayScale) private var scale
    @State private var painter = Painter()

    var body: some View {
        ZStack {
            if let image = painter.image { Image(decorative: image, scale: scale).resizable() }
        }
        .frame(width: side, height: side)
        .onChange(of: subject, initial: true) { paint() }
        .onChange(of: side) { paint() }
        // Known only once it is in a window.
        .onChange(of: scale) { paint() }
    }

    private func paint() {
        painter.paint(subject, pixels: Int(side * scale), line: ModelRenderer.line(BudsModel(part: .headphones), height: side * 282 / CGFloat(CaseScene.frame)))
    }

    /// One picture at a time; what comes in meanwhile replaces what waits.
    @MainActor @Observable final class Painter {
        private(set) var image: CGImage?
        @ObservationIgnored private var next: (subject: ModelRenderer.Subject, pixels: Int, line: Float)?
        @ObservationIgnored private var paints = false

        func paint(_ subject: ModelRenderer.Subject, pixels: Int, line: Float) {
            guard pixels > 0 else { return }
            next = (subject, pixels, line)
            guard !paints else { return }
            paints = true
            Task {
                while let now = next {
                    next = nil
                    if let new = await ModelRenderer.shared?.picture(now.subject, pixels: now.pixels, line: now.line) { image = new }
                }
                paints = false
            }
        }
    }
}
