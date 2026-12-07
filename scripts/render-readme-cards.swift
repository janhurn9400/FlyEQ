// Renders the README graphics in the look of the app's simple EQ: white, airy, with the Liquid Glass blob
// and its pastel glow (pink, violet, sky). Avenir Next, no system font.
// Usage (from the repo root):  swift scripts/render-readme-cards.swift
// Writes docs/images/banner.png, docs/images/social-preview.png and docs/images/card-*.png.
// The blob (scripts/assets/blob.png) is cut out of a screenshot of the editor, so it is the real one.
import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The blob's own light: pink at the top, violet bottom left, sky blue bottom right.
let pink = Color(hex: 0xF7A8E6), violet = Color(hex: 0xB49BFF), sky = Color(hex: 0x8FDDFB), blue = Color(hex: 0x6F9BFF)
let ink = Color(hex: 0x15151F), muted = Color(hex: 0x6B6B7E)
let accent = LinearGradient(colors: [Color(hex: 0xD46BD0), Color(hex: 0x8A6CFF), Color(hex: 0x3FA9F5)],
                            startPoint: .leading, endPoint: .trailing)

let blobImage = NSImage(contentsOfFile: FileManager.default.currentDirectoryPath + "/scripts/assets/blob.png")!

/// White ground with soft pastel light drifting in from the edges.
struct Ground: View {
    let glows: [(Color, CGFloat, CGPoint)]
    var body: some View {
        ZStack {
            Color.white
            ForEach(glows.indices, id: \.self) { i in
                Circle().fill(glows[i].0).frame(width: glows[i].1).position(glows[i].2)
            }
            .opacity(0.42)
            .blur(radius: 110)
        }
    }
}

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
        .shadow(color: violet.opacity(0.45), radius: side * 0.25, y: side * 0.08)
    }
}

/// A frosted pill, like the app's glass buttons.
struct Pill: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.custom("AvenirNext-DemiBold", size: 21))
            .foregroundStyle(ink.opacity(0.8))
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(.white.opacity(0.75), in: .capsule)
            .overlay(Capsule().strokeBorder(Color(hex: 0xE4E2F0), lineWidth: 1.5))
            .shadow(color: violet.opacity(0.18), radius: 14, y: 6)
    }
}

// MARK: - Banner

struct Banner: View {
    var rounded = true
    var body: some View {
        ZStack {
            Ground(glows: [(pink, 620, CGPoint(x: 120, y: 40)), (sky, 640, CGPoint(x: 1240, y: 640)),
                           (violet, 480, CGPoint(x: 40, y: 640))])
            Image(nsImage: blobImage)
                .resizable().interpolation(.high)
                .frame(width: 600, height: 596)
                .position(x: 960, y: 338)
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
                HStack(spacing: 12) {
                    Pill(text: "Personal Tuning")
                    Pill(text: "Find my sound")
                }
                .padding(.top, 34)
                Text("iPhone · Mac · Android · open source")
                    .font(.custom("AvenirNext-DemiBold", size: 20))
                    .tracking(2)
                    .foregroundStyle(accent)
                    .padding(.top, 26)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 84)
            if rounded {
                RoundedRectangle(cornerRadius: 44, style: .continuous).strokeBorder(Color(hex: 0xE6E4EF), lineWidth: 2)
            }
        }
        .frame(width: 1280, height: 640)
        .clipShape(RoundedRectangle(cornerRadius: rounded ? 44 : 0, style: .continuous))
        .compositingGroup()
    }
}

// MARK: - Section cards

/// A smooth EQ-like curve in the blob's colours, with a soft glow and a filled tint under it.
struct CurveLine: View {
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
            var fill = path
            fill.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            fill.addLine(to: CGPoint(x: 0, y: size.height / 2))
            fill.closeSubpath()
            let colors = [Color(hex: 0xE57BDA), Color(hex: 0x9A7BFF), Color(hex: 0x52B8F5)]
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
            var tint = ctx
            tint.opacity = 0.14
            tint.fill(fill, with: shading)
            var glow = ctx
            glow.addFilter(.blur(radius: 16))
            glow.opacity = 0.6
            glow.stroke(path, with: shading, style: StrokeStyle(lineWidth: 14, lineCap: .round))
            ctx.stroke(path, with: shading, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            var zero = Path()
            zero.move(to: CGPoint(x: 0, y: size.height / 2))
            zero.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            ctx.stroke(zero, with: .color(muted.opacity(0.35)), style: StrokeStyle(lineWidth: 2, dash: [3, 9]))
        }
    }
}

struct Card {
    let file: String
    let eyebrow: String
    let title: String
    let subtitle: String
    /// Where the pastel light sits: the first colour top left, the second bottom right.
    let glow: (Color, Color)
    /// Either the EQ curve drawn on the right, or nil for a small blob.
    let curve: [Double]?
}

struct CardView: View {
    let card: Card
    var body: some View {
        ZStack(alignment: .leading) {
            Ground(glows: [(card.glow.0, 560, CGPoint(x: 60, y: 30)), (card.glow.1, 620, CGPoint(x: 1540, y: 400))])
            if let curve = card.curve {
                CurveLine(levels: curve)
                    .frame(width: 620, height: 210)
                    .position(x: 1220, y: 200)
            } else {
                Image(nsImage: blobImage)
                    .resizable().interpolation(.high)
                    .frame(width: 400, height: 398)
                    .position(x: 1290, y: 214)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(card.eyebrow)
                    .font(.custom("AvenirNext-Bold", size: 22))
                    .tracking(4)
                    .foregroundStyle(accent)
                Text(card.title)
                    .font(.custom("AvenirNext-Bold", size: 76))
                    .foregroundStyle(ink)
                Text(card.subtitle)
                    .font(.custom("AvenirNext-Medium", size: 28))
                    .foregroundStyle(muted)
            }
            .padding(.leading, 84)
            RoundedRectangle(cornerRadius: 44, style: .continuous).strokeBorder(Color(hex: 0xE6E4EF), lineWidth: 2)
        }
        .frame(width: 1600, height: 400)
        .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
        .compositingGroup()
    }
}

let cards = [
    Card(file: "card-new", eyebrow: "NEW IN 0.8", title: "Made for your ears",
         subtitle: "Personal Tuning, Find my sound, and native to the core",
         glow: (pink, sky), curve: nil),
    Card(file: "card-iphone", eyebrow: "FLYEQ FOR IPHONE", title: "In your pocket",
         subtitle: "Battery, noise control, a real EQ, sharing and widgets",
         glow: (sky, violet), curve: [0, 0.1, 0.5, 0.35, -0.1, -0.3, 0, 0.45, 0.3, 0.1]),
    Card(file: "card-mac", eyebrow: "FLYEQ FOR MAC", title: "In your menu bar",
         subtitle: "Everything one click away, where no official app exists",
         glow: (violet, pink), curve: [0.2, 0.55, 0.4, 0, -0.35, -0.2, 0.1, 0.4, 0.55, 0.3]),
    Card(file: "card-android", eyebrow: "FLYEQ FOR ANDROID", title: "On your home screen",
         subtitle: "Material 3 Expressive, a widget and a Quick Settings tile",
         glow: (pink, sky), curve: [0.35, 0.5, 0.2, -0.1, -0.25, 0.05, 0.3, 0.15, -0.05, 0.25]),
    Card(file: "card-install", eyebrow: "GET STARTED", title: "Install",
         subtitle: "The apps for Mac, iPhone and Android from the releases",
         glow: (sky, pink), curve: [-0.2, 0, 0.3, 0.55, 0.3, 0, 0.1, 0.2, 0.05, -0.1]),
    Card(file: "card-earbuds", eyebrow: "COMPATIBILITY", title: "Your earbuds",
         subtitle: "Which chips work, and why FlyEQ cannot harm them",
         glow: (violet, sky), curve: [0.4, 0.3, 0.1, -0.15, 0, 0.2, 0.1, -0.1, 0.2, 0.45]),
    Card(file: "card-source", eyebrow: "OPEN SOURCE", title: "Build it yourself",
         subtitle: "Swift, Kotlin, GPL-3.0, with a Python test tool",
         glow: (pink, violet), curve: [0, -0.2, -0.1, 0.25, 0.5, 0.25, -0.05, -0.2, 0.1, 0.35]),
]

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
    // GitHub's social preview (Settings › General › Social preview): same picture, square corners, no transparency.
    write(Banner(rounded: false), "social-preview")
    for card in cards { write(CardView(card: card), card.file) }
}
