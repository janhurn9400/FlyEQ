// Turns the two lines on the back of the cases into triangles: swift lettering.swift <Inter, variable .ttf> > lettering.txt
// The font is Inter (SIL Open Font License); the file has only the outlines of these letters. First line: corners, triangles;
// then places (x from the middle, y down from the upper baseline, both in the models' units), then three corners per triangle.
import AppKit

typealias Point = (x: CGFloat, y: CGFloat)
func area(_ p: [Point]) -> CGFloat { zip(p, p.dropFirst() + [p[0]]).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } / 2 }
func side(_ a: Point, _ b: Point, _ c: Point) -> CGFloat { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }

/// The outline without its curves, one list of corners per ring.
func rings(_ path: CGPath) -> [[Point]] {
    var all: [[Point]] = []
    path.applyWithBlock { e in
        let p = e.pointee.points, n = all.count - 1
        func bend(_ steps: Int, _ f: (CGFloat) -> Point) { for i in 1...steps { all[n].append(f(CGFloat(i) / CGFloat(steps))) } }
        switch e.pointee.type {
        case .moveToPoint: all.append([(p[0].x, p[0].y)])
        case .addLineToPoint: all[n].append((p[0].x, p[0].y))
        case .addQuadCurveToPoint:
            let a = all[n].last!
            bend(2) { t in let u = 1 - t; return (u * u * a.x + 2 * u * t * p[0].x + t * t * p[1].x, u * u * a.y + 2 * u * t * p[0].y + t * t * p[1].y) }
        case .addCurveToPoint:
            let a = all[n].last!
            bend(4) { t in let u = 1 - t, k = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                return (k.0 * a.x + k.1 * p[0].x + k.2 * p[1].x + k.3 * p[2].x, k.0 * a.y + k.1 * p[0].y + k.2 * p[1].y + k.3 * p[2].y) }
        default: break
        }
    }
    return all.map { r in
        var o: [Point] = []
        for q in r where o.isEmpty || hypot(q.x - o.last!.x, q.y - o.last!.y) > 0.5 { o.append(q) }
        if o.count > 1, hypot(o[0].x - o.last!.x, o[0].y - o.last!.y) <= 0.5 { o.removeLast() }
        return o
    }.filter { $0.count > 2 }
}

func inside(_ p: Point, _ r: [Point]) -> Bool {
    var on = false
    for (a, b) in zip(r, r.dropFirst() + [r[0]]) where (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { on.toggle() }
    return on
}

/// Cuts off one corner after the other; holes are joined to the outer ring first.
func triangles(_ outer: [Point], _ holes: [[Point]]) -> [[Point]] {
    var r = area(outer) > 0 ? outer : outer.reversed()
    for h in holes.sorted(by: { $0.map(\.x).max()! > $1.map(\.x).max()! }) {
        let hole = area(h) < 0 ? h : h.reversed()
        let i = hole.indices.max { hole[$0].x < hole[$1].x }!, p = hole[i]
        func crosses(_ q: Point) -> Bool {
            zip(r, r.dropFirst() + [r[0]]).contains { a, b in side(p, q, a) * side(p, q, b) < 0 && side(a, b, p) * side(a, b, q) < 0 }
        }
        let j = r.indices.filter { r[$0].x > p.x && !crosses(r[$0]) }.min { hypot(r[$0].x - p.x, r[$0].y - p.y) < hypot(r[$1].x - p.x, r[$1].y - p.y) }!
        r = Array(r[...j]) + hole[i...] + hole[...i] + r[j...]
    }
    var out: [[Point]] = []
    while r.count > 3 {
        let n = r.count
        let ear = r.indices.filter { i in
            let a = r[(i + n - 1) % n], b = r[i], c = r[(i + 1) % n]
            guard side(a, b, c) > 1e-6 else { return false }
            return !r.contains { q in [a, b, c].allSatisfy { $0 != q } && side(a, b, q) >= 0 && side(b, c, q) >= 0 && side(c, a, q) >= 0 }
        }.max { i, j in hypot(r[(i + 1) % n].x - r[(i + n - 1) % n].x, r[(i + 1) % n].y - r[(i + n - 1) % n].y) > hypot(r[(j + 1) % n].x - r[(j + n - 1) % n].x, r[(j + 1) % n].y - r[(j + n - 1) % n].y) }
        guard let i = ear else { FileHandle.standardError.write(Data("left over: \(n) corners\n".utf8)); break }
        out.append([r[(i + n - 1) % n], r[i], r[(i + 1) % n]])
        r.remove(at: i)
    }
    return out + (r.count == 3 ? [r] : [])
}

let lines = [("FlyEQ designed by janhurn9400", CGFloat(0)), ("Assembled in Austria", CGFloat(5.6))]
let size: CGFloat = 4.6, zoom: CGFloat = 100
let file = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL) as! [CTFontDescriptor]
let light = CTFontDescriptorCreateCopyWithAttributes(file[0], [kCTFontVariationAttribute: [0x77676874: 340]] as CFDictionary)
let font = CTFontCreateWithFontDescriptor(light, size * zoom, nil)
var places: [(CGFloat, CGFloat)] = [], corners: [Int] = []
for (text, y) in lines {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        for i in 0..<CTRunGetGlyphCount(run) {
            var glyph = CGGlyph(), at = CGPoint()
            CTRunGetGlyphs(run, CFRange(location: i, length: 1), &glyph)
            CTRunGetPositions(run, CFRange(location: i, length: 1), &at)
            guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
            let all = rings(outline.normalized())
            func deep(_ r: [Point]) -> Int { all.filter { $0[0] != r[0] && inside(r[0], $0) }.count }
            for r in all where deep(r) % 2 == 0 {
                for t in triangles(r, all.filter { deep($0) % 2 == 1 && inside($0[0], r) }) {
                    for p in t {
                        let at = ((p.x + at.x - width / 2) / zoom, y - p.y / zoom)
                        if let k = places.lastIndex(where: { $0 == at }) { corners.append(k) } else { corners.append(places.count); places.append(at) }
                    }
                }
            }
        }
    }
}
print(places.count, corners.count / 3)
for p in places { print(String(format: "%.3f %.3f", p.0, p.1)) }
for k in stride(from: 0, to: corners.count, by: 3) { print(corners[k], corners[k + 1], corners[k + 2]) }
