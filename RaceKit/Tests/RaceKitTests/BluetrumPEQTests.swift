import Foundation
import Testing
@testable import RaceKit

/// Bluetrum custom-EQ math (`EQ0#` frame builder). Vectors: shared/fixtures/bluetrum-eq-vectors.json, generated
/// from AirReps Studio's own code, so these assert byte-for-byte parity. Only the three frames of the
/// guided test pass the guard (`BluetrumTests.guardAllowsOnlyTheEQTestFrames`).
struct BluetrumPEQTests {
    static func fixture() throws -> [String: Any] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/bluetrum-eq-vectors.json").standardized
        return try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    static func band(_ c: [String: Any]) -> Bluetrum.EQBand {
        Bluetrum.EQBand(freq: (c["freq"] as! NSNumber).doubleValue,
                        gain: (c["gain"] as! NSNumber).doubleValue,
                        q: (c["q"] as! NSNumber).doubleValue,
                        type: Bluetrum.BandType(rawValue: c["type"] as! String)!,
                        enabled: c["enabled"] as! Bool)
    }

    @Test func biquadsMatchStudio() throws {
        let f = try Self.fixture()
        let sr = (f["sampleRate"] as! NSNumber).intValue
        let cases = f["biquads"] as! [[String: Any]]
        #expect(cases.count >= 20)
        for c in cases {
            let pv = (c["protocolVersion"] as! NSNumber).intValue
            let words = Bluetrum.encodeBiquad(Self.band(c), sampleRate: sr, protocolVersion: pv)
            let expected = (c["words"] as! [NSNumber]).map { $0.int32Value }
            #expect(words == expected, "\(c["type"]!) \(c["freq"]!)Hz \(c["gain"]!)dB pv\(pv)")
        }
    }

    @Test func framesMatchStudio() throws {
        let f = try Self.fixture()
        for frame in f["frames"] as! [[String: Any]] {
            let bands = (frame["bands"] as! [[String: Any]]).map(Self.band)
            let opts = frame["opts"] as! [String: Any]
            let pv = (opts["protocolVersion"] as? NSNumber)?.intValue ?? 1
            let maxBands = (opts["maxBands"] as? NSNumber)?.intValue ?? 12
            let preGain = (opts["preGainDb"] as? NSNumber)?.doubleValue
            let sr = (opts["sampleRate"] as? NSNumber)?.intValue ?? Bluetrum.eqSampleRate
            let bandNum = (opts["bandNum"] as? NSNumber)?.intValue ?? 0
            let built = Bluetrum.buildEQFrame(bands, protocolVersion: pv, maxBands: maxBands,
                                              preGainDb: preGain, sampleRate: sr, bandNum: bandNum)
            #expect(Self.hex(built) == frame["frame"] as! String, "\(frame["name"] as! String)")
        }
    }

    @Test func jsRoundSemantics() {
        #expect(Bluetrum.jsRound(-2.5) == -2)
        #expect(Bluetrum.jsRound(2.5) == 3)
        #expect(Bluetrum.jsRound(0.5) == 1)
        #expect(Bluetrum.jsRound(-0.5) == 0)
    }

    @Test func frameHeaderAndCrcAreWellFormed() {
        let frame = Bluetrum.buildEQFrame([Bluetrum.EQBand(freq: 1000, gain: 6, q: 1.41)])
        #expect(Array(frame[0..<4]) == Array("EQ0#".utf8))
        let size = Int(frame[4]) | (Int(frame[5]) << 8)
        #expect(size == 14 + 20)
        #expect(frame.count == size + 6)
        #expect(frame[7] == 1)
        #expect(Bluetrum.verifyCrc16(frame))
    }

    @Test func disabledBandIsPassthrough() {
        #expect(Bluetrum.encodeBiquad(.init(freq: 1000, gain: 6, q: 1.41, enabled: false), protocolVersion: 1) == [1 << 27, 0, 0, 0, 0])
        #expect(Bluetrum.encodeBiquad(.init(freq: 1000, gain: 6, q: 1.41, enabled: false), protocolVersion: 0) == [1 << 23, 0, 0, 0, 0])
    }
}
