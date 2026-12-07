// Renders the README banner in the mood of the app's simple EQ: white and airy, with the pastel light the
// Liquid Glass blob throws (pink, violet, sky) and a pane of frosted glass. Avenir Next, no system font.
// Usage (from the repo root):  swift scripts/render-readme-cards.swift
// Writes docs/images/banner.png (rounded, for the README) and docs/images/social-preview.png (square corners,
// for GitHub's Settings › General › Social preview).
import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

let pink = Color(hex: 0xF6A3E4), violet = Color(hex: 0xA98EFF), sky = Color(hex: 0x86D8FA), lilac = Color(hex: 0xD9C4FF)
let ink = Color(hex: 0x15151F), muted = Color(hex: 0x6B6B7E)
let curveColors = [Color(hex: 0xE57BDA), Color(hex: 0x9A7BFF), Color(hex: 0x52B8F5)]

/// The FlyEQ mark: five bars on the blue-violet tile, as the app icon.
struct Mark: View {
    let side: CGFloat
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.25, green: 0.55, blue: 1), Color(red: 0.55, green: 0.32, blue: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Canvas { ctx, size in
                let w = size.width, h = size.height
                let heights: [CGFloat] = [0.34, 0.56, 0.42, 0.66, 0.48]
                let bar = w * 0.085, gap = (w * 0.6 - bar * 5) / 4, x0 = w * 0.2
                for (i, hh) in heights.enumerated() {
                    let x = x0 + CGFloat(i) * (bar + gap)
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: h * 0.8 - h * hh, width: bar, height: h * hh),
                                  cornerRadius: bar / 2), with: .color(.white))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.225, style: .continuous))
        .shadow(color: violet.opacity(0.4), radius: side * 0.25, y: side * 0.08)
    }
}

/// A smooth EQ curve in the blob's colours with a soft glow.
struct Curve: View {
    let levels: [Double]
    var body: some View {
        Canvas { ctx, size in
            let pts = levels.enumerated().map { i, v in
                CGPoint(x: size.width * CGFloat(i) / CGFloat(levels.count - 1), y: size.height * (0.5 - 0.42 * v))
            }
            var path = Path()
            path.move(to: pts[0])
            for i in 1..<pts.count {
                let a = pts[i - 1], b = pts[i], mx = (a.x + b.x) / 2
                path.addCurve(to: b, control1: CGPoint(x: mx, y: a.y), control2: CGPoint(x: mx, y: b.y))
            }
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: curveColors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
            var glow = ctx
            glow.addFilter(.blur(radius: 14))
            glow.opacity = 0.7
            glow.stroke(path, with: shading, style: StrokeStyle(lineWidth: 12, lineCap: .round))
            ctx.stroke(path, with: shading, style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
    }
}

struct Banner: View {
    var rounded = true
    var body: some View {
        ZStack {
            Color.white
            // The blob's light: soft, overlapping pastel glows, strongest on the right.
            ZStack {
                Circle().fill(pink).frame(width: 520).position(x: 860, y: 170)
                Circle().fill(violet).frame(width: 480).position(x: 780, y: 520)
                Circle().fill(sky).frame(width: 560).position(x: 1170, y: 470)
                Circle().fill(lilac).frame(width: 420).position(x: 1130, y: 90)
                Circle().fill(pink).frame(width: 360).position(x: 40, y: 660).opacity(0.5)
            }
            .opacity(0.62)
            .blur(radius: 95)
            // A pane of frosted glass over the light, with the EQ curve on it.
            RoundedRectangle(cornerRadius: 46, style: .continuous)
                .fill(.white.opacity(0.38))
                .overlay(
                    RoundedRectangle(cornerRadius: 46, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white, .white.opacity(0.35)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.5))
                .overlay(Curve(levels: [0.15, 0.55, 0.4, -0.05, -0.3, -0.1, 0.25, 0.6, 0.45, 0.2]).padding(.horizontal, 48).padding(.vertical, 90))
                .shadow(color: violet.opacity(0.22), radius: 40, y: 18)
                .frame(width: 470, height: 330)
                .position(x: 985, y: 320)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 22) {
                    Mark(side: 84)
                    Text("FlyEQ").font(.custom("AvenirNext-Bold", size: 100)).foregroundStyle(ink)
                }
                Text("A real EQ, tuned to your ears,\nfor Airoha AB157x earbuds")
                    .font(.custom("AvenirNext-Medium", size: 32))
                    .foregroundStyle(muted)
                    .lineSpacing(4)
                    .padding(.top, 18)
                Text("iPhone · Mac · Android")
                    .font(.custom("AvenirNext-DemiBold", size: 21))
                    .tracking(2)
                    .foregroundStyle(LinearGradient(colors: curveColors, startPoint: .leading, endPoint: .trailing))
                    .padding(.top, 30)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 84)
            if rounded {
                RoundedRectangle(cornerRadius: 44, style: .continuous).strokeBorder(Color(hex: 0xE8E6F0), lineWidth: 2)
            }
        }
        .frame(width: 1280, height: 640)
        .clipShape(RoundedRectangle(cornerRadius: rounded ? 44 : 0, style: .continuous))
        .compositingGroup()
    }
}

@MainActor func write(_ view: some View, _ name: String) {
    let r = ImageRenderer(content: view)
    r.scale = 1
    let rep = NSBitmapImageRep(cgImage: r.cgImage!)
    let path = FileManager.default.currentDirectoryPath + "/docs/images/" + name + ".png"
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote", path)
}

MainActor.assumeIsolated {
    write(Banner(), "banner")
    write(Banner(rounded: false), "social-preview")
}
