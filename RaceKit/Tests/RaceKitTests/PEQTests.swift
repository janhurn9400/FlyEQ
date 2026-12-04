import Foundation
import Testing
@testable import RaceKit

/// Airoha PEQ port against the library's own output (shared/fixtures/airoha-peq-vectors.json, same as tools/test_airoha_peq.py).
struct PEQVectors: Decodable {
    struct Case: Decodable { let fs: Double; let bands: [[Double]]; let master: Double; let code: Int; let shorts: [Int16]? }
    let cases: [Case]

    static let shared: PEQVectors = {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(PEQVectors.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/airoha-peq-vectors.json")))
    }()
}

@Suite struct PEQLibraryTests {
    @Test func coefficientsMatchTheLibraryBitForBit() {
        let cases = PEQVectors.shared.cases
        #expect(cases.count >= 30)
        for (i, c) in cases.enumerated() {
            let (code, shorts) = AirohaPEQ.coefficients(sampleRate: c.fs, bands: c.bands.map { ($0[0], $0[1], $0[2]) },
                                                        masterGain: c.master)
            #expect(code == c.code, "case \(i)")
            #expect(shorts == c.shorts, "case \(i)")
        }
    }

    /// The exact frame verified on the buds on 2026-12-03 (race_cli.py peq-realtime, docs/protocol.md).
    @Test func buildsTheFrameVerifiedOnTheBuds() throws {
        let frame = try FlyccCommand.realtimePEQ([PEQBand(frequency: 100, gain: 9, q: 0.7)])
        #expect(hexString(frame) == "05 5A 43 00 03 0E 00 02 00 00 00 01 00 0D 00 01 00 90 6B 00 22 41 96 00 26 F3 67 00 11 C8 80 00 BE 75 7E 00 21 CF 04 00 E9 02 00 0D 00 01 00 90 6B 00 22 1B 96 00 BA 3D 68 00 0F B8 80 00 46 95 7E 00 09 CE 04 00 D5"
            .replacingOccurrences(of: " ", with: " "))
    }

    @Test func rejectsValuesOutsideTheLimits() {
        let bad: [[PEQBand]] = [
            [],
            [PEQBand(frequency: 100, gain: 13, q: 1)],
            [PEQBand(frequency: 10, gain: 3, q: 1)],
            [PEQBand(frequency: 100, gain: 3, q: 20)],
            Array(repeating: PEQBand(frequency: 100, gain: 3, q: 1), count: 11),
        ]
        for bands in bad { #expect(throws: PEQError.self) { try FlyccCommand.realtimePEQ(bands) } }
        #expect(throws: PEQError.self) { try FlyccCommand.realtimePEQ([PEQBand(frequency: 100, gain: 3, q: 1)], masterGain: 2) }
    }

    @Test func clampsIntoRange() {
        let c = PEQBand(frequency: 5, gain: 20, q: 50).clamped
        #expect(c == PEQBand(frequency: 20, gain: 12, q: 10))
    }

    @Test func displayResponsePeaksAtTheBand() {
        let r = AirohaPEQ.responseDB([PEQBand(frequency: 1000, gain: 12, q: 4)], at: [100, 1000, 6000])
        #expect(abs(r[1] - 12) < 0.01)
        #expect(abs(r[0]) < 0.1 && abs(r[2]) < 0.1)
    }
}

@Suite struct PEQGuardTests {
    @Test func allowsWellFormedCurves() throws {
        #expect(OutgoingGuard.check(try FlyccCommand.realtimePEQ([PEQBand(frequency: 100, gain: 9, q: 0.7)])).allowed)
        let ten = (1...10).map { PEQBand(frequency: Double($0) * 1000, gain: 1, q: 1) }
        #expect(OutgoingGuard.check(try FlyccCommand.realtimePEQ(ten)).allowed)
    }

    @Test func refusesMalformedOrForeignPayloads() throws {
        let good = try AirohaPEQ.realtimePayload([PEQBand(frequency: 100, gain: 9, q: 0.7)])
        var wrongRate = good; wrongRate[5] = 7
        var wrongCount = good; wrongCount[9] = 2
        for p in [wrongRate, wrongCount, Array(good.dropLast()), good + [0], [0x01] + good.dropFirst()] {
            #expect(!OutgoingGuard.check(RaceFrame.encode(type: .command, id: RaceID.peqRealtime, payload: p)).allowed)
        }
        #expect(!OutgoingGuard.check(RaceFrame.encode(type: .commandNoResponse, id: RaceID.peqRealtime, payload: good)).allowed)
    }
}

@MainActor
@Suite struct PEQSessionTests {
    func makeSession() -> (BudsSession, MockBuds) {
        let buds = MockBuds()
        let s = BudsSession(transport: buds)
        s.keepAliveInterval = .zero
        s.requestTimeout = .milliseconds(300)
        return (s, buds)
    }

    @Test func setCustomEQSendsAndRemembersTheCurve() async throws {
        let (s, buds) = makeSession()
        let bands = [PEQBand(frequency: 60, gain: 6, q: 1)]
        try await s.setCustomEQ(bands)
        #expect(s.customEQ == bands)
        #expect(buds.peqFrames.count == 1)
    }

    @Test func rejectedCustomEQThrows() async {
        let (s, buds) = makeSession()
        buds.rejectPEQ = true
        await #expect(throws: BudsError.rejected) { try await s.setCustomEQ([PEQBand(frequency: 60, gain: 6, q: 1)]) }
        #expect(s.customEQ == nil)
    }

    @Test func selectingTheSamePresetAfterCustomEQGoesViaANeighbour() async throws {
        let (s, buds) = makeSession()
        try await s.refresh()
        #expect(s.eqPreset == .ultraBass)
        try await s.setCustomEQ([PEQBand(frequency: 60, gain: 6, q: 1)])
        buds.written.removeAll()
        try await s.setEQPreset(.ultraBass)
        let sets = buds.written.filter { $0.count == 11 && $0[6] == VendorSub.set }
        #expect(sets.count == 2)
        #expect(sets.last == FlyccCommand.set(EQPreset.ultraBass))
        #expect(s.customEQ == nil)
        #expect(s.eqPreset == .ultraBass)
    }
}
