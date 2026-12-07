import RaceKit
import SwiftUI

/// Soft colour blobs drifting over a light or dark base (follows the colour scheme).
/// `phase` = nil animates; a value freezes one frame (for the exported image).
struct AuraBlobs: View {
    let theme: PresetTheme
    var phase: Double?
    /// false: blobs only (behind Liquid Glass, which brings the light or dark look itself).
    var showsBase = true
    /// Behind glass only: how strongly the blobs glow (the menu uses a calmer aura than the share popup).
    var intensity = 1.0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let plain = theme.plain {
            // Plain card: only the light or dark base, no aura.
            if showsBase { Self.base(plain) } else { Color.clear }
        } else if let phase {
            blobs(phase)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { ctx in
                // About one loop every 10 s: visibly alive, still calm.
                blobs(ctx.date.timeIntervalSinceReferenceDate * 2.6)
            }
        }
    }

    static func base(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.07, green: 0.07, blue: 0.11) : Color(red: 0.95, green: 0.95, blue: 0.97)
    }

    /// Five blobs, each on its own slow Lissajous path.
    private static let paths: [(sx: Double, sy: Double, ox: Double, oy: Double, size: Double)] = [
        (0.21, 0.17, 0.0, 1.3, 0.85), (0.16, 0.23, 2.1, 0.4, 0.7), (0.26, 0.19, 4.0, 2.6, 0.75),
        (0.18, 0.29, 5.3, 3.7, 0.6), (0.23, 0.14, 1.2, 5.1, 0.65),
    ]

    private func blobs(_ t: Double) -> some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, d = max(w, h)
            ZStack {
                if showsBase { Self.base(scheme) }
                ZStack {
                    ForEach(Self.paths.indices, id: \.self) { i in
                        let p = Self.paths[i]
                        Circle()
                            .fill(theme.colors[(i * 2) % theme.colors.count])
                            // Behind glass: smaller, so the desktop behind stays visible between them.
                            .frame(width: d * p.size * (showsBase ? 0.8 : 0.5), height: d * p.size * (showsBase ? 0.8 : 0.5))
                            .position(x: w * (0.5 + 0.38 * sin(t * p.sx + p.ox)), y: h * (0.5 + 0.38 * cos(t * p.sy + p.oy)))
                    }
                }
                .opacity(showsBase ? 0.6 : 0.65 * intensity)
                .blur(radius: d * 0.15)
            }
            .drawingGroup()
        }
        .clipped()
    }
}

/// The shared image: blobs, a frosted panel with name, curve and QR code. Built without materials so
/// `ImageRenderer` gives the same picture as the screen.
struct PresetPoster: View {
    static let size = CGSize(width: 400, height: 640)

    let preset: SharedPreset
    let link: String?
    let phase: Double
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = PresetTheme.at(preset.theme)
        ZStack {
            AuraBlobs(theme: theme, phase: phase)
            VStack(spacing: 14) {
                PosterHeader(preset: preset)
                Text(preset.name)
                    .font(.custom("AvenirNext-Bold", size: 28))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                PosterSubtitle(preset: preset)
                PosterCurve(bands: preset.displayBands, theme: theme)
                    .frame(height: 56)
                if let link {
                    QRPlate(link: link, theme: theme)
                        .frame(width: 210, height: 210)
                    Text("Scan with your camera to open it in FlyEQ")
                        .font(.custom("AvenirNext-Medium", size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.5))
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .strokeBorder(.white.opacity(scheme == .dark ? 0.18 : 0.7), lineWidth: 1)
            }
            .padding(26)
        }
        .foregroundStyle(.primary)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    /// The poster as PNG at 3× (1200 × 1920 px), in the given colour scheme (plain themes bring their own).
    @MainActor
    static func png(preset: SharedPreset, link: String?, phase: Double, scheme: ColorScheme) -> Data? {
        let renderer = ImageRenderer(content: PresetPoster(preset: preset, link: link, phase: phase)
            .environment(\.colorScheme, PresetTheme.at(preset.theme).plain ?? scheme))
        renderer.scale = 3
        return renderer.cgImage?.pngData
    }
}

struct PosterHeader: View {
    let preset: SharedPreset

    var body: some View {
        HStack(spacing: 8) {
            AppMark().environment(\.colorScheme, .light).frame(width: 22, height: 22)
            Text("FlyEQ").font(.custom("AvenirNext-Bold", size: 14))
            Spacer()
            Text(preset.posterModeTitle.uppercased())
                .font(.custom("AvenirNext-DemiBold", size: 9))
                .tracking(0.8)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.primary.opacity(0.08), in: .capsule)
        }
    }
}

struct PosterSubtitle: View {
    let preset: SharedPreset

    var body: some View {
        HStack(spacing: 6) {
            Text("Base: \(preset.posterBaseTitle)")
            if let author = preset.author {
                Text("·")
                Text(author).lineLimit(1)
            }
        }
        .font(.custom("AvenirNext-Medium", size: 13))
        .foregroundStyle(.secondary)
    }
}

/// White plate (contrast for scanners) with the styled QR code.
struct QRPlate: View {
    let link: String
    let theme: PresetTheme

    var body: some View {
        QRCodeView(text: link, ink: theme.ink)
            .padding(14)
            .background(.white, in: .rect(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}

/// The user's curve, stroked with the theme's colours, soft fill to the 0 dB line.
struct PosterCurve: View {
    let bands: [PEQBand]
    let theme: PresetTheme
    /// Left to right colours of the line; the theme's when nil.
    var colors: [Color]?
    nonisolated private static let fMin = 20.0, fMax = 20000.0
    nonisolated private static let samples: [Double] = (0...120).map { fMin * pow(fMax / fMin, Double($0) / 120) }

    var body: some View {
        Canvas { ctx, size in
            let resp = AirohaPEQ.responseDB(bands, at: Self.samples)
            let peak = max(6, resp.map(abs).max() ?? 0)
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: CGFloat(i) / CGFloat(Self.samples.count - 1) * size.width,
                        y: size.height / 2 - CGFloat(resp[i] / peak) * (size.height / 2 - 3))
            }
            var line = Path()
            for i in Self.samples.indices { i == 0 ? line.move(to: pt(i)) : line.addLine(to: pt(i)) }
            var fill = line
            fill.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            fill.addLine(to: CGPoint(x: 0, y: size.height / 2))
            fill.closeSubpath()
            let colors = self.colors ?? [theme.colors[0], theme.colors[4], theme.colors[8]]
            let gradient = GraphicsContext.Shading.linearGradient(Gradient(colors: colors), startPoint: .zero,
                                                                  endPoint: CGPoint(x: size.width, y: 0))
            var zero = Path()
            zero.move(to: CGPoint(x: 0, y: size.height / 2)); zero.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            ctx.stroke(zero, with: .color(.secondary.opacity(0.4)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            ctx.opacity = 0.22
            ctx.fill(fill, with: gradient)
            ctx.opacity = 1
            ctx.stroke(line, with: gradient, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
    }
}
