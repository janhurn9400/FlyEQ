// Renders the README banner in the mood of the app's simple EQ: white and airy, with the Liquid Glass blob at rest
// and the pastel light it throws (pink, violet, sky). Avenir Next, no system font.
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
