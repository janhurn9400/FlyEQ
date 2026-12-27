import Foundation
import Testing
@testable import RaceKit

/// EQ text import against shared/fixtures/eq-import.json (same cases as the Kotlin port), plus shelves in the curve,
/// the share formats and the send path.
@Suite struct EQTextImportTests {
    struct Fixture: Decodable {
        struct Case: Decodable {
            struct Expect: Decodable {
                let source, name: String
                let preamp: Double?
                let dropped, unsupported, switchedOff: Int
                let bands: [[Band]]
                let base: UInt8?
            }
            enum Band: Decodable {
                case number(Double), text(String)
                init(from decoder: Decoder) throws {
                    let c = try decoder.singleValueContainer()
                    if let d = try? c.decode(Double.self) { self = .number(d) } else { self = .text(try c.decode(String.self)) }
                }
                var number: Double { if case .number(let d) = self { d } else { .nan } }
                var text: String { if case .text(let s) = self { s } else { "" } }
            }
            let label, text: String
            let name: String?
            let expect: Expect?
            let error: String?
        }
        let cases: [Case]
    }

    @Test func sharedCases() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardized
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/eq-import.json")))
        #expect(f.cases.count >= 9)
        for c in f.cases {
            if let want = c.error {
                do {
                    _ = try EQTextImport.parse(c.text, name: c.name)
                    Issue.record("\(c.label): no error")
                } catch { #expect("\(error)" == want, "\(c.label)") }
                continue
            }
            let e = try #require(c.expect)
            let r = try EQTextImport.parse(c.text, name: c.name)
            #expect(r.source.rawValue == e.source, "\(c.label)")
            #expect(r.preset.name == e.name && r.preset.base == e.base, "\(c.label)")
            #expect(r.preamp == e.preamp && r.dropped == e.dropped && r.unsupported == e.unsupported
                    && r.switchedOff == e.switchedOff, "\(c.label)")
            guard case .parametric(let bands) = r.preset.curve else { Issue.record("\(c.label): not parametric"); continue }
            let want = e.bands.map { PEQBand(frequency: $0[0].number, gain: $0[1].number, q: $0[2].number,
                                             kind: PEQBand.Kind(rawValue: $0[3].text)!) }
            #expect(bands == want, "\(c.label)")
        }
    }

    @Test func studioLinks() {
        let link = "https://studio.airpodsreplicas.com/#eq=2.eyJnIjpbMTBdfQ"
        #expect(EQTextImport.studioLink(in: "Try (\(link)).")?.absoluteString == link)
        #expect(EQTextImport.studioLink(in: "https://studio.airpodsreplicas.com/") == nil)
        #expect(EQTextImport.studioLink(in: "flyeq://preset?d=abc") == nil)
    }

    @Test func shelvesShapeTheCurveButNeverReachTheBuds() throws {
        let shelf = PEQBand(frequency: 105, gain: 6, q: 0.7, kind: .lowShelf)
        let db = AirohaPEQ.responseDB([shelf], at: [20, 105, 1000, 10000])
        #expect(abs(db[0] - 6) < 0.3 && abs(db[1] - 3) < 0.3 && abs(db[2]) < 0.3 && abs(db[3]) < 0.05)
        let high = AirohaPEQ.responseDB([PEQBand(frequency: 8000, gain: -4, q: 0.7, kind: .highShelf)], at: [100, 20000])
        #expect(abs(high[0]) < 0.05 && abs(high[1] + 4) < 0.3)
        // Switched off: no effect.
        #expect(AirohaPEQ.responseDB([PEQBand(frequency: 1000, gain: 9, q: 1, enabled: false)], at: [1000]) == [0])
        // The library takes only plain peaking bands.
        #expect(throws: PEQError.self) { try AirohaPEQ.realtimePayload([shelf]) }
        #expect(throws: PEQError.self) { try AirohaPEQ.realtimePayload([PEQBand(frequency: 1000, gain: 3, q: 1, enabled: false)]) }
        // The fit turns a shelf into peaking bands that follow it.
        let fitted = PEQFit.fit(target: PEQFit.targetDB(base: nil, user: [shelf]), bands: AirohaPEQ.maxBands)
        #expect(fitted.allSatisfy { $0.isPlainPeaking })
        _ = try AirohaPEQ.realtimePayload(fitted)
    }

    @Test func storedBandsStayCompatible() throws {
        // Old JSON (no kind/enabled) still decodes; a plain band encodes exactly as before.
        let old = try JSONDecoder().decode(PEQBand.self, from: Data(#"{"frequency":100,"gain":2,"q":1}"#.utf8))
        #expect(old == PEQBand(frequency: 100, gain: 2, q: 1))
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        #expect(String(decoding: try enc.encode(old), as: UTF8.self) == #"{"frequency":100,"gain":2,"q":1}"#)
        let shelfOff = PEQBand(frequency: 100, gain: 2, q: 1, kind: .highShelf, enabled: false)
        #expect(try JSONDecoder().decode(PEQBand.self, from: enc.encode(shelfOff)) == shelfOff)
    }

    @Test func sharingShelves() throws {
        let bands = [PEQBand(frequency: 105, gain: 5.8, q: 0.7, kind: .lowShelf),
                     PEQBand(frequency: 1000, gain: 2, q: 1, enabled: false),
                     PEQBand(frequency: 10000, gain: -1.4, q: 0.7, kind: .highShelf)]
        let p = SharedPreset(name: "Shelves", base: nil, curve: .parametric(bands))
        let link = try p.link()
        let back = try SharedPreset(link: link)
        // The switched-off band is not shared; the shelves keep their type; version 3.
        #expect(back.curve == .parametric([bands[0], bands[2]]))
        #expect(try p.binary().first == 3)
        #expect(try SharedPreset(fileData: p.fileData()) == back)
        #expect(String(decoding: try p.fileData(), as: UTF8.self).contains(#""version" : 2"#))
        // Without shelves nothing changes for older apps.
        let plain = SharedPreset(name: "Plain", base: nil, curve: .parametric([PEQBand(frequency: 1000, gain: 2, q: 1)]))
        #expect(try plain.binary().first == 1)
        #expect(String(decoding: try plain.fileData(), as: UTF8.self).contains(#""version" : 1"#))
        // A filter type the app does not know is refused.
        var b = try p.binary()
        b[b.count - 8] = 7  // last band's type byte (before the 6-byte empty origin block and the CRC)
        b[b.count - 1] = SharedPreset.crc8(Array(b.dropLast()))
        #expect(throws: PresetError.invalid("unknown filter type 7")) { try SharedPreset(binary: b) }
    }
}
