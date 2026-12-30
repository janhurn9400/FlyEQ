import RaceKit
import SwiftUI

/// A long press on a model takes it from its place to the middle of the page, which gets blurred. One finger (Mac: click and
/// drag) pulls it away and the page gets clear again; let go, it returns to its place. Two fingers turn it, on the Mac on the
/// trackpad. A tap or Esc sends it home as well. Mirror of Android's ModelStage.kt.
@MainActor @Observable
final class ModelStage {
    /// Where the model stands and how it is turned. Way, pull and turn are animated apart (`Animated`): a finger that
    /// moves a little during the long press must not cut the way to the middle short.
    struct Place: Equatable {
        /// 0 at home, 1 in the middle.
        var way = 0.0
        /// Pulled away from the middle by a finger, in points.
        var pulled = CGSize.zero
    }

    /// In degrees, on top of how the model rests. On its own, so that turning concerns the model alone and not the page behind it.
    struct Turn: Equatable {
        var yaw = 0.0
        var pitch = 0.0
    }

    private(set) var model: BudsModel?
    /// Its place on the page, in window coordinates.
    var home = CGRect.zero
    private(set) var place = Place()
    private(set) var turned = Turn()
    private(set) var closing = false
    /// The finger that took the model from the page is still down.
    var held = false
    var turning = false
    /// As drawn last: a spring that is caught midway goes on from there.
    @ObservationIgnored var drawn = Place()
    @ObservationIgnored var drawnTurn = Turn()
    @ObservationIgnored var still = false
    #if DEBUG
    /// Debug launch argument `-showModel`: the headphones or the pair go to the middle by themselves.
    var opensFirst = false
    #endif

    /// Pulled this far, the page behind is clear.
    private static let reach = 240.0
    private static let degrees = 0.55
    private static let tip = 65.0

    /// How much of the blur and the hint shows is `veil` × `cover`, 0 to 1 each: on the way, and by how far it is pulled away.
    var veil: Double { closing ? 0 : place.way }
    /// Stays as it was on letting go, else the page would blur again on the way home.
    var cover: Double { released ?? max(0, 1 - hypot(place.pulled.width, place.pulled.height) / Self.reach) }
    private var released: Double?
    /// The turning model is drawn at home: the still picture may go and the way begins.
    private(set) var standing = false
    /// Back home, it gives way to the still picture.
    private(set) var faded = false

    func open(_ model: BudsModel, from home: CGRect) {
        guard self.model == nil else { return }
        self.model = model
        self.home = home
        place = Place()
        turned = Turn()
        drawn = place
        drawnTurn = turned
        closing = false
        released = nil
        standing = false
        faded = false
    }

    /// The turning model was drawn for the first time, still at home.
    func arrived() {
        guard model != nil, !standing else { return }
        standing = true
        guard !closing else { return }
        // On its way up it turns a little, so that one sees it is not a drawing.
        withAnimation(still ? nil : .spring(duration: 0.7, bounce: 0.2)) {
            place.way = 1
            if !still { turned.yaw = 25 }
        }
    }

    /// Two fingers, in points.
    func turn(_ by: CGSize) {
        guard !closing, model != nil else { return }
        var t = drawnTurn
        t.yaw += by.width * Self.degrees
        // Upwards and downwards it only tips, ever harder towards the end.
        t.pitch = min(max(t.pitch - by.height * Self.degrees * max(0, 1 - abs(t.pitch) / Self.tip), -Self.tip), Self.tip)
        drawnTurn = t
        atOnce { turned = t }
    }

    /// It turns on for a while, `speed` in points per second.
    func spin(_ speed: CGFloat) {
        guard !closing, !still, model != nil, abs(speed) > 60 else { return }
        // The curve begins with exactly this speed: 6 times the way in 1.6 s.
        withAnimation(.timingCurve(0.1, 0.6, 0.2, 1, duration: 1.6)) { turned.yaw += speed * Self.degrees * 1.6 / 6 }
    }

    /// One finger, in points.
    func pull(_ by: CGSize) {
        guard !closing, model != nil else { return }
        var p = place
        p.pulled = CGSize(width: drawn.pulled.width + by.width, height: drawn.pulled.height + by.height)
        drawn.pulled = p.pulled
        atOnce { place = p }
    }

    private func atOnce(_ change: () -> Void) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t, change)
    }

    func recentre() {
        guard !closing else { return }
        withAnimation(still ? nil : .spring(duration: 0.4, bounce: 0.25)) { place.pulled = .zero }
    }

    /// The finger let go, `speed` in points per second: home, or back into the middle after a touch that hardly moved it.
    func letGo(_ speed: CGSize) {
        if hypot(place.pulled.width, place.pulled.height) > 48 || hypot(speed.width, speed.height) > 700 { close() } else { recentre() }
    }

    /// Home, turning the short way to its resting position.
    func close() {
        guard model != nil, !closing else { return }
        released = cover
        withAnimation(still ? nil : .spring(duration: 0.65, bounce: 0.14), completionCriteria: .removed) {
            closing = true
            place = Place()
            turned = Turn(yaw: (drawnTurn.yaw / 360).rounded() * 360)
        } completion: {
            // The still picture is there again, and the model fades out over it: no jump, however small.
            self.standing = false
            withAnimation(self.still ? nil : .easeOut(duration: 0.18)) { self.faded = true } completion: {
                self.model = nil
                self.closing = false
                self.turning = false
                self.released = nil
                self.place = Place()
                self.turned = Turn()
            }
        }
    }
}

extension EnvironmentValues {
    /// Nil: models on this page cannot be taken from it.
    @Entry var modelStage: ModelStage?
}

extension View {
    /// The page whose models can be taken from it (`RestingModel`): it gets blurred while one stands in its middle.
    func modelStage() -> some View { modifier(ModelStagePage()) }
}

private struct ModelStagePage: ViewModifier {
    @State private var stage = ModelStage()
    @Environment(\.isOnScreen) private var isOnScreen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        Animated(animatableData: stage.veil) { veil in
            Animated(animatableData: stage.cover) { cover in
                content.blur(radius: 14 * max(0, veil * cover))
            }
        }
            .environment(\.modelStage, stage)
            .accessibilityHidden(stage.model != nil)
            .overlay { if let model = stage.model { StagedModel(stage: stage, model: model).ignoresSafeArea() } }
            .onChange(of: reduceMotion, initial: true) { stage.still = reduceMotion }
            // Mac: the menu closed meanwhile; it opens as usual next time.
            .onChange(of: isOnScreen) { _, seen in if !seen { stage.close() } }
            #if DEBUG
            .task { if ProcessInfo.processInfo.arguments.contains("-showModel") { stage.opensFirst = true } }
            #endif
            .sensoryFeedback(trigger: stage.model == nil) { _, gone in
                #if os(macOS)
                gone ? nil : .alignment
                #else
                gone ? .impact(weight: .light) : .impact(weight: .medium)
                #endif
            }
            .sensoryFeedback(.impact(weight: .light), trigger: stage.turning) { _, on in on }
    }
}

/// A resting model that a long press takes to the page's `ModelStage`. The finger may go on pulling it right away.
struct RestingModel<Instead: View>: View {
    let model: BudsModel
    let name: LocalizedStringKey
    @ViewBuilder var instead: Instead
    @Environment(\.modelStage) private var stage
    @State private var home = CGRect.zero

    var body: some View {
        ModelPicture(model: model) { instead }
            .opacity(stage?.model == model && stage?.standing == true ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                home = $0
                if stage?.model == model { stage?.home = $0 }
            }
            .contentShape(.rect)
            .modifier(TakesModel(stage: stage) { stage?.open(model, from: home) })
            #if DEBUG
            .task(id: stage?.opensFirst) {
                guard stage?.opensFirst == true, model.part != .case else { return }
                try? await Task.sleep(for: .seconds(1.5))
                stage?.open(model, from: home)
            }
            #endif
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isImage)
            .accessibilityAction(named: "Look at It in 3D") { stage?.open(model, from: home) }
    }
}

private struct TakesModel: ViewModifier {
    let stage: ModelStage?
    let open: () -> Void

    func body(content: Content) -> some View {
        #if os(macOS)
        content.gesture(LongPressGesture(minimumDuration: 0.35).sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                guard case .second(true, let drag) = value, let stage else { return }
                if !stage.held { stage.held = true; last = .zero; open() }
                guard let drag else { return }
                stage.pull(CGSize(width: drag.translation.width - last.width, height: drag.translation.height - last.height))
                last = drag.translation
            }
            .onEnded { value in
                guard let stage else { return }
                stage.held = false
                if case .second(true, let drag?) = value { stage.letGo(drag.velocity) } else { stage.recentre() }
            }, isEnabled: stage != nil)
        #else
        content.gesture(LongPress(stage: stage, open: open))
        #endif
    }

    #if os(macOS)
    @State private var last = CGSize.zero
    #endif
}

#if os(iOS)
/// UIKit's own long press: it goes on reporting the finger afterwards and leaves scrolling to the list.
private struct LongPress: UIGestureRecognizerRepresentable {
    let stage: ModelStage?
    let open: () -> Void

    final class Memory { var last = CGPoint.zero }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Memory { Memory() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let r = UILongPressGestureRecognizer()
        r.minimumPressDuration = 0.35
        return r
    }

    func updateUIGestureRecognizer(_ r: UILongPressGestureRecognizer, context: Context) { r.isEnabled = stage != nil }

    func handleUIGestureRecognizerAction(_ r: UILongPressGestureRecognizer, context: Context) {
        guard let stage else { return }
        let at = r.location(in: nil)
        switch r.state {
        case .began:
            stage.held = true
            open()
        case .changed:
            let last = context.coordinator.last
            if !stage.turning { stage.pull(CGSize(width: at.x - last.x, height: at.y - last.y)) }
        case .ended:
            stage.held = false
            if !stage.turning { stage.letGo(.zero) }
        default:
            stage.held = false
            stage.recentre()
        }
        context.coordinator.last = at
    }
}
#endif

/// Over the whole page.
private struct StagedModel: View {
    let stage: ModelStage
    let model: BudsModel

    var body: some View {
        GeometryReader { g in
            let page = g.frame(in: .global)
            // Only somewhat larger than on the page, and never beyond the screen, whichever way it is turned.
            let height = min(0.85 * model.span, (min(page.width, page.height - 96) * model.span / model.frame))
            ZStack(alignment: .bottom) {
                TouchSurface(stage: stage)
                Text(hint)
                    .font(.app(.footnote, weight: .medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.bottom, max(g.safeAreaInsets.bottom, 0) + 28)
                    .opacity(stage.veil * stage.cover)
                    .allowsHitTesting(false)
                standing(height, home: stage.home.offsetBy(dx: -page.minX, dy: -page.minY), page: page.size)
                    .opacity(stage.faded ? 0 : 1)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Look at It in 3D")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction { stage.close() }
        .accessibilityAction(.escape) { stage.close() }
    }

    private func standing(_ height: CGFloat, home: CGRect, page: CGSize) -> some View {
        let side = height / model.span * model.frame
        let place = stage.place
        return Animated(animatableData: AnimatablePair(place.pulled.width, place.pulled.height)) { pulled in
            let _ = { stage.drawn.pulled = CGSize(width: pulled.first, height: pulled.second) }()
            Animated(animatableData: place.way) { way in
                let size = max(home.height + (height - home.height) * way, 1)
                // As wide a line on the screen at every size, else it jumps when the still picture takes over.
                TurningModel(stage: stage, model: model, line: ModelRenderer.line(model, height: size), light: min(max(way, 0), 1))
                .frame(width: side, height: side)
                // By the system, not in the drawing: size and place have to change in the same frame.
                .scaleEffect(size / height)
                .position(x: home.midX + (page.width / 2 - home.midX) * way, y: home.midY + (page.height / 2 - home.midY) * way)
            }
            .offset(x: pulled.first, y: pulled.second)
        }
    }

    private var hint: LocalizedStringKey {
        #if os(macOS)
        "Turn it with two fingers on the trackpad. Drag it away to put it back."
        #else
        "Turn it with two fingers. Pull it away with one to put it back."
        #endif
    }
}

/// The only view that follows the turning.
private struct TurningModel: View {
    let stage: ModelStage
    let model: BudsModel
    let line: Float
    /// At home it is drawn like an icon, on its way up the light goes on.
    let light: Double

    var body: some View {
        Animated(animatableData: AnimatablePair(stage.turned.yaw, stage.turned.pitch)) { turn in
            let _ = { stage.drawnTurn = .init(yaw: turn.first, pitch: turn.second) }()
            ModelCanvas(subject: .model(model, ModelPose(yaw: model.rest + turn.first, pitch: turn.second, light: light)), line: line, drawn: stage.arrived)
        }
    }
}

/// Its content at every step of an animation of `animatableData`, whatever else changes meanwhile without one.
struct Animated<Value: VectorArithmetic, Content: View>: View, @preconcurrency Animatable {
    var animatableData: Value
    @ViewBuilder let content: (Value) -> Content

    var body: some View { content(animatableData) }
}

#if os(iOS)
/// One finger pulls, two turn, a tap closes: UIKit's pan knows how many fingers are down, SwiftUI's drag does not.
private struct TouchSurface: UIViewRepresentable {
    let stage: ModelStage

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Hands.pan))
        pan.maximumNumberOfTouches = 2
        pan.allowedScrollTypesMask = .all // iPad with a trackpad: two fingers there scroll
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Hands.tap)))
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
    func makeCoordinator() -> Hands { Hands(stage) }

    @MainActor final class Hands: NSObject {
        let stage: ModelStage
        init(_ stage: ModelStage) { self.stage = stage }

        @objc func tap() { stage.close() }

        @objc func pan(_ r: UIPanGestureRecognizer) {
            let by = r.translation(in: nil), speed = r.velocity(in: nil)
            r.setTranslation(.zero, in: nil)
            switch r.state {
            case .began, .changed:
                // With the finger that took the model from the page still down, this is already the second one.
                if !stage.turning, stage.held || r.numberOfTouches != 1 {
                    stage.turning = true
                    stage.recentre()
                }
                if stage.turning { stage.turn(CGSize(width: by.x, height: by.y)) } else { stage.pull(CGSize(width: by.x, height: by.y)) }
            case .ended where !stage.turning:
                stage.letGo(CGSize(width: speed.x, height: speed.y))
            case .ended, .cancelled, .failed:
                if stage.turning { stage.turning = false; stage.spin(speed.x) } else { stage.recentre() }
            default: break
            }
        }
    }
}
#else
/// Click and drag pulls, two fingers on the trackpad (or the wheel) turn, a click or Esc closes: SwiftUI reports no scrolling
/// outside a scroll view.
private struct TouchSurface: NSViewRepresentable {
    let stage: ModelStage

    func makeNSView(context: Context) -> Surface { Surface(stage) }
    func updateNSView(_ view: Surface, context: Context) {}

    final class Surface: NSView {
        let stage: ModelStage
        private var moved = false
        private var last = CGPoint.zero
        private var speed = CGSize.zero
        private var time = 0.0

        init(_ stage: ModelStage) { self.stage = stage; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }

        override var mouseDownCanMoveWindow: Bool { false }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
        override func cancelOperation(_ sender: Any?) { stage.close() }
        override func keyDown(with event: NSEvent) { interpretKeyEvents([event]) }

        override func mouseDown(with event: NSEvent) {
            moved = false
            speed = .zero
            last = event.locationInWindow
            time = event.timestamp
        }

        override func mouseDragged(with event: NSEvent) {
            let at = event.locationInWindow
            let by = CGSize(width: at.x - last.x, height: last.y - at.y) // AppKit counts upwards
            if !moved, hypot(by.width, by.height) < 3 { return }
            moved = true
            let dt = max(event.timestamp - time, 0.004)
            speed = CGSize(width: by.width / dt, height: by.height / dt)
            last = at
            time = event.timestamp
            stage.pull(by)
        }

        override func mouseUp(with event: NSEvent) {
            guard moved else { return stage.close() }
            stage.letGo(event.timestamp - time > 0.1 ? .zero : speed)
        }

        /// The trackpad goes on for a while by itself after the fingers left, so the model turns on without our help.
        override func scrollWheel(with event: NSEvent) {
            let k = (event.hasPreciseScrollingDeltas ? 1.0 : 10) * (event.isDirectionInvertedFromDevice ? 1 : -1)
            stage.turn(CGSize(width: event.scrollingDeltaX * k, height: event.scrollingDeltaY * k))
        }
    }
}
#endif
