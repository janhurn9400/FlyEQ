// Renders the section title cards of the README in the style of the banner (aurora glow on dark, Avenir Next).
// Usage (from the repo root):  swift scripts/render-readme-cards.swift
// Writes docs/images/card-*.png.
import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

let aurora: [Color] = [Color(hex: 0x3A7BFF), Color(hex: 0x9B5CFF), Color(hex: 0x2EC5FF), Color(hex: 0xC55CFF), Color(hex: 0xFF6FD8)]

struct Card {
    let file: String
    let eyebrow: String
    let title: String
    let subtitle: String
    /// Two glow colours (indices into `aurora`) and the EQ curve drawn on the right.
    let colors: (Int, Int)
    let curve: [Double]
}

/// A smooth EQ-like curve through the given levels (-1…1), drawn with a gradient and a soft glow.
struct CurveLine: View {
    let levels: [Double]
    let colors: [Color]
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
                Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
            var glow = ctx
            glow.addFilter(.blur(radius: 14))
            glow.stroke(path, with: shading, style: StrokeStyle(lineWidth: 12, lineCap: .round))
            ctx.stroke(path, with: shading, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            // Zero line, dotted.
            var zero = Path()
            zero.move(to: CGPoint(x: 0, y: size.height / 2))
            zero.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            ctx.stroke(zero, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 2, dash: [3, 9]))
        }
    }
}

struct CardView: View {
    let card: Card
    var body: some View {
        let c1 = aurora[card.colors.0], c2 = aurora[card.colors.1]
        ZStack(alignment: .leading) {
            Color(red: 0.06, green: 0.06, blue: 0.10)
            ZStack {
                Circle().fill(c1).frame(width: 640).position(x: 120, y: 60)
                Circle().fill(c2).frame(width: 620).position(x: 1500, y: 380)
                Circle().fill(aurora[4]).frame(width: 360).position(x: 900, y: 470).opacity(0.5)
            }
            .opacity(0.45)
            .blur(radius: 120)
            CurveLine(levels: card.curve, colors: [c1, c2, aurora[4]])
                .frame(width: 640, height: 200)
                .opacity(0.9)
                .position(x: 1215, y: 200)
            VStack(alignment: .leading, spacing: 10) {
                Text(card.eyebrow)
                    .font(.custom("AvenirNext-DemiBold", size: 22))
                    .tracking(4)
                    .opacity(0.65)
                Text(card.title)
                    .font(.custom("AvenirNext-Bold", size: 76))
                Text(card.subtitle)
                    .font(.custom("AvenirNext-Medium", size: 28))
                    .opacity(0.75)
            }
            .foregroundStyle(.white)
            .padding(.leading, 84)
            // Hairline frame, like the glass edge in the app.
            RoundedRectangle(cornerRadius: 44, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 2)
        }
        .frame(width: 1600, height: 400)
        .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
        .compositingGroup()
    }
}

let cards = [
    Card(file: "card-iphone", eyebrow: "FLYEQ FOR IPHONE", title: "In your pocket",
         subtitle: "Battery, noise control, a real EQ, sharing and widgets",
         colors: (0, 1), curve: [0, 0.1, 0.5, 0.35, -0.1, -0.3, 0, 0.45, 0.3, 0.1]),
    Card(file: "card-mac", eyebrow: "FLYEQ FOR MAC", title: "In your menu bar",
         subtitle: "Everything one click away, where no official app exists",
         colors: (2, 1), curve: [0.2, 0.55, 0.4, 0, -0.35, -0.2, 0.1, 0.4, 0.55, 0.3]),
    Card(file: "card-android", eyebrow: "FLYEQ FOR ANDROID", title: "On your home screen",
         subtitle: "The same EQ, plus a widget and a Quick Settings tile",
         colors: (3, 1), curve: [0.35, 0.5, 0.2, -0.1, -0.25, 0.05, 0.3, 0.15, -0.05, 0.25]),
    Card(file: "card-install", eyebrow: "GET STARTED", title: "Install",
         subtitle: "The apps for Mac, iPhone and Android from the releases",
         colors: (1, 2), curve: [-0.2, 0, 0.3, 0.55, 0.3, 0, 0.1, 0.2, 0.05, -0.1]),
    Card(file: "card-earbuds", eyebrow: "COMPATIBILITY", title: "Your earbuds",
         subtitle: "Which chips work, and why FlyEQ cannot harm them",
         colors: (3, 0), curve: [0.4, 0.3, 0.1, -0.15, 0, 0.2, 0.1, -0.1, 0.2, 0.45]),
    Card(file: "card-source", eyebrow: "OPEN SOURCE", title: "Build it yourself",
         subtitle: "Swift, Kotlin, GPL-3.0, with a Python test tool",
         colors: (0, 3), curve: [0, -0.2, -0.1, 0.25, 0.5, 0.25, -0.05, -0.2, 0.1, 0.35]),
]

MainActor.assumeIsolated {
    let dir = FileManager.default.currentDirectoryPath + "/docs/images"
    for card in cards {
        let r = ImageRenderer(content: CardView(card: card))
        r.scale = 1
        let rep = NSBitmapImageRep(cgImage: r.cgImage!)
        let path = dir + "/" + card.file + ".png"
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        print("wrote", path)
    }
}
