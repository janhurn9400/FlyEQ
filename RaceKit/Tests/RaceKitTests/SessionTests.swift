import Foundation
import Testing
@testable import RaceKit

/// Simulates the buds as observed live on 2026-12-03.
@MainActor
final class MockBuds: RaceTransport {
    var onReady: (() -> Void)?
    var onData: (([UInt8]) -> Void)?
    var onDisconnect: (() -> Void)?
    var isReady = true

    var written: [[UInt8]] = []
    var settings = hex("0a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff")
    var info: [UInt8] = [0x09, 0x91, 0xAD, 0x63, 0x63, 0x21, 0x78, 0x1B, 0x00, 0x64, 0x64, 0x4B, 0x85]
    var ignoreSets = false  // simulate firmware that acks but does not apply
    var silent = false      // simulate no answer at all
    var rejectPEQ = false   // answer 0x0E03 with a non-zero status
    var peqFrames: [[UInt8]] = []
    var chipName = "AB1571AM_Earbuds"  // NVKEY 0x1002, as the real buds report it
    var nvkeys: [UInt16: [UInt8]] = [:]  // further NVKEY values (anything else answers [0])
    var transparencyGain: [UInt8] = [0, 0]  // 0x0E06 0F / 0x0901 module 7
    var group = 1                         // 0x0900 / 0x0901 EQ group
    var failWritesTo: UInt16?             // simulate a 0x0A01 that is refused for this key
    var failPartnerWritesTo: UInt16?      // the same on the second cup
    var garbleWritesTo: UInt16?           // answers OK but stores something else, once
    var dropAfterWriteTo: UInt16?         // the link breaks right after this key was written on the second cup
    var targets: [UInt8] = [0, 0]         // 0x0D00 answer; default = one cup (no relay partner)
    var prepareStatus: UInt8 = 1          // 0x0A03 ack; the Max's partner cup answers 2, the AB157x 1
    var partnerNVKeys: [UInt16: [UInt8]] = [:]  // the second cup's own store, reached through the relay 0x0D01
    var losesLimiter = (connected: 0, other: 0)  // so many reads of 0xE106 are not answered
    var cutsLimiter = 0  // so many of the second cup's answers are cut short
    var nvkeyDelays: [UInt16: Duration] = [:]  // answer these NVKEY reads late

    func write(_ frame: [UInt8]) throws(TransportError) {
        let v = OutgoingGuard.check(frame)
        guard v.allowed else { throw .blocked(v.reason) }
        guard isReady || dropAfterWriteTo == nil else { throw .notReady }  // the link broke
        written.append(frame)
        guard !silent, let p = try? RaceFrame.decode(frame) else { return }
        if p.id == RaceID.nvkeyRead, p.payload.count == 4 {
            let key = UInt16(p.payload[0]) | UInt16(p.payload[1]) << 8
            let value: [UInt8] = key == ChipInfo.nameKey ? Array(chipName.utf8)
                : key == ChipInfo.firmwareKey ? Array("V310.1.705.59".utf8) : nvkeys[key] ?? [0]
            let frame = RaceFrame.encode(type: .response, id: RaceID.nvkeyRead,
                                         payload: [UInt8(value.count & 0xFF), UInt8(value.count >> 8)] + value)
            let delay = nvkeyDelays[key]
            if key == MusicLimiter.nvkey, losesLimiter.connected > 0 { losesLimiter.connected -= 1; return }
            Task { @MainActor in
                if let delay { try? await Task.sleep(for: delay) }
                self.onData?(frame)
            }
            return
        }
        func answer(_ payload: [UInt8]) {
            let f = RaceFrame.encode(type: .response, id: p.id, payload: payload)
            Task { @MainActor in self.onData?(f) }
        }
        switch p.id {
        case RaceID.nvkeyPrepare: answer([prepareStatus]); return
        case RaceID.nvkeyWrite:
            let key = UInt16(p.payload[0]) | UInt16(p.payload[1]) << 8
            if key == failWritesTo { answer([1]); return }
            nvkeys[key] = Array(p.payload[2...])
            if key == garbleWritesTo { nvkeys[key]![100] ^= 0xFF; garbleWritesTo = nil }
            if key == 0xF234 { showOldLayoutGroup() }
            answer([0]); return
        case RaceID.relay:
            guard Array(p.payload.prefix(2)) == OldLayoutSlots.partner(fromTargets: targets),
                  let q = try? RaceFrame.decode(Array(p.payload[2...])) else { return }
            let key = q.payload.count >= 2 ? UInt16(q.payload[0]) | UInt16(q.payload[1]) << 8 : 0
            var inner: [UInt8] = [0]
            switch q.id {
            case RaceID.nvkeyPrepare: inner = [prepareStatus]
            case RaceID.nvkeyWrite:
                if key == failPartnerWritesTo { inner = [1]; break }
                partnerNVKeys[key] = Array(q.payload[2...])
                if key == dropAfterWriteTo {
                    isReady = false
                    Task { @MainActor in self.onDisconnect?() }
                    return
                }
            case RaceID.nvkeyRead:
                let v = partnerNVKeys[key] ?? [0]
                inner = [UInt8(v.count & 0xFF), UInt8(v.count >> 8)] + v
                if key == MusicLimiter.nvkey {
                    if losesLimiter.other > 0 { losesLimiter.other -= 1; return }
                    if cutsLimiter > 0 { cutsLimiter -= 1; inner = Array(inner.prefix(500)) }
                }
            default: break
            }
            answer([0])
            let f = RaceFrame.encode(type: .indication, id: RaceID.relay,
                                     payload: p.payload.prefix(2) + RaceFrame.encode(type: .response, id: q.id, payload: inner))
            Task { @MainActor in self.onData?(f) }
            return
        case RaceID.peqGroupApply: answer([0]); return
        case RaceID.eqSelect:
            group = Int(p.payload[2])
            settings[10] = settings[10] & 0xF0 | UInt8(group - 1)
            showOldLayoutGroup()
            answer([0, 0, 0]); return
        case TransparencyGain.ancID:
            transparencyGain = Array(p.payload[2...3])
            answer([0, 0x0F] + transparencyGain + [2, 2]); return
        case RaceID.eqCurrent where p.payload == [7, 0]: answer([7, 0, 0] + transparencyGain); return
        case RaceID.eqCurrent: answer([0, 0, 0, UInt8(group)]); return
        case RaceID.targets: answer(targets); return
        default: break
        }
        if p.id == RaceID.peqRealtime {
            peqFrames.append(frame)
            let ack = RaceFrame.encode(type: .response, id: RaceID.peqRealtime, payload: [rejectPEQ ? 0x01 : 0x00])
            Task { @MainActor in self.onData?(ack) }
            return
        }
        switch p.payload.first {
        case VendorSub.info:
            reply(info)
        case VendorSub.settings:
            reply(settings)
            reply([0x0D, 0x04, 0x00])
        case VendorSub.set:
            let (id, value) = (p.payload[1], p.payload[4])
            if !ignoreSets {
                if id == SettingID.noiseControl { settings[9] = value }
                // The Max ignores the preset setting (but answers OK) while group 6 or later plays.
                if id == SettingID.eqPreset, nvkeys[0xF234] == nil || group <= 5 {
                    settings[10] = (nvkeys[0xF234] == nil ? 0x50 : settings[10] & 0xF0) + value
                    group = Int(value) + 1
                }
                if BudsOption(rawValue: id) != nil || id == 27 { settings[Int(id)] = value }
            }
            reply(id == SettingID.eqPreset ? [0x0F, id, 0x01, 0x00, 0x00, 0x51] : [0x0F, id, 0x01, 0x00, 0x00])
        default:
            break
        }
    }

    /// The Max's settings EQ byte: groups in the list minus the hidden fourth one, and the selected index. With one
    /// slot saved and playing that is 0x44, as in the tester's report of 2026-12-25.
    private func showOldLayoutGroup() {
        guard let list = nvkeys[0xF234], let groups = PEQSlots.parseGroupList(list)?.count else { return }
        // From group 6 on the Max reports index 0 (log of 2026-12-26: 0x50 while 0x0901 answered 6).
        settings[10] = UInt8((groups - 1) << 4 | (group > 5 ? 0 : group - 1))
    }

    func reply(_ payload: [UInt8]) {
        let frame = RaceFrame.encode(type: .response, id: RaceID.vendor, payload: payload)
        // deliver split into two notifications to exercise reassembly
        let cut = frame.count / 2
        let data = onData
        Task { @MainActor in
            data?(Array(frame[..<cut]))
            data?(Array(frame[cut...]))
        }
    }

    func push(_ payload: [UInt8]) { onData?(RaceFrame.encode(type: .response, id: RaceID.vendor, payload: payload)) }
}

/// A link that is never ready, like CoreBluetoothLink before connecting.
@MainActor
final class DeadLink: RaceTransport {
    var onReady: (() -> Void)?
    var onData: (([UInt8]) -> Void)?
    var onDisconnect: (() -> Void)?
    var isReady = false
    func write(_ frame: [UInt8]) throws(TransportError) { throw .notReady }
}

@MainActor
@Suite struct SessionTests {
    func makeSession(_ buds: MockBuds = MockBuds()) -> (BudsSession, MockBuds) {
        let s = BudsSession(transport: buds)
        s.keepAliveInterval = .zero
        s.requestTimeout = .milliseconds(300)
        return (s, buds)
    }

    /// The answer to 0x0A00 names no key: a late answer to a timed-out read must not answer the next one.
    @Test func lateNVKeyAnswerDoesNotAnswerTheNextRead() async throws {
        let (s, buds) = makeSession()
        buds.nvkeys[0xE410] = [0xAA]
        buds.nvkeys[0xE411] = [0xBB]
        buds.nvkeyDelays[0xE410] = .milliseconds(500)  // after the 300 ms timeout
        buds.nvkeyDelays[0xE411] = .milliseconds(250)  // A's late answer would come first
        await #expect(throws: BudsError.self) { try await s.readNVKey(0xE410) }
        #expect(try await s.readNVKey(0xE411) == [0xBB])
    }

    /// The name the user gave the earbuds stays out of the log and the diagnostics report.
    @Test func userDeviceNameIsHiddenInReportAndLog() async throws {
        let (s, buds) = makeSession()
        let name = Array("Anna's Buds".utf8)
        buds.nvkeys[0xF203] = name
        let report = await s.collectDiagnostics()
        #expect(report.nvkeys["0xF203 Device name (user)"] == "set, \(name.count) bytes (content hidden)")
        let hexName = name.map { String(format: "%02x", $0) }.joined()
        #expect(!s.log.contains { e in
            e.bytes.map { String(format: "%02x", $0) }.joined().contains(hexName)
        })
        #expect(s.log.contains { $0.text.contains("content hidden (\(name.count) bytes)") })
    }

    @Test func refreshReadsInfoBatteryAndSettings() async throws {
        let (s, buds) = makeSession()
        try await s.refresh()
        #expect(s.battery?.left.percent == 100)
        #expect(s.battery?.caseLevel.percent == 75)
        #expect(s.noiseControl == .anc)
        #expect(s.eqPreset == .ultraBass)
        #expect(buds.written.contains(FlyccCommand.requestInfo()))
        #expect(buds.written.contains(FlyccCommand.requestSettings()))
    }

    @Test func setNoiseControlSendsFlyccBytesAndVerifies() async throws {
        let (s, buds) = makeSession()
        try await s.setNoiseControl(.transparency)
        #expect(buds.written.contains(hex("055a070000210f09000003")))
        #expect(s.noiseControl == .transparency)
    }

    @Test func setEQPresetVerifiesIndex10() async throws {
        let (s, buds) = makeSession()
        try await s.setEQPreset(.pureVoice)
        #expect(buds.written.contains(hex("055a070000210f0a000001")))
        #expect(s.eqPreset == .pureVoice)
        #expect(s.settings?.raw[10] == 0x51)
    }

    @Test func reportsWhenSettingIsNotApplied() async {
        let buds = MockBuds()
        buds.ignoreSets = true
        let (s, _) = makeSession(buds)
        await #expect(throws: BudsError.verificationFailed("Transparency not applied")) {
            try await s.setNoiseControl(.transparency)
        }
    }

    @Test func timesOutWithoutAnswer() async {
        let buds = MockBuds()
        buds.silent = true
        let (s, _) = makeSession(buds)
        await #expect(throws: BudsError.timeout) { try await s.readSettings() }
    }

    @Test func silentBudsAreReportedAndRecover() async throws {
        let buds = MockBuds()
        buds.silent = true
        let (s, _) = makeSession(buds)
        var connected = 0
        s.onConnected = { connected += 1 }
        for _ in 0..<100 where !s.isSilent { try await Task.sleep(for: .milliseconds(100)) }
        #expect(s.isSilent)
        #expect(connected == 0)
        // The other device lets go: the next answer ends the silence and everything is read.
        buds.silent = false
        buds.push([0x0D, 0x00, 0x5E, 0x5F, 0xE3, 0x85])
        #expect(!s.isSilent)
        for _ in 0..<50 where s.settings == nil || connected == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(s.settings != nil)
        #expect(connected == 1)
    }

    @Test func answeringBudsAreNotSilent() async throws {
        let (s, _) = makeSession()
        for _ in 0..<40 where s.settings == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(s.settings != nil)
        #expect(!s.isSilent)
    }

    @Test func batteryPushUpdatesState() {
        let (s, buds) = makeSession()
        buds.push([0x0D, 0x00, 0x5E, 0x5F, 0xE3, 0x85])
        #expect(s.battery?.left.percent == 95)
        #expect(s.battery?.right.percent == 94)
        #expect(s.battery?.caseLevel == Level(byte: 0xE3))
        #expect(s.battery?.caseLevel.charging == true)
    }

    /// A link that breaks while the chip is being read says nothing about the chip: the next connection reads it anew.
    @Test func brokenLinkDuringChipReadDoesNotLockTheNextConnection() async throws {
        for key in [ChipInfo.nameKey, ChipInfo.firmwareKey] {
            let buds = MockBuds()
            buds.isReady = false
            buds.nvkeyDelays[key] = .milliseconds(150)
            let (s, _) = makeSession(buds)
            s.requestTimeout = .seconds(1)
            buds.isReady = true
            buds.onReady?()
            try await Task.sleep(for: .milliseconds(60))
            #expect(s.chip == nil)
            buds.isReady = false
            buds.onDisconnect?()
            try await Task.sleep(for: .milliseconds(200))
            #expect(s.chip == nil)
            #expect(!s.chipUnknown)
            buds.nvkeyDelays = [:]
            buds.chipName = "AB1562E_Headset"
            buds.isReady = true
            buds.onReady?()
            for _ in 0..<100 where s.chip == nil { try await Task.sleep(for: .milliseconds(50)) }
            #expect(s.chip?.name == "AB1562E_Headset")
            #expect(!s.chipUnknown)
        }
    }

    /// Dropped and back within the first read: the app hears "connected" once.
    @Test func quickReconnectReportsConnectedOnce() async throws {
        let buds = MockBuds()
        buds.isReady = false
        buds.nvkeyDelays[ChipInfo.nameKey] = .milliseconds(80)
        let (s, _) = makeSession(buds)
        var connected = 0
        s.onConnected = { connected += 1 }
        buds.onReady?()
        try await Task.sleep(for: .milliseconds(20))
        buds.onDisconnect?()
        buds.onReady?()
        for _ in 0..<100 where connected == 0 { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(300))  // a second report would come now
        #expect(connected == 1)
        #expect(s.chip != nil)
    }

    /// Other earbuds must not be judged (or shown) by the settings of the ones before.
    @Test func otherEarbudsDoNotInheritSettings() async throws {
        let (s, buds) = makeSession()
        try await s.refresh()
        #expect(s.settings != nil)
        buds.onDisconnect?()
        #expect(s.settings != nil)  // the same pair usually comes right back
        buds.chipName = "AB1562E_Headset"
        buds.settings = []
        buds.onReady?()
        for _ in 0..<100 where s.chip == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(s.chip?.name == "AB1562E_Headset")
        #expect(s.settings == nil)
        #expect(s.writeAccess == .readOnly)
        await #expect(throws: BudsError.self) { try await s.setNoiseControl(.anc) }
    }

    @Test func notConnectedFailsFast() async {
        let dead = BudsSession(transport: DeadLink())
        await #expect(throws: BudsError.notConnected) { try await dead.readSettings() }
    }
}

@MainActor
@Suite struct RefreshCoalescingTests {
    @Test func concurrentRefreshesSendOnce() async throws {
        let buds = MockBuds()
        let s = BudsSession(transport: buds)
        s.keepAliveInterval = .zero
        async let a: Void = s.refresh()
        async let b: Void = s.refresh()
        _ = try await (a, b)
        #expect(buds.written.filter { $0 == FlyccCommand.requestInfo() }.count == 1)
        #expect(buds.written.filter { $0 == FlyccCommand.requestSettings() }.count == 1)
        try await s.refresh()  // a later refresh reads again
        #expect(buds.written.filter { $0 == FlyccCommand.requestInfo() }.count == 2)
    }
}

@MainActor
@Suite struct ChipTests {
    func makeSession(chip: String) -> (BudsSession, MockBuds) {
        let buds = MockBuds()
        buds.chipName = chip
        let s = BudsSession(transport: buds)
        s.keepAliveInterval = .zero
        s.requestTimeout = .milliseconds(300)
        return (s, buds)
    }

    @Test func readsChipAndFirmware() async throws {
        let (s, _) = makeSession(chip: "AB1571AM_Earbuds")
        try await s.refresh()
        #expect(s.chip == ChipInfo(name: "AB1571AM_Earbuds", firmware: "V310.1.705.59"))
        #expect(s.chip?.isVerified == true)
        #expect(s.chip?.shortName == "AB1571AM")
    }

    @Test func otherChipWithFlyccLayoutIsExperimental() async throws {
        let (s, buds) = makeSession(chip: "AB1565")
        try await s.refresh()
        #expect(s.writeAccess == .experimental)
        try await s.setNoiseControl(.transparency)  // written and read back
        #expect(s.noiseControl == .transparency)
        #expect(buds.written.contains(hex("055a070000210f09000003")))
    }

    @Test func shortLayoutGetsNoisePresetsButNoCustomEQ() async throws {
        let (s, buds) = makeSession(chip: "AB1562E")
        // Max V3 TB settings from a tester's report: 31 bytes, 3 EQ groups.
        buds.settings = hex("0a01000002010202010130000101010101" + "4b4b000100010100020005ffff01")
        try await s.refresh()
        #expect(s.writeAccess == .experimental && !s.allowsCustomEQ)
        try await s.setNoiseControl(.anc)  // written and read back
        #expect(s.noiseControl == .anc)
        await #expect(throws: BudsError.rejected) { try await s.setEQPreset(.hiFi) }  // index 3 of only 3
        await #expect(throws: BudsError.rejected) { try await s.setOption(.conversationAwareness, value: 1) }
        await #expect(throws: BudsError.unverifiedChip("AB1562E")) {
            try await s.setCustomEQ([PEQBand(frequency: 60, gain: 6, q: 1)])
        }
        #expect(buds.peqFrames.isEmpty)
        // Once the app says the picked model has its live EQ confirmed, custom EQs go out (RAM only).
        s.liveEQUnlocked = { true }
        #expect(s.allowsCustomEQ)
        try await s.setCustomEQ([PEQBand(frequency: 80, gain: 9, q: 0.8)], masterGain: -6)
        #expect(buds.peqFrames.count == 1)
        await #expect(throws: BudsError.unverifiedChip("AB1562E")) {
            try await s.saveSlot(1, bands: [PEQBand(frequency: 80, gain: 9, q: 0.8)])
        }
    }

    /// Factory tunings of the Max V3 TB come from its old-layout keys (tester's report, shared fixture).
    @Test func oldLayoutStockCurves() async throws {
        struct Fixture: Decodable {
            struct Preset: Decodable { let index: Int; let nvkey: String; let stages: Int }
            let settings: String
            let nvkeys: [String: String]
            let presets: [Preset]
        }
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/stock-presets-ab1562e.json")))
        let (s, buds) = makeSession(chip: "AB1562E")
        buds.settings = hex(f.settings)
        for (k, v) in f.nvkeys { buds.nvkeys[UInt16(k.dropFirst(2), radix: 16)!] = hex(v) }
        try await s.refresh()
        s.liveEQUnlocked = { true }
        for p in f.presets {
            let curve = try await s.readStockCurve(EQPreset(rawValue: UInt8(p.index))!)
            #expect(curve.stages.count == p.stages)
            #expect(curve == StockCurve(nvkeyValue: hex(f.nvkeys[p.nvkey]!)))
        }
        // Only the three presets the settings announce, although the list holds a fourth curve.
        await #expect(throws: BudsError.rejected) { try await s.readStockCurve(.hiFi) }
        // Ultra Bass lifts the low end most, Pure Voice leans towards the presence range.
        let bass = try await s.readStockCurve(EQPreset(rawValue: 1)!).responseDB(at: [32, 2000])
        let voice = try await s.readStockCurve(EQPreset(rawValue: 2)!).responseDB(at: [32, 2000])
        // (+12.8 dB at 32 Hz against +6.4 dB; relative to its low end Pure Voice keeps more at 2 kHz.)
        #expect(bass[0] > voice[0] && voice[1] - voice[0] > bass[1] - bass[0])
    }

    /// The function test's save trial on the Max V3 TB: slot 1 written, appended as group 5, selected, then undone.
    @Test func oldLayoutSaveTrial() async throws {
        struct Fixture: Decodable { let settings: String; let nvkeys: [String: String] }
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/stock-presets-ab1562e.json")))
        let (s, buds) = makeSession(chip: "AB1562E")
        buds.settings = hex(f.settings)
        for (k, v) in f.nvkeys { buds.nvkeys[UInt16(k.dropFirst(2), radix: 16)!] = hex(v) }
        buds.nvkeys[0xF27C] = [0]
        buds.group = 2
        try await s.refresh()
        let list = try #require(buds.nvkeys[0xF234])
        // Without the live EQ unlocked (no model picked) nothing is written.
        await #expect(throws: BudsError.rejected) { _ = try await s.prepareOldLayoutTrial() }
        s.liveEQUnlocked = { true }
        let bands = [PEQBand(frequency: 80, gain: 9, q: 0.8)]
        let trial = try await s.prepareOldLayoutTrial()
        #expect(trial.group == 5 && trial.previousGroup == 2 && trial.coef == [0] && trial.groupList == list)
        try await s.oldLayoutTrialSave(trial, bands: bands, masterGain: -6)
        #expect(buds.group == 5)
        #expect(buds.nvkeys[0xF27C] == (try OldLayoutSlots.coefficientData(bands, masterGain: -6)))
        #expect(PEQSlots.parseGroupList(buds.nvkeys[0xF234]!)?.last?.first?.key == 0xF27C)
        // Nothing went to the AB1571AM keys, nothing was relayed.
        #expect(buds.nvkeys.keys.allSatisfy { !(0xE400...0xE4FF).contains($0) && !(0xEF00...0xEF1F).contains($0) })
        #expect(!buds.written.contains { (try? RaceFrame.decode($0))?.id == RaceID.relay })
        // A second trial is refused while slot 1 is in the list.
        await #expect(throws: BudsError.self) { _ = try await s.prepareOldLayoutTrial() }
        try await s.undoOldLayoutTrial(trial)
        #expect(buds.group == 2 && buds.nvkeys[0xF234] == list && buds.nvkeys[0xF27C] == [0])
    }

    /// A refused write halfway leaves nothing the undo can't put back.
    @Test func oldLayoutSaveTrialUndoesAfterFailure() async throws {
        struct Fixture: Decodable { let settings: String; let nvkeys: [String: String] }
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/stock-presets-ab1562e.json")))
        let (s, buds) = makeSession(chip: "AB1562E")
        buds.settings = hex(f.settings)
        for (k, v) in f.nvkeys { buds.nvkeys[UInt16(k.dropFirst(2), radix: 16)!] = hex(v) }
        buds.nvkeys[0xF27C] = [0]
        try await s.refresh()
        s.liveEQUnlocked = { true }
        let list = try #require(buds.nvkeys[0xF234])
        let trial = try await s.prepareOldLayoutTrial()
        buds.failWritesTo = 0xF234
        await #expect(throws: BudsError.self) {
            try await s.oldLayoutTrialSave(trial, bands: [PEQBand(frequency: 80, gain: 9, q: 0.8)], masterGain: -6)
        }
        #expect(buds.nvkeys[0xF27C] != [0])  // the coefficients went in before the list failed
        buds.failWritesTo = nil
        try await s.undoOldLayoutTrial(trial)
        #expect(buds.nvkeys[0xF234] == list && buds.nvkeys[0xF27C] == [0] && buds.group == 1)
    }

    /// The Max V3 TB as measured: two cups with their own stores, prepare status 2, EQ byte 0x44 with a slot playing.
    private func maxSession() throws -> (BudsSession, MockBuds) {
        struct Fixture: Decodable { let settings: String; let nvkeys: [String: String] }
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/stock-presets-ab1562e.json")))
        let (s, buds) = makeSession(chip: "AB1562E")
        buds.settings = hex(f.settings)
        for (k, v) in f.nvkeys { buds.nvkeys[UInt16(k.dropFirst(2), radix: 16)!] = hex(v) }
        for i in 0..<4 { buds.nvkeys[0xF27C + UInt16(i)] = [0] }
        buds.partnerNVKeys = buds.nvkeys
        buds.targets = hex("000005070305")
        buds.prepareStatus = 2
        s.liveEQUnlocked = { true }
        return (s, buds)
    }

    /// The real old-layout "Save to earbuds" on both cups. Everything must stay writable while a slot plays.
    @Test func oldLayoutSaveReadSelectReset() async throws {
        let (s, buds) = try maxSession()
        try await s.refresh()
        let list0 = try #require(buds.nvkeys[0xF234])
        let groups0 = try #require(PEQSlots.parseGroupList(list0)).count
        #expect(s.eqPresetCount == 3)
        let bands = [PEQBand(frequency: 80, gain: 9, q: 0.8)]
        let coef = try OldLayoutSlots.coefficientData(bands, masterGain: -6)

        try await s.saveOldLayoutSlot(2, bands: bands, masterGain: -6)
        #expect(buds.nvkeys[0xF27E] == coef && buds.partnerNVKeys[0xF27E] == coef)
        #expect(buds.nvkeys[0xF234] == buds.partnerNVKeys[0xF234])
        #expect(buds.group == groups0 + 1)
        #expect(buds.settings[10] == 0x44)
        // The slot must not lock the app, nor show up as a fourth factory preset.
        #expect(s.writeAccess == .experimental && s.allowsCustomEQ)
        #expect(s.eqSelection == groups0 + 1 && s.eqPreset == nil && s.eqPresetCount == 3)
        var slots = try #require(s.customSlots)
        #expect(slots[2].content == .unknown && slots[2].selection == groups0 + 1 && slots[2].coef == coef)
        #expect([0, 1, 3].allSatisfy { slots[$0].content == .empty && slots[$0].coef == nil })

        // Back to a factory preset and to the slot again.
        try await s.setEQPreset(.slEQ)
        #expect(buds.group == 1 && s.eqPreset == .slEQ)
        await #expect(throws: BudsError.rejected) { try await s.setEQPreset(EQPreset.allCases[3]) }
        try await s.selectOldLayoutSlot(2)
        #expect(buds.group == groups0 + 1)

        try await s.resetOldLayoutSlot(2)
        #expect(buds.nvkeys[0xF27E] == [0] && buds.partnerNVKeys[0xF27E] == [0])
        #expect(buds.nvkeys[0xF234] == list0 && buds.partnerNVKeys[0xF234] == list0)
        #expect(buds.group == 1 && s.eqPresetCount == 3)
        slots = try #require(s.customSlots)
        #expect(slots[2].content == .empty)
    }

    /// Without the second cup nothing is written: one cup alone would play another EQ than the other.
    @Test func oldLayoutWritesNothingToOneCupAlone() async throws {
        let (s, buds) = try maxSession()
        try await s.refresh()
        try await s.saveOldLayoutSlot(0, bands: [PEQBand(frequency: 80, gain: 3, q: 1)])
        buds.targets = hex("0000")
        let (keys, group) = (buds.nvkeys, buds.group)
        let missing = BudsError.verificationFailed("The second ear cup did not answer")
        await #expect(throws: missing) { try await s.saveOldLayoutSlot(1, bands: [PEQBand(frequency: 80, gain: 6, q: 1)]) }
        await #expect(throws: missing) { try await s.resetOldLayoutSlot(0) }
        #expect(buds.nvkeys == keys && buds.group == group)
    }

    /// Freeing a slot moves the groups behind it up: the slot that was playing plays on under its new number.
    @Test func oldLayoutResetKeepsLaterSlotPlaying() async throws {
        let (s, buds) = try maxSession()
        try await s.refresh()
        try await s.saveOldLayoutSlot(0, bands: [PEQBand(frequency: 80, gain: 3, q: 1)])
        try await s.saveOldLayoutSlot(1, bands: [PEQBand(frequency: 80, gain: 6, q: 1)])
        #expect(buds.group == 6 && s.eqPresetCount == 3 && s.writeAccess == .experimental)
        try await s.resetOldLayoutSlot(0)
        #expect(buds.group == 5 && s.customSlots?[1].selection == 5 && s.eqSelection == 5)
    }

    /// The second saved slot plays, but the settings answer names the first preset: `0x0901` decides.
    @Test func oldLayoutSecondSlotIsShownAsPlaying() async throws {
        let (s, buds) = try maxSession()
        try await s.refresh()
        try await s.saveOldLayoutSlot(0, bands: [PEQBand(frequency: 80, gain: 3, q: 1)])
        try await s.saveOldLayoutSlot(1, bands: [PEQBand(frequency: 80, gain: 6, q: 1)])
        #expect(buds.settings[10] == 0x50 && s.settings?.eqPreset == .slEQ)
        #expect(s.eqSelection == 6 && s.eqPreset == nil && s.eqPresetCount == 3)
        try await s.selectOldLayoutSlot(0)
        #expect(s.eqSelection == 5 && s.eqPreset == nil)
        try await s.selectOldLayoutSlot(1)
        #expect(s.eqSelection == 6)
        // Back to the preset the buds claimed all along.
        try await s.setEQPreset(.slEQ)
        #expect(buds.group == 1 && s.eqSelection == 1 && s.eqPreset == .slEQ)
        // To another preset, also with a live curve over the slot.
        try await s.selectOldLayoutSlot(1)
        try await s.setCustomEQ([PEQBand(frequency: 80, gain: 3, q: 1)])
        try await s.setEQPreset(.electricSound)
        #expect(buds.group == 3 && s.eqPreset == .electricSound && s.customEQ == nil)
        // Another device picks the slot, then the preset: the next settings read notices both.
        buds.group = 6
        buds.settings[10] = 0x50
        try await s.readSettings()
        #expect(s.eqSelection == 6 && s.eqPreset == nil)
        buds.group = 1
        try await s.readSettings()
        #expect(s.eqPreset == .slEQ)
    }

    @Test func unverifiedChipStaysReadOnly() async throws {
        let (s, buds) = makeSession(chip: "AB1565")
        buds.settings = hex("0a0100000201020201021000")  // not the Flycc layout (one EQ group)
        try await s.refresh()
        #expect(s.writeAccess == .readOnly)
        #expect(s.settings != nil)  // reading still works
        await #expect(throws: BudsError.unverifiedChip("AB1565")) { try await s.setNoiseControl(.transparency) }
        await #expect(throws: BudsError.unverifiedChip("AB1565")) { try await s.setEQPreset(.hiFi) }
        await #expect(throws: BudsError.unverifiedChip("AB1565")) {
            try await s.setCustomEQ([PEQBand(frequency: 60, gain: 6, q: 1)])
        }
        s.liveEQUnlocked = { true }  // never on a read-only chip
        await #expect(throws: BudsError.unverifiedChip("AB1565")) {
            try await s.setCustomEQ([PEQBand(frequency: 80, gain: 9, q: 0.8)])
        }
        // Nothing but read requests went out.
        #expect(buds.peqFrames.isEmpty)
        #expect(!buds.written.contains { (try? RaceFrame.decode($0))?.payload.first == VendorSub.set })
    }

    @Test func unreadableChipBlocksWrites() async {
        let (s, _) = makeSession(chip: "\u{01}\u{02}")
        await #expect(throws: BudsError.unverifiedChip("unknown")) { try await s.setNoiseControl(.transparency) }
        #expect(s.chipUnknown)
    }
}

@MainActor
@Suite struct OptionTests {
    /// Settings array read live on 2026-12-03 (same bytes as MockBuds).
    let live = DeviceSettings(raw: hex("0a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff"))

    @Test func decodesFurtherSettings() {
        #expect(live.isOn(.wearDetection) == true)    // index 1 = 01
        #expect(live.value(.ancFilter) == 1)          // index 8
        #expect(live.isOn(.gameMode) == false)        // index 11 = 00
        #expect(live.isOn(.windNoise) == true)        // index 16 = 01
        #expect(live.value(.headTracking) == 1)       // index 20 = 01 (off)
        #expect(live.isOn(.conversationAwareness) == true)  // index 33 = 01
    }

    @Test func optionBytesMatchFlyccLayout() {
        #expect(FlyccCommand.set(.wearDetection, value: 1) == hex("055a070000210f01000001"))
        #expect(FlyccCommand.set(.conversationAwareness, value: 1) == hex("055a070000210f21000001"))
    }

    @Test func everyOptionIsApproved() {
        for option in BudsOption.allCases { #expect(OutgoingGuard.isApproved(option)) }
        #expect(!OutgoingGuard.check(FlyccCommand.set(setting: 0x01, value: 2)).allowed)  // value outside the list
        #expect(!OutgoingGuard.check(FlyccCommand.set(setting: 0x30, value: 1)).allowed)  // unknown id
    }

    @Test func setOptionSendsAndVerifies() async throws {
        let buds = MockBuds()
        let s = BudsSession(transport: buds)
        s.keepAliveInterval = .zero
        s.requestTimeout = .milliseconds(300)
        try await s.setOption(.wearDetection, value: 0)
        #expect(buds.written.contains(hex("055a070000210f01000000")))
        #expect(s.settings?.isOn(.wearDetection) == false)
        try await s.setOption(.headTracking, value: 3)
        #expect(s.settings?.value(.headTracking) == 3)
    }
}

@MainActor
@Suite struct DiagnosticsTests {
    @Test func collectsReadOnlyReport() async throws {
        let buds = MockBuds()
        let s = BudsSession(transport: buds)
        s.keepAliveInterval = .zero
        s.requestTimeout = .milliseconds(200)
        let report = await s.collectDiagnostics()
        #expect(report.chip == "AB1571AM_Earbuds")
        #expect(report.firmware == "V310.1.705.59")
        #expect(report.access == "verified")
        #expect(report.settings?.hasPrefix("0a 01") == true || report.settings?.hasPrefix("0A 01") == true)
        #expect(report.nvkeys.count == BudsSession.diagnosticNVKeys.count)
        #expect(report.mmiConfig.values.allSatisfy { $0 == "no answer" })  // mock does not answer 0x2C83
        // Only reads went out: no 0F set, no 0x0E03, nothing else.
        for frame in buds.written {
            #expect(OutgoingGuard.check(frame).allowed)
            let p = try RaceFrame.decode(frame)
            #expect(p.payload.first != VendorSub.set && p.id != RaceID.peqRealtime)
        }
        let json = try report.jsonData()
        #expect(String(decoding: json, as: UTF8.self).contains("flyeq-diagnose-1"))
    }

    @Test func guardAllowsOnlyKnownMMIReads() {
        #expect(OutgoingGuard.check(FlyccCommand.requestMMIConfig(0)).allowed)
        #expect(OutgoingGuard.check(FlyccCommand.requestMMIConfig(12)).allowed)
        #expect(!OutgoingGuard.check(FlyccCommand.requestMMIConfig(5)).allowed)
        // the SET counterpart (0x2C82) stays blocked
        #expect(!OutgoingGuard.check(RaceFrame.encode(type: .command, id: 0x2C82, payload: [0, 0, 1])).allowed)
    }
}
