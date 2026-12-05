// Renders the app icon and the DMG background from SwiftUI, so both match the app's look.
// Usage (from the repo root):  swift scripts/render-assets.swift
// Writes FlyEQ/Assets.xcassets/AppIcon.appiconset/*, scripts/dmg/background{,@2x}.png and docs/images/banner.png.
import AppKit
import SwiftUI

// MARK: - Shared pieces

let blue = Color(red: 0.25, green: 0.55, blue: 1), violet = Color(red: 0.55, green: 0.32, blue: 1)
let aurora: [Color] = [Color(hex: 0x3A7BFF), Color(hex: 0x9B5CFF), Color(hex: 0x2EC5FF), Color(hex: 0xC55CFF), Color(hex: 0xFF6FD8)]

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The five EQ bars of the FlyEQ mark, white with a soft glow.
struct Bars: View {
    var glow: Double = 1
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let heights: [CGFloat] = [0.34, 0.56, 0.42, 0.66, 0.48]
            let bar = w * 0.085, gap = (w * 0.6 - bar * 5) / 4, x0 = w * 0.2
            var path = Path()
            for (i, hh) in heights.enumerated() {
                let x = x0 + CGFloat(i) * (bar + gap)
                path.addRoundedRect(in: CGRect(x: x, y: h * 0.8 - h * hh, width: bar, height: h * hh),
                                    cornerSize: CGSize(width: bar / 2, height: bar / 2))
            }
            if glow > 0 {
                var g = ctx
                g.addFilter(.blur(radius: w * 0.05))
                g.fill(path, with: .color(.white.opacity(0.55 * glow)))
            }
            ctx.fill(path, with: .color(.white))
        }
    }
}

/// The icon tile: blue-violet gradient (as AppMark in the app) with aurora light inside and glowing bars.
struct IconTile: View {
    let side: CGFloat
    var body: some View {
        ZStack {
            LinearGradient(colors: [blue, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(hex: 0x2EC5FF)).frame(width: side * 0.8).blur(radius: side * 0.16)
                .offset(x: -side * 0.38, y: -side * 0.36).opacity(0.75)
            Circle().fill(Color(hex: 0xFF6FD8)).frame(width: side * 0.75).blur(radius: side * 0.18)
                .offset(x: side * 0.42, y: side * 0.42).opacity(0.6)
            Circle().fill(Color(hex: 0x1B2A6B)).frame(width: side * 0.7).blur(radius: side * 0.2)
                .offset(x: side * 0.1, y: side * 0.55).opacity(0.35)
            // Light from the top edge, like glass.
            LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center)
            Bars().frame(width: side, height: side)
        }
        .frame(width: side, height: side)
        .compositingGroup()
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

// MARK: - App icon

/// iOS: full square, the system rounds it. No transparency.
struct IOSIcon: View {
    var body: some View { IconTile(side: 1024) }
}

/// macOS: the rounded tile on the 1024 grid (824 px, 100 px margin) with a drop shadow.
struct MacIcon: View {
    var body: some View {
        IconTile(side: 824)
            .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 2))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 10)
            .frame(width: 1024, height: 1024)
    }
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

// MARK: - README banner

/// 1280 × 640: the GitHub social preview size, also used at the top of the README.
struct Banner: View {
    var body: some View {
        ZStack {
            Color(red: 0.06, green: 0.06, blue: 0.10)
            ZStack {
                Circle().fill(aurora[0]).frame(width: 760).position(x: 220, y: 120)
                Circle().fill(aurora[1]).frame(width: 700).position(x: 1100, y: 560)
                Circle().fill(aurora[2]).frame(width: 520).position(x: 160, y: 640)
                Circle().fill(aurora[3]).frame(width: 560).position(x: 1180, y: 60)
                Circle().fill(aurora[4]).frame(width: 420).position(x: 700, y: 700)
            }
            .opacity(0.5)
            .blur(radius: 130)
            HStack(spacing: 56) {
                IconTile(side: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 58, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 58, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1.5))
                    .shadow(color: Color(hex: 0x6A8BFF).opacity(0.7), radius: 60)
                VStack(alignment: .leading, spacing: 14) {
                    Text("FlyEQ").font(.custom("AvenirNext-Bold", size: 96))
                    Text("Battery, noise control and a custom EQ\nfor Airoha AB157x earbuds")
                        .font(.custom("AvenirNext-Medium", size: 30))
                        .opacity(0.8)
                    Text("iOS · macOS · Android · open source")
                        .font(.custom("AvenirNext-DemiBold", size: 20))
                        .tracking(1.5)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(.white.opacity(0.12), in: .capsule)
                        .padding(.top, 10)
                }
                .foregroundStyle(.white)
            }
        }
        .frame(width: 1280, height: 640)
        .compositingGroup()
    }
}

// MARK: - Main

MainActor.assumeIsolated {
    let root = FileManager.default.currentDirectoryPath
    let iconset = root + "/FlyEQ/Assets.xcassets/AppIcon.appiconset"

    write(png(IOSIcon()), iconset + "/ios-1024.png")
    var images: [[String: String]] = [["idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "ios-1024.png"]]
    let mac1024 = NSImage(data: png(MacIcon()))!
    for pt in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let px = pt * scale
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.imageInterpolation = .high
            mac1024.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
            NSGraphicsContext.restoreGraphicsState()
            let name = "mac-\(pt)@\(scale)x.png"
            write(rep.representation(using: .png, properties: [:])!, iconset + "/" + name)
            images.append(["idiom": "mac", "size": "\(pt)x\(pt)", "scale": "\(scale)x", "filename": name])
        }
    }
    let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
    write(try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]), iconset + "/Contents.json")
    write(Data(#"{"info":{"author":"xcode","version":1}}"#.utf8), root + "/FlyEQ/Assets.xcassets/Contents.json")

    write(png(DMGBackground()), root + "/scripts/dmg/background.png")
    write(png(DMGBackground(), scale: 2), root + "/scripts/dmg/background@2x.png")
    write(png(Banner()), root + "/docs/images/banner.png")
}
