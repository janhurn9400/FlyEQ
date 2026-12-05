import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// QR module grid from Core Image, error correction H (30 %), so the logo in the middle does not break it.
struct QRMatrix: Equatable {
    let size: Int
    let modules: [Bool]

    subscript(x: Int, y: Int) -> Bool { modules[y * size + x] }

    init?(_ text: String, correction: String = "H") {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = correction
        guard let image = filter.outputImage,
              let cg = CIContext(options: [.useSoftwareRenderer: true]).createCGImage(image, from: image.extent) else { return nil }
        let w = cg.width, h = cg.height
        var pixels = [UInt8](repeating: 255, count: w * h)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Core Image adds a quiet zone; keep only the code itself.
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where pixels[y * w + x] < 128 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= minX, maxX - minX == maxY - minY else { return nil }
        size = maxX - minX + 1
        var m = [Bool](repeating: false, count: size * size)
        for y in 0..<size { for x in 0..<size { m[y * size + x] = pixels[(minY + y) * w + minX + x] < 128 } }
        modules = m
    }

    /// The three 7 × 7 position markers, drawn separately as rounded squares.
    func isFinder(_ x: Int, _ y: Int) -> Bool {
        let n = size
        return (x < 7 && y < 7) || (x >= n - 7 && y < 7) || (x < 7 && y >= n - 7)
    }
}

/// A styled QR code: rounded modules, rounded position markers, the FlyEQ mark in the middle.
struct QRCodeView: View {
    let text: String
    var ink: Color = .black
    var logo = true
    /// Error correction: H leaves room for the logo; a long transfer code uses M (no logo) to stay scannable.
    var correction = "H"

    var body: some View {
        if let m = QRMatrix(text, correction: correction) {
            Canvas { ctx, size in
                let cell = min(size.width, size.height) / CGFloat(m.size)
                let hole = logo ? Self.logoModules(m.size) : 0
                let lo = (m.size - hole) / 2, hi = lo + hole
                for y in 0..<m.size {
                    for x in 0..<m.size where m[x, y] && !m.isFinder(x, y) {
                        if hole > 0, (lo..<hi).contains(x), (lo..<hi).contains(y) { continue }
                        let r = CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell).insetBy(dx: cell * 0.06, dy: cell * 0.06)
                        ctx.fill(Path(roundedRect: r, cornerRadius: r.width * 0.38), with: .color(ink))
                    }
                }
                for (fx, fy) in [(0, 0), (m.size - 7, 0), (0, m.size - 7)] {
                    let o = CGRect(x: CGFloat(fx) * cell, y: CGFloat(fy) * cell, width: cell * 7, height: cell * 7)
                    var ring = Path(roundedRect: o, cornerRadius: cell * 2.2)
                    ring.addPath(Path(roundedRect: o.insetBy(dx: cell, dy: cell), cornerRadius: cell * 1.5))
                    ctx.fill(ring, with: .color(ink), style: FillStyle(eoFill: true))
                    ctx.fill(Path(roundedRect: o.insetBy(dx: cell * 2, dy: cell * 2), cornerRadius: cell * 0.9), with: .color(ink))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if logo {
                    GeometryReader { g in
                        let side = g.size.width * CGFloat(Self.logoModules(m.size) - 2) / CGFloat(m.size)
                        AppMark()
                            .frame(width: side, height: side)
                            .position(x: g.size.width / 2, y: g.size.height / 2)
                    }
                }
            }
            .accessibilityLabel("QR-Code")
        }
    }

    /// The cleared square in the middle: about 22 % of the width, odd so it stays centred.
    static func logoModules(_ n: Int) -> Int {
        let k = Int((Double(n) * 0.22).rounded())
        return k % 2 == n % 2 ? k : k + 1
    }
}

/// The FlyEQ mark: a rounded square with an equaliser and its curve. Also the basis for the app icon.
struct AppMark: View {
    var body: some View {
        GeometryReader { g in
            let s = g.size.width
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.24, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.25, green: 0.55, blue: 1), Color(red: 0.55, green: 0.32, blue: 1)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Canvas { ctx, size in
                    let w = size.width, h = size.height
                    let heights: [CGFloat] = [0.34, 0.56, 0.42, 0.66, 0.48]
                    let bar = w * 0.085, gap = (w * 0.6 - bar * 5) / 4, x0 = w * 0.2
                    for (i, hh) in heights.enumerated() {
                        let x = x0 + CGFloat(i) * (bar + gap)
                        let r = CGRect(x: x, y: h * 0.8 - h * hh, width: bar, height: h * hh)
                        ctx.fill(Path(roundedRect: r, cornerRadius: bar / 2), with: .color(.white.opacity(0.95)))
                    }
                }
            }
            .frame(width: s, height: s)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
