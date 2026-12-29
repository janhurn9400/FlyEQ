import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The first thing a new user sees: a sheet of clear liquid glass across the bottom that moves to music on its own
/// (three bands and a beat) and is pulled up with a finger. Pulled high enough, or flicked, it floods the screen and
/// the setup rises in with the water. The water is a spring-chain simulation; the glass bends what lies under it
/// through a Metal lens (`waveLens` in WaveLens.metal) and shows the tone blob's rainbow glow, nothing else.
/// Picked from three prototypes by the maintainer (2026-12-16).
struct WaveIntro<Content: View>: View {
    /// Called once the setup has filled the screen.
    var onDone: () -> Void
    /// The setup, laid out full screen with the given safe area insets (the intro itself ignores the safe area).
    @ViewBuilder var content: (EdgeInsets) -> Content

    @State private var sim = WaveSim()
    @State private var energy = IntroEnergy()
    @State private var flooded = false
    @State private var touching = false
    @State private var lastTick: CGFloat = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // The outer reader keeps the safe area (for laying out the setup exactly as it will sit afterwards, so it
        // doesn't jump when the intro hands over); the inner one covers the whole screen.
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            GeometryReader { g in
                screen(size: g.size, insets: insets)
            }
            .ignoresSafeArea()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Welcome to FlyEQ")
        .accessibilityHint("Pull the wave up")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { flood() }
    }

    private func screen(size: CGSize, insets: EdgeInsets) -> some View {
            TimelineView(.animation) { ctx in
                let _ = sim.step(ctx.date, size: size, energy: energy.step(ctx.date))
                let rise = clamp(sim.waterLevel / size.height, 0, 1.2)
                ZStack {
                    WaveLayers(sim: sim, size: size, glow: scheme == .dark ? 0.3 : 0.4) {
                        title
                            .position(x: size.width / 2, y: size.height * 0.36 - rise * 120)
                            // Fades late, high up, so it is seen bending through the water for most of the pull.
                            .opacity(Double(1 - clamp((rise - 0.62) * 3.5, 0, 1)))
                    }
                    Text("Pull the wave up")
                        .font(.app(.footnote, weight: .medium))
                        .foregroundStyle(.secondary)
                        .position(x: size.width / 2, y: size.height - sim.waterLevel - 46)
                        .opacity(!touching && !flooded ? 1 : 0)
                        .animation(.easeInOut(duration: 0.3), value: touching)
                        .accessibilityHidden(true)
                    // The setup rides in with the water: it fills the screen from below as the wave floods it and
                    // covers whatever the water passes, instead of fading over it.
                    content(insets)
                        .frame(width: size.width, height: size.height)
                        .mask { WaveShape(heights: sim.surface, size: size) }
                        .opacity(flooded ? 1 : 0)
                        .animation(.easeOut(duration: 0.35), value: flooded)
                        .allowsHitTesting(false)
                }
                .frame(width: size.width, height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .background(introBackground)
            .contentShape(.rect)
            .gesture(pull(size: size), isEnabled: !flooded)
            .onTapGesture {
                guard !flooded else { return }
                sim.splash()
                energy.burst(0.5)
                IntroHaptics.tick(.soft, 0.6)
            }
    }

    private var title: some View {
        VStack(spacing: 16) {
            AppMark()
                .frame(width: 96, height: 96)
            Text("Welcome to FlyEQ")
                .font(.app(.largeTitle, weight: .bold))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
    }

    private func pull(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                touching = true
                energy.kick(speed: hypot(v.velocity.width, v.velocity.height))
                sim.finger = CGPoint(x: v.location.x, y: size.height - v.location.y)
                sim.fingerSpeed = v.velocity.height
                let lift = rubberBand(max(-v.translation.height, 0), limit: size.height * 0.5)
                sim.lift = lift
                if abs(lift - lastTick) > 50 {
                    lastTick = lift
                    IntroHaptics.tick(.soft, clamp(lift / (size.height * 0.5), 0.3, 1))
                }
            }
            .onEnded { v in
                touching = false
                sim.finger = nil
                sim.fingerSpeed = 0
                if -v.predictedEndTranslation.height > size.height * 0.55 || -v.translation.height > size.height * 0.33 {
                    flood()
                } else {
                    sim.lift = 0
                    IntroHaptics.tick(.soft, 0.5)
                }
            }
    }

    private func flood() {
        guard !flooded else { return }
        flooded = true
        sim.finger = nil
        sim.flood()
        energy.burst(1)
        IntroHaptics.success()
        Task {
            try? await Task.sleep(for: .seconds(1.3))
            onDone()
        }
    }
}

// MARK: - Simulation

/// How stirred up things are: kicked by fast drags, decays on its own. The water's music grows with it.
private final class IntroEnergy {
    private(set) var value = 0.0
    private var last: Date?

    func step(_ date: Date) -> Double {
        let dt = min(max(date.timeIntervalSince(last ?? date), 0), 0.1)
        last = date
        value *= exp(-dt * 1.1)
        return value
    }

    func kick(speed: CGFloat) { value = min(1.6, max(value, Double(speed) / 2200)) }
    func burst(_ amount: Double) { value = min(1.6, value + amount) }
}

/// Spring chain for the wave surface plus a springy water level.
private final class WaveSim {
    static let count = 64
    private var y = [CGFloat](repeating: 0, count: count)
    private var v = [CGFloat](repeating: 0, count: count)
    private var level = Spring1D(x: 0)
    private var rest: CGFloat = 0
    private var width: CGFloat = 400
    private var last: Date?
    private var time = 0.0
    private var nextBeat = 0.0
    private var beatX: CGFloat = 0.5
    private var flooding = false
    private var smoothSpeed: CGFloat = 0

    /// Finger position (x, height from the bottom) while touching.
    var finger: CGPoint?
    /// The light under the finger, 0 to 1: comes up under a touch, follows it and fades after it.
    private(set) var light: CGFloat = 0
    private(set) var lightAt = CGPoint.zero
    var fingerSpeed: CGFloat = 0
    /// How far the drag has lifted the water level.
    var lift: CGFloat = 0

    /// Current water level above the bottom edge.
    var waterLevel: CGFloat { level.x }
    /// Surface heights above the bottom edge, left to right.
    var surface: [CGFloat] { y.map { $0 + level.x } }
    /// How fast the water moves, smoothed (the lens bends more while it moves).
    var motion: CGFloat { min(smoothSpeed / 900, 1) }

    func step(_ date: Date, size: CGSize, energy: Double) {
        if rest == 0 {
            rest = size.height * 0.26
            level.x = -40   // rises in on the first frames
        }
        width = size.width
        let frame = min(max(date.timeIntervalSince(last ?? date), 0), 1.0 / 20)
        last = date
        if let finger {
            // A new touch starts where it lands; while the last light is still there, it glides over.
            let step = light < 0.02 ? 1 : 1 - exp(-CGFloat(frame) / 0.07)
            lightAt.x += (finger.x - lightAt.x) * step
            lightAt.y += (finger.y - lightAt.y) * step
        }
        light += ((finger == nil ? 0 : 1) - light) * (1 - exp(-CGFloat(frame) / (finger == nil ? 0.35 : 0.22)))
        let target = flooding ? size.height + 180 : rest + lift
        let sub = 4, dt = CGFloat(frame) / CGFloat(sub), n = Self.count
        let e = CGFloat(min(energy, 1.5))
        for _ in 0..<sub {
            time += Double(dt)
            // The beat: a soft kick every 0.48 s lifts the water in a wide bump, now in the middle, now to a side.
            if time >= nextBeat {
                nextBeat = time + 0.48
                beatX = beatX == 0.5 ? CGFloat.random(in: 0.25...0.75) : 0.5
                for i in 0..<n {
                    let d = (CGFloat(i) / CGFloat(n - 1) - beatX) / 0.16
                    v[i] += 150 * exp(-d * d)
                }
            }
            level.step(to: target, k: flooding ? 30 : 60, damping: flooding ? 9 : 11, dt: dt)
            let t = time
            // Three bands, each swelling and fading on its own slow envelope, like a mix moving through a song.
            let env1 = 0.7 + 0.3 * CGFloat(sin(2 * .pi * 0.11 * t))
            let env2 = 0.6 + 0.4 * CGFloat(sin(2 * .pi * 0.17 * t + 1.3))
            let env3 = 0.5 + 0.5 * CGFloat(sin(2 * .pi * 0.23 * t + 2.6))
            for i in 0..<n {
                let xn = CGFloat(i) / CGFloat(n - 1)
                let left = y[max(i - 1, 0)], right = y[min(i + 1, n - 1)]
                var f = 2600 * (left + right - 2 * y[i]) - 16 * y[i] - 5.5 * v[i]
                let music = (14 + 6 * e) * env1 * CGFloat(sin(2 * .pi * 0.3 * t + Double(xn) * 3.0))
                    + (8 + 4 * e) * env2 * CGFloat(sin(2 * .pi * 0.75 * t - Double(xn) * 7.0))
                    + (3.5 + 2 * e) * env3 * CGFloat(sin(2 * .pi * 1.7 * t + Double(xn) * 15.0))
                f += 14 * (music - y[i])
                if let finger {
                    let dx = (xn * width - finger.x) / (width * 0.2)
                    let w = exp(-dx * dx)
                    f += 120 * w * (clamp(finger.y - level.x, -120, 200) - y[i])
                    v[i] *= 1 - 0.12 * w
                }
                // The level's own movement sloshes the surface: the edges lag behind the middle.
                f -= level.v * 0.35 * (abs(xn - 0.5) * 2 - 0.5)
                v[i] += f * dt
            }
            for i in 0..<n { y[i] += v[i] * dt }
            let raw = v.reduce(0) { $0 + abs($1) } / CGFloat(n) + abs(level.v) * 0.5 + abs(fingerSpeed) * 0.3
            smoothSpeed += (raw - smoothSpeed) * min(dt * 4, 1)
        }
    }

    func splash() {
        let c = Int.random(in: 10..<(Self.count - 10))
        for i in 0..<Self.count { v[i] += 520 * exp(-pow(CGFloat(i - c) / 4, 2)) }
    }

    func flood() { flooding = true; lift = 0 }
}

private struct Spring1D {
    var x: CGFloat
    var v: CGFloat = 0
    mutating func step(to target: CGFloat, k: CGFloat, damping: CGFloat, dt: CGFloat) {
        v += (k * (target - x) - damping * v) * dt
        x += v * dt
    }
}

// MARK: - Drawing

/// The page behind the water seen through the liquid lens, the tone blob's still rainbow glow under the water, and
/// native clear Liquid Glass over the water.
private struct WaveLayers<Behind: View>: View {
    let sim: WaveSim
    let size: CGSize
    let glow: Double
    @ViewBuilder var behind: () -> Behind

    var body: some View {
        let surface = sim.surface
        let shape = WaveShape(heights: surface, size: size)
        let motion = sim.motion
        let rise = clamp(sim.waterLevel / size.height, 0, 1.2)
        ZStack {
            ZStack {
                introBackground
                behind()
                shape
                    .fill(AngularGradient(colors: ToneBlob.glowColors, center: UnitPoint(x: 0.5, y: 1.1)))
                    .blur(radius: 22)
                    .opacity(glow)
                // Blue light where the finger holds the water (the tone blob's grabbed rail).
                // Eased, and spreading out from the finger while it brightens.
                let light = sim.light * sim.light * (3 - 2 * sim.light)
                if light > 0.004 {
                    shape.fill(RadialGradient(colors: [AppColor.accent.opacity(0.4 * light), AppColor.accent.opacity(0)],
                                              center: UnitPoint(x: sim.lightAt.x / size.width, y: 1 - sim.lightAt.y / size.height),
                                              startRadius: 0, endRadius: size.width * (0.2 + 0.25 * light)))
                }
            }
            .layerEffect(ShaderLibrary.waveLens(.float2(size.width, size.height), .floatArray(surface.map(Float.init)),
                                                .float(0.8 + 0.5 * motion), .float(0.12 + 0.2 * motion)),
                         maxSampleOffset: CGSize(width: 200, height: 200))

            // Native Liquid Glass over the whole body of water (clear variant): the system's own lensing and
            // highlights along the surface, on top of the shader's refraction of what lies under the water.
            Color.clear
                .appGlass(.clear, in: shape)
                .opacity(Double(1 - clamp(rise - 0.8, 0, 1)))
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

/// The water body: a smooth curve through the surface points, closed along the bottom.
private struct WaveShape: Shape {
    let heights: [CGFloat]
    let size: CGSize

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard heights.count > 1 else { return p }
        let n = heights.count
        let pts = (0..<n).map { i in
            CGPoint(x: rect.minX - 8 + (rect.width + 16) * CGFloat(i) / CGFloat(n - 1), y: rect.maxY - heights[i])
        }
        p.move(to: pts[0])
        for i in 1..<n {
            let a = pts[i - 1], b = pts[i]
            p.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
            if i == n - 1 { p.addLine(to: b) }
        }
        p.addLine(to: CGPoint(x: rect.maxX + 8, y: rect.maxY + 60))
        p.addLine(to: CGPoint(x: rect.minX - 8, y: rect.maxY + 60))
        p.closeSubpath()
        return p
    }
}

// MARK: - Helpers

/// The page under the water: the system background, as the setup's own plain background.
private var introBackground: Color {
    #if os(iOS)
    Color(uiColor: .systemBackground)
    #else
    Color(nsColor: .windowBackgroundColor)
    #endif
}

/// Light ticks while pulling on the iPhone; on the Mac only the trackpad's click when the wave floods.
private enum IntroHaptics {
    enum Style { case soft }

    #if os(iOS)
    @MainActor static let soft = UIImpactFeedbackGenerator(style: .soft)
    @MainActor static func tick(_ style: Style, _ intensity: CGFloat) { soft.impactOccurred(intensity: intensity) }
    @MainActor static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    #else
    @MainActor static func tick(_ style: Style, _ intensity: CGFloat) {}
    @MainActor static func success() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
    #endif

    /// Reduce Motion: the setup starts without the intro.
    @MainActor static var reduceMotion: Bool {
        #if os(iOS)
        UIAccessibility.isReduceMotionEnabled
        #else
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }
}

extension WaveIntro where Content == EmptyView {
    /// Whether the intro should play (not with Reduce Motion).
    @MainActor static var plays: Bool { !IntroHaptics.reduceMotion }
}

private func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(max(v, lo), hi) }

/// iOS-style resistance past `limit`.
private func rubberBand(_ x: CGFloat, limit: CGFloat, c: CGFloat = 0.55) -> CGFloat {
    guard x > limit else { return x }
    let over = x - limit
    return limit + (1 - 1 / (over * c / limit + 1)) * limit
}
