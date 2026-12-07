// Renders the README banner in the mood of the app's simple EQ: white and airy, with the Liquid Glass blob at rest
// and the pastel light it throws (pink, violet, sky). Inter (rsms.me/inter, SIL OFL, bundled in scripts/assets/fonts),
// which sits close to the apps' system font without being it.
// Usage (from the repo root):  swift scripts/render-readme-cards.swift
// Writes docs/images/banner.png (rounded, for the README), docs/images/social-preview.png (square corners,
// for GitHub's Settings › General › Social preview) and the section cards docs/images/card-*.png.
import AppKit
import SwiftUI
import CoreText

for name in ["InterDisplay-Bold", "Inter-Medium", "Inter-Bold"] {
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/scripts/assets/fonts/\(name).ttf")
    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
}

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

struct Banner: View {
    var rounded = true
    var body: some View {
        ZStack {
            Color.white
            // The blob's light: soft, overlapping pastel glows, strongest on the right.
            ZStack {
                Circle().fill(pink).frame(width: 480).position(x: 760, y: 60)
                Circle().fill(lilac).frame(width: 440).position(x: 1250, y: 40)
                Circle().fill(violet).frame(width: 420).position(x: 700, y: 640)
                Circle().fill(sky).frame(width: 520).position(x: 1260, y: 620)
                Circle().fill(pink).frame(width: 360).position(x: 20, y: 680).opacity(0.6)
            }
            .opacity(0.5)
            .blur(radius: 95)
            // The simple EQ's Liquid Glass blob at rest (bass, mids and treble at 0 dB), cut out of an editor
            // screenshot (scripts/assets/blob.png), so it is the app's own glass.
            Image(nsImage: NSImage(contentsOfFile: FileManager.default.currentDirectoryPath + "/scripts/assets/blob.png")!)
                .resizable().interpolation(.high)
                .frame(width: 560, height: 556)
                .position(x: 975, y: 330)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 22) {
                    Mark(side: 84)
                    Text("FlyEQ").font(.custom("InterDisplay-Bold", size: 100)).tracking(-2.5).foregroundStyle(ink)
                }
                Text("A real EQ, tuned to your ears,\nfor Airoha AB157x earbuds")
                    .font(.custom("Inter-Medium", size: 30))
                    .foregroundStyle(muted)
                    .lineSpacing(4)
                    .padding(.top, 18)
                Text("iPhone · Mac · Android")
                    .font(.custom("Inter-Bold", size: 18))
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


/// An EQ response like the app draws it: peaking bells summed in dB over a log frequency axis.
func response(_ bells: [(f: Double, g: Double, oct: Double)], points: Int = 160) -> [Double] {
    (0..<points).map { i in
        let f = 20 * pow(1000, Double(i) / Double(points - 1))
        return bells.reduce(0) { acc, b in let d = log2(f / b.f) / b.oct; return acc + b.g * exp(-d * d * 0.9) }
    }
}

/// The app's response curve: a round-capped line over a soft fill down to 0 dB, with the editor's faint grid.
struct CurveArt: View {
    let values: [Double]
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, gMax = 7.0
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: w * CGFloat(i) / CGFloat(values.count - 1), y: h / 2 - CGFloat(values[i] / gMax) * h / 2)
            }
            for k in 0...6 {
                var g = Path(); let x = w * CGFloat(k) / 6
                g.move(to: CGPoint(x: x, y: 0)); g.addLine(to: CGPoint(x: x, y: h))
                ctx.stroke(g, with: .color(ink.opacity(0.05)), lineWidth: 1.5)
            }
            var zero = Path(); zero.move(to: CGPoint(x: 0, y: h / 2)); zero.addLine(to: CGPoint(x: w, y: h / 2))
            ctx.stroke(zero, with: .color(ink.opacity(0.12)), lineWidth: 2)
            var line = Path()
            for i in values.indices { i == 0 ? line.move(to: pt(i)) : line.addLine(to: pt(i)) }
            var area = line
            area.addLine(to: CGPoint(x: w, y: h / 2)); area.addLine(to: CGPoint(x: 0, y: h / 2)); area.closeSubpath()
            let grad = Gradient(colors: curveColors)
            ctx.fill(area, with: .linearGradient(Gradient(colors: curveColors.map { $0.opacity(0.18) }),
                                                 startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
            ctx.stroke(line, with: .linearGradient(grad, startPoint: .zero, endPoint: CGPoint(x: w, y: 0)),
                       style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        }
    }
}

/// A section title card for the README: eyebrow, title and one line, with an EQ curve on the right.
struct Card: View {
    let eyebrow: String, title: String, line: String, curve: [Double]
    var body: some View {
        ZStack {
            Color.white
            ZStack {
                Circle().fill(pink).frame(width: 380).position(x: 640, y: 20)
                Circle().fill(lilac).frame(width: 360).position(x: 1180, y: 10)
                Circle().fill(violet).frame(width: 340).position(x: 900, y: 330)
                Circle().fill(sky).frame(width: 400).position(x: 1260, y: 300)
                Circle().fill(pink).frame(width: 280).position(x: 10, y: 320).opacity(0.6)
            }
            .opacity(0.45)
            .blur(radius: 80)
            CurveArt(values: curve)
                .frame(width: 400, height: 200)
                .position(x: 1020, y: 160)
            VStack(alignment: .leading, spacing: 0) {
                Text(eyebrow.uppercased())
                    .font(.custom("Inter-Bold", size: 18)).tracking(3)
                    .foregroundStyle(LinearGradient(colors: curveColors, startPoint: .leading, endPoint: .trailing))
                Text(title).font(.custom("InterDisplay-Bold", size: 66)).tracking(-1.5).foregroundStyle(ink)
                    .padding(.top, 10)
                Text(line).font(.custom("Inter-Medium", size: 27)).foregroundStyle(muted)
                    .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 84)
            RoundedRectangle(cornerRadius: 40, style: .continuous).strokeBorder(Color(hex: 0xE8E6F0), lineWidth: 2)
        }
        .frame(width: 1280, height: 320)
        .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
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
    // One card per README section, each with the curve of one of the demo EQs.
    write(Card(eyebrow: "New in 0.8", title: "Made for your ears", line: "Personal Tuning and Find my sound",
               curve: response([(60, 2.5, 1.2), (3000, 3.5, 1.0), (10000, 2.0, 1.2)])), "card-new")
    write(Card(eyebrow: "iPhone", title: "In your pocket", line: "Liquid Glass, widgets and the Dynamic Island",
               curve: response([(70, 4.5, 1.3), (900, -1.5, 1.4), (9000, 3.0, 1.4)])), "card-iphone")
    write(Card(eyebrow: "Mac", title: "In your menu bar", line: "There is no official app, so here is one",
               curve: response([(120, -2.0, 1.5), (2200, 4.5, 1.1), (8000, -1.0, 1.5)])), "card-mac")
    write(Card(eyebrow: "Android", title: "On your home screen", line: "Material 3 Expressive, the same features",
               curve: response([(55, 6.0, 1.2), (400, 1.0, 1.0), (6000, -2.0, 1.6)])), "card-android")
    write(Card(eyebrow: "Install", title: "Get FlyEQ", line: "Free, for iPhone, Mac and Android",
               curve: response([(200, 3.0, 1.6), (2500, -1.5, 1.2), (12000, -3.0, 1.2)])), "card-install")
    write(Card(eyebrow: "Your earbuds", title: "Chips and safety", line: "What works, and why nothing can break",
               curve: response([(40, -1.0, 1.5), (5000, 3.0, 1.3), (14000, 4.0, 1.0)])), "card-earbuds")
    write(Card(eyebrow: "Open source", title: "Build it yourself", line: "Swift, Kotlin and a lot of tests",
               curve: response([(100, 1.5, 1.6), (1000, -1.0, 1.4), (6000, 2.0, 1.5)])), "card-source")
}
