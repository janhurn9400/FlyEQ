import Foundation
import Testing
@testable import RaceKit

/// Sound check signals, against values computed by AirReps Studio's TypeScript (shared/fixtures/sound-check.json).
struct SoundCheckTests {
    static func fixture() throws -> [String: Any] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/sound-check.json").standardized
        return try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    static func close(_ a: Double, _ b: Double, _ tol: Double = 2e-9) -> Bool { abs(a - b) <= tol }

    @Test func volumeTaper() throws {
        for c in try #require(Self.fixture()["volumeToSafeGain"] as? [[String: Double]]) {
            #expect(Self.close(SoundCheck.safeGain(volume: c["volume"]!), c["gain"]!), "\(c)")
        }
    }

    @Test func sweepMapping() throws {
        let f = try Self.fixture()
        for c in try #require(f["sweepProgressToHz"] as? [[String: Double]]) {
            #expect(Self.close(SoundCheck.sweepHz(progress: c["progress"]!), c["hz"]!, 1e-6), "\(c)")
        }
        for c in try #require(f["hzToSweepProgress"] as? [[String: Double]]) {
            #expect(Self.close(SoundCheck.sweepProgress(hz: c["hz"]!), c["progress"]!), "\(c)")
        }
    }

    @Test(arguments: ["white", "pink", "brown"])
    func noiseIsBitExact(name: String) throws {
        let all = try #require(Self.fixture()["noise"] as? [String: [String: Any]])
        let c = try #require(all[name])
        let n = c["length"] as! Int
        let seed = UInt32(c["seed"] as! Int)
        let samples: [Float] = switch name {
        case "white": SoundCheck.whiteNoise(length: n, seed: seed)
        case "pink": SoundCheck.pinkNoise(length: n, seed: seed)
        default: SoundCheck.brownNoise(length: n, seed: seed)
        }
        let head = c["head"] as! [Double], tail = c["tail"] as! [Double]
        for (i, v) in head.enumerated() { #expect(Self.close(Double(samples[i]), v), "\(name) head \(i)") }
        for (i, v) in tail.enumerated() { #expect(Self.close(Double(samples[n - 4 + i]), v), "\(name) tail \(i)") }
        #expect(Self.close(Double(samples[1000]), c["at1000"] as! Double))
        let peak = samples.map { abs(Double($0)) }.max() ?? 0
        #expect(Self.close(peak, c["peak"] as! Double))
        #expect(Self.close(samples.reduce(0.0) { $0 + Double($1) } / Double(n), c["mean"] as! Double, 1e-8))
    }

    @Test func renderedSignalsStayBelowTheCeiling() {
        let rate = 48_000.0
        let chime = SoundCheck.chime(sampleRate: rate)
        #expect(chime.count == Int(0.82 * rate))
        #expect((chime.map { abs($0) }.max() ?? 0) < 1.5)
        for noise in SoundCheck.Noise.allCases {
            let loop = SoundCheck.noiseLoop(noise, sampleRate: rate, seconds: 1)
            #expect(loop.left.count == 48_000 && loop.right.count == 48_000)
            #expect(loop.left != loop.right, "decorrelated sides")
            #expect((loop.left.map { abs($0) }.max() ?? 0) < 2, "\(noise)")
        }
        let tone = SoundCheck.toneLoop(hz: 1000, sampleRate: rate)
        #expect(tone.count == 48_000)
        #expect(abs(tone[0]) < 1e-6 && abs(tone[tone.count - 1] - Float(0.58 * sin(-2 * Double.pi * 1000 / 48_000))) < 1e-4)
        let sweep = SoundCheck.sweep(sampleRate: 8000, duration: 2)
        #expect(sweep.count == 16_000 && abs(sweep[0]) < 1e-6 && (sweep.map { abs($0) }.max() ?? 0) <= 0.55)
    }

    @Test func centreIsEqualPower() {
        let g = SoundCheck.Channel.center.gains
        #expect(abs(g.left * g.left + g.right * g.right - 1) < 1e-6)
        #expect(SoundCheck.Channel.left.gains == (1, 0))
    }
}
