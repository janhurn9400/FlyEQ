import MetalKit
import RaceKit
import SwiftUI

/// Draws the 3D models with Metal: into a view while one is turned, and once into a picture for the resting ones, so both
/// look exactly the same.
@MainActor
final class ModelRenderer {
    /// Nil where Metal is missing; the flat pictures stay then.
    static let shared = ModelRenderer()

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    private let depth: any MTLDepthStencilState
    private var meshes: [String: Mesh] = [:]
    private var pictures: [Still: CGImage] = [:]

    static let format = MTLPixelFormat.bgra8Unorm
    static let samples = 4

    /// One mesh on the graphics card. File: three int32 (corners, indices, indices without the parts laid on), 16 bytes per
    /// corner (see `ModelCorner` in BudsModel.metal), then uint16 indices.
    private struct Mesh {
        let corners, indices: any MTLBuffer
        let count, solid: Int
        /// The headphones' ear cups come first: so many indices.
        let cups: Int
        let middle: SIMD3<Float>
    }

    private struct Still: Hashable { let model: BudsModel, pixels: Int, line: Float }

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "modelVertex")
        d.fragmentFunction = library.makeFunction(name: "modelFragment")
        d.colorAttachments[0].pixelFormat = Self.format
        d.depthAttachmentPixelFormat = .depth32Float
        d.rasterSampleCount = Self.samples
        let s = MTLDepthStencilDescriptor()
        s.depthCompareFunction = .less
        s.isDepthWriteEnabled = true
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: d),
              let depth = device.makeDepthStencilState(descriptor: s) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        self.depth = depth
    }

    private func mesh(_ name: String) -> Mesh? {
        if let known = meshes[name] { return known }
        guard let url = Bundle.main.url(forResource: name, withExtension: "mesh", subdirectory: "models"),
              let data = try? Data(contentsOf: url), data.count > 12 else { return nil }
        let head = data.withUnsafeBytes { raw in (0..<3).map { Int(raw.loadUnaligned(fromByteOffset: $0 * 4, as: Int32.self)) } }
        let (corners, count) = (head[0], head[1])
        guard corners > 0, count > 0, data.count == 12 + corners * 16 + count * 2 else { return nil }
        var low = SIMD3<Float>(repeating: .infinity), high = -low
        let buffers = data.withUnsafeBytes { raw -> (any MTLBuffer, any MTLBuffer)? in
            for c in 0..<corners {
                var p = SIMD3<Float>()
                for axis in 0..<3 { p[axis] = Float(raw.loadUnaligned(fromByteOffset: 12 + c * 16 + axis * 2, as: Int16.self)) / 64 }
                low = simd_min(low, p)
                high = simd_max(high, p)
            }
            guard let base = raw.baseAddress, let a = device.makeBuffer(bytes: base + 12, length: corners * 16),
                  let b = device.makeBuffer(bytes: base + 12 + corners * 16, length: count * 2) else { return nil }
            return (a, b)
        }
        guard let buffers else { return nil }
        let cups = data.withUnsafeBytes { raw in
            (0..<count).first { i in
                let corner = Int(raw.loadUnaligned(fromByteOffset: 12 + corners * 16 + i * 2, as: UInt16.self))
                return ![5, 6].contains(raw[12 + corner * 16 + 13])
            }
        }
        let mesh = Mesh(corners: buffers.0, indices: buffers.1, count: count, solid: head[2], cups: cups ?? count, middle: (low + high) / 2)
        meshes[name] = mesh
        return mesh
    }

    /// Width of the outline in the model's units for a place `height` points high. In fine steps nobody sees, so that a model on
    /// its way is drawn anew only a few times.
    static func line(_ model: BudsModel, height: CGFloat) -> Float { (Float(min(max(0.5 * model.span / height, 0.7), 2.4)) * 10).rounded() / 10 }

    private func encode(_ model: BudsModel, _ pose: ModelPose, line: Float, _ encoder: any MTLRenderCommandEncoder) {
        guard let mesh = mesh(model.mesh) else { return }
        let yaw = Float(pose.yaw * .pi / 180), pitch = Float(pose.pitch * .pi / 180)
        let (cy, sy, cp, sp) = (cos(yaw), sin(yaw), cos(pitch), sin(pitch))
        let turn = simd_float3x3([cy, sp * sy, -cp * sy], [0, cp, sp], [sy, -sp * cy, cp * cy])
        // In the mesh the earbuds show the viewer their inner side; each is turned over in its own place, so the left one stays
        // left at `rest`, and the pair turns around the middle between them.
        let off = model.part == .pair ? 2 * mesh.middle.x : 0
        encode(model.mirrors.flatMap { mirror in
            [model.mesh, model.details(mirror: mirror)].compactMap(\.self).map {
                ModelPiece(model: model, mesh: $0, mirror: mirror, turn: turn, middle: [off * mirror, mesh.middle.y, mesh.middle.z])
            }
        }, frame: Float(model.frame), line: line, light: Float(pose.light), encoder)
    }

    private func encode(_ pieces: [ModelPiece], frame: Float, line: Float, light: Float, _ encoder: any MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setCullMode(.back)
        // The lit one needs less of an outline.
        for piece in pieces { encode(piece, frame: frame, line: line * (1 - 0.4 * light), light: light, encoder) }
    }

    private func encode(_ piece: ModelPiece, frame: Float, line: Float, light: Float, _ encoder: any MTLRenderCommandEncoder) {
        guard let mesh = mesh(piece.mesh) else { return }
        let model = piece.model, turn = piece.turn.columns
        encoder.setVertexBuffer(mesh.corners, offset: 0, index: 0)
        // Per part, see `BudsModel.colors`: how much plastic mirrors the lamps.
        let gloss: [Float] = [1, 0, 0.35, 0.45, 0.35, 0, 0, 0, 0]
        // The soft case is matt outside and suede inside; the headband's rubber scatters the light like the case.
        let cloth: [Float] = model.part == .smartCase ? [1, 1, 1, 2, 2, 2, 2, 2, 2] : [0, 0, 0, 0, 0, 0, 0, 1, 0]
        for outline in [true, false] {
            // ModelLook in BudsModel.metal. A line of negative width is off.
            var look: [SIMD4<Float>] = [
                SIMD4(turn.0, 0), SIMD4(turn.1, 0), SIMD4(turn.2, 0),
                [piece.mirror, 1, 1, outline ? line : 0],
                SIMD4(piece.middle, 2 / frame),
                SIMD4(model.opening, 0),
            ]
            look += zip(model.colors, gloss).map { SIMD4($0, $1) }
            look += (0..<9).map { [cloth[$0], 0, 0, 0] }
            look.append(piece.bend)
            look.append([light, 0, 0, 0])
            look.append(piece.wear)
            let length = look.count * MemoryLayout<SIMD4<Float>>.stride
            encoder.setVertexBytes(look, length: length, index: 1)
            encoder.setFragmentBytes(look, length: length, index: 1)
            // The outline is the far side, a little larger.
            encoder.setFrontFacing((piece.mirror > 0) == outline ? .counterClockwise : .clockwise)
            let all = outline ? mesh.solid : mesh.count
            let (from, to) = switch piece.range { case .all: (0, all); case .cups: (0, mesh.cups); case .frame: (mesh.cups, all) }
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: to - from, indexType: .uint16,
                                          indexBuffer: mesh.indices, indexBufferOffset: from * 2)
        }
    }

    /// What a canvas shows.
    enum Subject: Equatable { case model(BudsModel, ModelPose), scene(CaseScene), guide(GuideScene) }

    private func encode(_ subject: Subject, line: Float, _ encoder: any MTLRenderCommandEncoder) {
        switch subject {
        case .model(let model, let pose): encode(model, pose, line: line, encoder)
        case .scene(let scene): encode(scene.pieces, frame: CaseScene.frame / scene.zoom, line: line / scene.zoom, light: 1, encoder)
        case .guide(let scene): encode(scene.pieces, frame: scene.frame, line: line * scene.frame / 316, light: 1, encoder)
        }
    }

    /// `shown` is called once the drawing is on the screen; false: there is none.
    func draw(_ subject: Subject, line: Float, in view: MTKView, shown: @escaping @Sendable () -> Void) -> Bool {
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = queue.makeCommandBuffer(), let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encode(subject, line: line, encoder)
        encoder.endEncoding()
        drawable.addPresentedHandler { _ in shown() }
        commands.present(drawable)
        commands.commit()
        return true
    }

    /// The model at rest in a square of `pixels`, drawn once.
    func picture(_ model: BudsModel, pixels: Int, line: Float) async -> CGImage? {
        let key = Still(model: model, pixels: pixels, line: line)
        if let known = pictures[key] { return known }
        guard let image = await picture(.model(model, ModelPose(yaw: model.rest)), pixels: pixels, line: line) else { return nil }
        if pictures.count > 24 { pictures.removeAll() }
        pictures[key] = image
        return image
    }

    /// Anything as a picture, drawn anew every time.
    func picture(_ subject: Subject, pixels: Int, line: Float) async -> CGImage? {
        func texture(_ format: MTLPixelFormat, samples: Int) -> (any MTLTexture)? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: pixels, height: pixels, mipmapped: false)
            d.storageMode = .private
            d.usage = .renderTarget
            if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples }
            return device.makeTexture(descriptor: d)
        }
        let row = (pixels * 4 + 255) / 256 * 256
        guard pixels > 0, let smooth = texture(Self.format, samples: Self.samples), let near = texture(.depth32Float, samples: Self.samples),
              let flat = texture(Self.format, samples: 1), let store = device.makeBuffer(length: row * pixels, options: .storageModeShared),
              let commands = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = smooth
        pass.colorAttachments[0].resolveTexture = flat
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = near
        pass.depthAttachment.clearDepth = 1
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encode(subject, line: line, encoder)
        encoder.endEncoding()
        guard let copy = commands.makeBlitCommandEncoder() else { return nil }
        copy.copy(from: flat, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: pixels, height: pixels, depth: 1),
                  to: store, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * pixels)
        copy.endEncoding()
        await withCheckedContinuation { done in
            commands.addCompletedHandler { @Sendable _ in done.resume() }
            commands.commit()
        }
        guard commands.status == .completed,
              let provider = CGDataProvider(data: Data(bytes: store.contents(), count: row * pixels) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return image
    }
}

/// The model in its pose, or a scene, drawn anew whenever that changes. It fills a square of the view's size.
struct ModelCanvas {
    let subject: ModelRenderer.Subject
    let line: Float
    /// After the first drawing.
    var drawn: @MainActor () -> Void = {}

    @MainActor final class Painter: NSObject, MTKViewDelegate {
        var canvas: ModelCanvas
        private var isDrawn = false
        /// The drawings on their way to the screen, two at most: one is not enough, it takes longer than a frame to get there and every
        /// other one would be left out. With more, all three surfaces could be taken while the page's blur keeps the graphics card busy,
        /// and asking for the next one would stop the whole app. What was left out is made up for afterwards.
        private var underway: Set<Int> = []
        private var missed = false
        private var count = 0

        init(_ canvas: ModelCanvas) { self.canvas = canvas }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard underway.count < 2 else { return missed = true }
            count += 1
            let mine = count
            let draws = ModelRenderer.shared?.draw(canvas.subject, line: canvas.line, in: view) { [weak self, weak view] in
                Task { @MainActor in self?.free(mine, view) }
            } ?? false
            if draws {
                underway.insert(mine)
                // A window nobody sees may never report back.
                Task { [weak self, weak view] in try? await Task.sleep(for: .milliseconds(150)); self?.free(mine, view) }
            }
            if !isDrawn {
                isDrawn = true
                Task { canvas.drawn() }
            }
        }

        private func free(_ drawing: Int, _ view: MTKView?) {
            guard underway.remove(drawing) != nil else { return }
            if missed, let view {
                missed = false
                ModelCanvas.redraw(view)
            }
        }
    }

    @MainActor func makeCoordinator() -> Painter { Painter(self) }

    @MainActor private func makeView(_ painter: Painter) -> MTKView {
        let view = StillView(frame: .zero, device: ModelRenderer.shared?.device)
        view.colorPixelFormat = ModelRenderer.format
        view.depthStencilPixelFormat = .depth32Float
        view.sampleCount = ModelRenderer.samples
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        // Only on demand: nothing is drawn while the model stands still.
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.delegate = painter
        #if os(macOS)
        view.layer?.isOpaque = false
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        #else
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        #endif
        return view
    }

    /// Leaves clicks to what lies around it.
    private final class StillView: MTKView {
        #if os(macOS)
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        #endif
    }

    @MainActor private func update(_ view: MTKView, _ painter: Painter) {
        let old = painter.canvas
        painter.canvas = self
        if old.subject != subject || old.line != line { Self.redraw(view) }
    }

    @MainActor private static func redraw(_ view: MTKView) {
        #if os(macOS)
        view.needsDisplay = true
        #else
        view.setNeedsDisplay()
        #endif
    }
}

#if os(macOS)
extension ModelCanvas: NSViewRepresentable {
    func makeNSView(context: Context) -> MTKView { makeView(context.coordinator) }
    func updateNSView(_ view: MTKView, context: Context) { update(view, context.coordinator) }
}
#else
extension ModelCanvas: UIViewRepresentable {
    func makeUIView(context: Context) -> MTKView { makeView(context.coordinator) }
    func updateUIView(_ view: MTKView, context: Context) { update(view, context.coordinator) }
}
#endif

/// A model standing still. The place gives its height (`BudsModel.span`); the drawing stands out over it, as the turning one does.
struct ModelPicture<Instead: View>: View {
    let model: BudsModel
    @ViewBuilder var instead: Instead
    @Environment(\.displayScale) private var scale
    @State private var picture: CGImage?
    @State private var failed = false

    private struct Wish: Hashable { let model: BudsModel, height, scale: CGFloat }

    var body: some View {
        GeometryReader { g in
            let side = g.size.height / model.span * model.frame
            ZStack {
                if let picture {
                    Image(decorative: picture, scale: scale).resizable().interpolation(.high)
                        .frame(width: side, height: side)
                } else if failed { instead }
            }
            .frame(width: g.size.width, height: g.size.height)
            .task(id: Wish(model: model, height: g.size.height, scale: scale)) {
                guard g.size.height > 0 else { return }
                let new = await ModelRenderer.shared?.picture(model, pixels: Int((side * scale).rounded()), line: ModelRenderer.line(model, height: g.size.height))
                guard !Task.isCancelled else { return }
                if let new { picture = new } else { failed = true }
            }
        }
    }
}
