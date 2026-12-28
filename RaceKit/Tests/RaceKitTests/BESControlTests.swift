import Foundation
import Testing
@testable import RaceKit

/// BES2600 earbuds behind `BudsSession`, against simulated earbuds.
@MainActor @Suite struct BESControlTests {
    /// The tester's reply (issue #13, 2026-12-28): everything at 100 %, noise off, wear detection on, game mode off.
    static let state = AudioLinkTests.bytes("A500110502010000 0ABD6464640000010001 6098".replacingOccurrences(of: " ", with: ""))

    @MainActor final class Earbuds: RaceTransport {
        var onReady: (() -> Void)?
        var onData: (([UInt8]) -> Void)?
        var onDisconnect: (() -> Void)?
        var isReady: Bool { bes != nil }
        var bes: BESControl?
        var race: [[UInt8]] = []
        func write(_ frame: [UInt8]) throws(TransportError) { race.append(frame) }

        let eq: BESReadsTests.Buds
        var state = BESControlTests.state
        var settings: [[UInt8]] = []
        var ignoresSettings = false, mute = false

        init() throws { eq = BESReadsTests.Buds(try BESReadsTests.customEQ()) }

        func connect(_ writable: Set<BES.Setting> = [.noise]) {
            bes = BESControl(writable: writable, stored: eq.stored, store: { self.eq.stored = $0; return true }) { await self.answer($0) }
            onReady?()
        }

        func disconnect() { bes = nil; onDisconnect?() }

        func answer(_ frame: [UInt8]) async -> BESEQ.Reply {
            if mute { return .init(bytes: nil, accepted: nil) }
            if frame == BES.Read.supportedFunctions.frame { return .init(bytes: state, accepted: true) }
            if frame[3] == 0x32 || frame[3] == 0x33 { return await eq.receive(frame) }
            settings.append(frame)
            if !ignoresSettings, frame[3] == 0x12 {
                state[13] = frame[8]
                state[state.count - 1] = BES.crc8Maxim(state.dropLast())
            }
            return .init(bytes: [0xA5], accepted: true)
        }
    }

    static func session(_ buds: Earbuds) -> BudsSession {
        let s = BudsSession(transport: buds)
        s.keepAliveInterval = .zero
        return s
    }

    static func connected(_ buds: Earbuds, _ writable: Set<BES.Setting> = [.noise]) async -> BudsSession {
        let s = session(buds)
        await withCheckedContinuation { c in
            s.onConnected = { s.onConnected = nil; c.resume() }
            buds.connect(writable)
        }
        return s
    }

    @Test func stateOfTheTestersEarbuds() throws {
        let s = try #require(BES.State(Self.state))
        #expect(s.battery.left.percent == 100 && s.battery.caseLevel.percent == 100 && !s.battery.left.charging)
        #expect(s.noise == .off && s.wearDetection == true && s.gameMode == false)
        #expect(BES.State(Array(Self.state.dropLast()) + [0]) == nil && BES.State([]) == nil)
        #expect(BES.State(BES.Read.supportedFunctions.frame) == nil)
    }

    @Test func settingFramesAndGuard() {
        let b = AudioLinkTests.bytes
        #expect(BES.Setting.noise.frame(0) == b("A5000712013900010092"))
        #expect(BES.Setting.noise.frame(1) == b("A50007120139000101CC"))
        #expect(BES.Setting.noise.frame(2) == b("A500071201390001022E"))
        #expect((UInt8.min...255).filter { BES.Guard.checkSetting(BES.Setting.noise.frame($0)) } == [0, 1, 2])
        for s in [BES.Setting.wearDetection, .gameMode] {   // waiting for approval
            #expect((UInt8.min...255).allSatisfy { !BES.Guard.checkSetting(s.frame($0)) })
        }
        #expect(!BES.Guard.allows(b("A500063101140000CC"), original: nil))
    }

    @Test func connectsReadsAndSwitchesNoise() async throws {
        let buds = try Earbuds(), s = await Self.connected(buds)
        #expect(s.isBES && s.writeAccess == .experimental && s.allowsCustomEQ && s.battery?.right.percent == 100)
        #expect(s.noiseControl == .off && s.settings?.isOn(.wearDetection) == true && s.settings?.isOn(.gameMode) == false)
        #expect(s.eqSelection == 1 && s.eqPreset == .slEQ && s.eqPresetCount == 1 && s.customSlots == nil)
        try await s.setNoiseControl(.anc)
        #expect(s.noiseControl == .anc && buds.settings == [BES.Setting.noise.frame(1)])
        await #expect(throws: BudsError.rejected) { try await s.setNoiseControl(.adaptive) }
        await #expect(throws: BudsError.self) { try await s.setOption(.gameMode, value: 1) }
        #expect(buds.settings.count == 1 && s.settings?.isOn(.gameMode) == false)
        buds.ignoresSettings = true
        await #expect(throws: BudsError.verificationFailed("Setting not applied")) { try await s.setNoiseControl(.off) }
        #expect(s.noiseControl == .anc)
        #expect(buds.race.isEmpty)      // never a RACE frame
        #expect(buds.eq.writes == 0)    // connecting writes nothing
    }

    @Test func switchesNotReleasedStayLocked() async throws {
        let buds = try Earbuds(), s = await Self.connected(buds, [])
        await #expect(throws: BudsError.self) { try await s.setNoiseControl(.anc) }
        #expect(buds.settings.isEmpty && s.noiseControl == .off)
        // Not even when a build asks for a switch that is not approved.
        #expect(BESControl(writable: [.gameMode], stored: nil, store: { _ in true }, send: { _ in .init(bytes: nil, accepted: nil) }).writable.isEmpty)
    }

    @Test func ownEQAndBack() async throws {
        let buds = try Earbuds(), original = buds.eq.eq
        var s = await Self.connected(buds)
        try await s.setBESEQ(BESReadsTests.changes([-6, -6]))
        #expect(s.besEQ == .changed && s.eqPreset == nil && s.eqSelection == 6 && buds.eq.eq != original)
        // The same EQ again writes nothing, also on a new connection.
        let writes = buds.eq.writes
        buds.disconnect()
        #expect(!s.isReady && s.besEQ == nil)
        s = await Self.connected(buds)
        #expect(s.besEQ == .changed)
        try await s.setBESEQ(BESReadsTests.changes([-6, -6]))
        #expect(buds.eq.writes == writes)
        try await s.setEQPreset(.slEQ)
        #expect(s.eqPreset == .slEQ && buds.eq.eq == original)
    }

    @Test func eqFromAnotherApp() async throws {
        let buds = try Earbuds(), original = buds.eq.eq
        var s = await Self.connected(buds)
        buds.disconnect()
        let foreign = BESReadsTests.patched(original, [16: -4])
        buds.eq.eq = foreign
        s = await Self.connected(buds)
        #expect(s.besEQ == .otherEQ && s.eqPreset == nil && s.eqSelection == nil && buds.eq.writes == 0)
        try await s.setBESEQ(BESReadsTests.changes([-6]))
        #expect(s.besEQ == .changed && buds.eq.stored?.replaced == [foreign] && buds.eq.stored?.original == original)
        buds.disconnect()
        buds.eq.eq = foreign
        s = await Self.connected(buds)
        #expect(s.adoptBESEQ() && s.besEQ == .original && buds.eq.stored?.original == foreign)
        #expect(buds.eq.stored?.replaced?.contains(original) == true)
    }

    @Test func flatTakesTheirOwnEQOut() async throws {
        let buds = try Earbuds(), s = await Self.connected(buds)
        try await s.setBESEQ([], flat: true)
        let now = try #require(BES.parseEQ(buds.eq.eq))
        let ear = zip(PEQFit.grid, now.responseDB).filter { (60...12000).contains($0.0) }.map(\.1)
        #expect(ear.max()! - ear.min()! < 2)
    }

    @Test func silentUntilTheyAnswer() async throws {
        let buds = try Earbuds(), s = Self.session(buds)
        buds.mute = true
        buds.connect()
        for _ in 0..<100 where !s.isSilent { try await Task.sleep(for: .milliseconds(30)) }
        #expect(s.isSilent && s.writeAccess == .readOnly && !s.allowsCustomEQ)
        buds.mute = false
        try await s.readSettings()
        for _ in 0..<100 where s.besEQ == nil { try await Task.sleep(for: .milliseconds(30)) }
        #expect(!s.isSilent && s.allowsCustomEQ)
    }

    @Test func theirEQAsFactoryTuning() async throws {
        let buds = try Earbuds(), s = await Self.connected(buds)
        let curve = try await s.readStockCurve(.slEQ), eq = try #require(BES.parseEQ(buds.eq.eq))
        for (a, b) in zip(curve.responseDB(at: PEQFit.grid), eq.responseDB) { #expect(abs(a - b - Double(eq.gainLeft)) < 0.01) }
        let report = await s.collectDiagnostics()
        #expect(report.chip == "BES2600" && report.queries?["BES EQ original"] != "none" && buds.race.isEmpty)
    }
}
