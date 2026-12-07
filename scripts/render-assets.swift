// Renders the DMG background from SwiftUI, so it matches the app's look.
// Usage (from the repo root):  swift scripts/render-assets.swift
// Writes scripts/dmg/background{,@2x}.png.
//
// The app icon is FlyEQ/AppIcon.icon (Icon Composer, light and dark). Its two layers are the simple EQ's blob
// as the app renders it (real Liquid Glass): demo mode, all three axes at +3 dB, screenshot of the editor on an
// iPhone simulator (dark: rails drawn brighter for the shot), axis labels removed, moved 40 px up, a soft glow
// in the blob's colours behind it.
// The README banner and cards: scripts/render-readme-cards.swift.
import AppKit
import SwiftUI

// MARK: - Shared pieces

let aurora: [Color] = [Color(hex: 0x3A7BFF), Color(hex: 0x9B5CFF), Color(hex: 0x2EC5FF), Color(hex: 0xC55CFF), Color(hex: 0xFF6FD8)]

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

@MainActor func png(_ view: some View, scale: CGFloat = 1) -> Data {
    let r = ImageRenderer(content: view)
    r.scale = scale
    let rep = NSBitmapImageRep(cgImage: r.cgImage!)
    return rep.representation(using: .png, properties: [:])!
}

@MainActor func write(_ data: Data, _ path: String) {
    try! FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! data.write(to: URL(fileURLWithPath: path))
    print("wrote", path)
}

// MARK: - DMG background

/// 660 × 400 pt window: app at x 170, Applications at x 490, both at y 190 (icon centres).
struct DMGBackground: View {
    static let size = CGSize(width: 660, height: 400)
    static let app = CGPoint(x: 170, y: 190), apps = CGPoint(x: 490, y: 190)

    var body: some View {
        ZStack {
            Color(red: 0.06, green: 0.06, blue: 0.10)
            ZStack {
                blob(aurora[0], 420, 120, 60)
                blob(aurora[1], 380, 560, 340)
                blob(aurora[2], 300, 80, 360)
                blob(aurora[3], 320, 600, 40)
                blob(aurora[4], 260, 330, 420)
            }
            .opacity(0.55)
            .blur(radius: 70)
            // Glow behind both icons.
            glow(at: Self.app, color: Color(hex: 0x6A8BFF))
            glow(at: Self.apps, color: Color(hex: 0xB07CFF))
            Arrow()
                .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 110, height: 40)
                .shadow(color: .white.opacity(0.6), radius: 8)
                .position(x: 330, y: Self.app.y)
            VStack(spacing: 6) {
                Text("FlyEQ").font(.custom("AvenirNext-Bold", size: 26))
                Text("Drag FlyEQ into Applications to install")
                    .font(.custom("AvenirNext-Medium", size: 13)).opacity(0.7)
            }
            .foregroundStyle(.white)
            .position(x: 330, y: 52)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .compositingGroup()
    }

    func blob(_ c: Color, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) -> some View {
        Circle().fill(c).frame(width: d, height: d).position(x: x, y: y)
    }

    func glow(at p: CGPoint, color: Color) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(0.75), color.opacity(0.25), .clear], center: .center, startRadius: 0, endRadius: 105))
            .frame(width: 210, height: 210)
            .position(p)
    }
}

struct Arrow: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.move(to: CGPoint(x: r.maxX - r.height * 0.5, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX - r.height * 0.5, y: r.maxY))
        return p
    }
}

// MARK: - Main

MainActor.assumeIsolated {
    let root = FileManager.default.currentDirectoryPath
    write(png(DMGBackground()), root + "/scripts/dmg/background.png")
    write(png(DMGBackground(), scale: 2), root + "/scripts/dmg/background@2x.png")
}
