import Foundation
import Testing
@testable import RaceKit

/// Shared test vectors (shared/fixtures/), same file the Python CLI and the web prototype use.
struct Fixture: Decodable {
    struct Frame: Decodable { let time: String; let dir: String; let hex: String; let type: String; let id: String; let payload: String }
    struct SetSetting: Decodable { let time: String; let setting: UInt8; let settingName: String; let value: UInt8; let hex: String }
    struct Status: Decodable {
        struct Expect: Decodable {
            let rightPercent: Int, leftPercent: Int, rightCharging: Bool, leftCharging: Bool, caseRaw: UInt8, lidOpen: Bool
        }
        let time: String; let hex: String; let expect: Expect
    }
    struct ReadRequest: Decodable { let command: String; let hex: String }

    let frames: [Frame]
    let setSetting: [SetSetting]
    let statusPush: [Status]
    let readRequests: [ReadRequest]

    static let shared: Fixture = {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appending(path: "shared/fixtures/flycc-ios-2026-12-03.json")
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }()
}

func hex(_ s: String) -> [UInt8] { bytes(fromHex: s)! }

@Suite struct FramingTests {
    @Test func decodesAndReencodesEveryCapturedFrame() throws {
        for f in Fixture.shared.frames {
            let raw = hex(f.hex)
            let p = try RaceFrame.decode(raw)
            #expect(p.payload == hex(f.payload), "\(f.time)")
            #expect(String(format: "0x%04X", p.id) == f.id)
            #expect(p.type.shortName == f.type)
            #expect(p.bytes == raw)
        }
    }

    @Test func reassemblesSplitAndPackedFrames() {
        let a = hex(Fixture.shared.frames[1].hex), b = hex(Fixture.shared.frames[3].hex)
        let all = a + b
        var s = RaceStream()
        let items = s.feed(Array(all[..<5])) + s.feed(Array(all[5..<(a.count + 3)])) + s.feed(Array(all[(a.count + 3)...]))
        #expect(items.count == 2)
        #expect(items.allSatisfy { if case .packet = $0 { true } else { false } })
    }

    @Test func flushesIncompleteFrameOnNewHeader() {
        var s = RaceStream()
        let a = RaceFrame.encode(type: .response, id: 0x2100, payload: Array(repeating: 0, count: 30))
        let items = s.feed(Array(a[..<10])) + s.feed(RaceFrame.encode(type: .response, id: 0x2100, payload: [0x0D, 0x04, 0x00]))
        guard items.count == 2, case .incomplete = items[0], case .packet = items[1] else {
            Issue.record("unexpected items \(items)")
            return
        }
    }

    @Test func rejectsGarbage() {
        #expect(throws: RaceFrameError.notRace) { try RaceFrame.decode([1, 2, 3]) }
        #expect(throws: RaceFrameError.lengthMismatch(header: 3, actual: 4)) {
            try RaceFrame.decode(FlyccCommand.requestSettings() + [0])
        }
    }
}

@Suite struct FlyccTests {
    @Test func readRequestsMatchFlycc() {
        let r = Fixture.shared.readRequests
        #expect(FlyccCommand.requestInfo() == hex(r[0].hex))
        #expect(FlyccCommand.requestSettings() == hex(r[1].hex))
        #expect(FlyccCommand.requestNVKey(0x1002) == hex(r[2].hex))
    }

    @Test func setCommandsMatchFlycc() {
        for c in Fixture.shared.setSetting {
            #expect(FlyccCommand.set(setting: c.setting, value: c.value) == hex(c.hex), "\(c.time) \(c.settingName)")
            if c.setting == SettingID.noiseControl {
                #expect(FlyccCommand.set(NoiseControl(rawValue: c.value)!) == hex(c.hex))
            }
            if c.setting == SettingID.eqPreset {
                #expect(FlyccCommand.set(EQPreset(rawValue: c.value)!) == hex(c.hex))
            }
        }
    }

    @Test func decodesBatteryPush() throws {
        for s in Fixture.shared.statusPush {
            guard case .battery(let b) = FlyccMessage(try RaceFrame.decode(hex(s.hex))) else {
                Issue.record("no battery in \(s.hex)")
                continue
            }
            #expect(b.left.percent == s.expect.leftPercent)
            #expect(b.right.percent == s.expect.rightPercent)
            #expect(b.left.charging == s.expect.leftCharging)
            #expect(b.caseLevel == Level(byte: s.expect.caseRaw))
            #expect(b.lidOpen == s.expect.lidOpen)
        }
    }

    @Test func decodesLiveSettings() throws {
        // live 2026-12-03 21:56: ANC, Traffic, Ultra Bass
        let live = "055b290000210a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff"
        guard case .settings(let s) = FlyccMessage(try RaceFrame.decode(hex(live))) else {
            Issue.record("no settings")
            return
        }
        #expect(s.noiseControl == .anc)
        #expect(s.ancFilter == .traffic)
        #expect(s.eqPreset == .ultraBass)

        let pureVoice = DeviceSettings(raw: s.raw.enumerated().map { $0.offset == 10 ? 0x51 : $0.element })
        #expect(pureVoice.eqPreset == .pureVoice)
        let diff = s.diff(to: pureVoice)
        #expect(diff.count == 1 && diff[0].index == 10 && diff[0].before == 0x54 && diff[0].after == 0x51)
    }

    @Test func decodesAcksPushesAndInfo() throws {
        #expect(FlyccMessage(try RaceFrame.decode(hex("055b070000210f0901 0000"))) == .setAck(setting: 9, ok: true))
        #expect(FlyccMessage(try RaceFrame.decode(hex("055b050000210d0801"))) == .noiseControlChanged(.off))
        #expect(FlyccMessage(try RaceFrame.decode(hex("055b050000210d0400"))) == .statusEvent(4))
        let info = try RaceFrame.decode(hex("055b0f0000210991ad63632178 1b0064644b85"))
        guard case .info(let d) = FlyccMessage(info), let b = FlyccMessage.battery(fromInfo: d) else {
            Issue.record("no info battery")
            return
        }
        #expect(b.left.percent == 100 && b.right.percent == 100 && b.caseLevel.percent == 75 && b.lidOpen)
    }

    @Test func firmwareVersionFromNVKey() throws {
        let f = Fixture.shared.frames.first { $0.dir == "RX" && $0.payload.hasPrefix("0d00563331") }!
        guard case .nvkeyValue(let v) = FlyccMessage(try RaceFrame.decode(hex(f.hex))) else {
            Issue.record("no nvkey")
            return
        }
        #expect(String(decoding: v, as: UTF8.self) == "V310.1.705.59")
    }
}

@Suite struct GuardTests {
    @Test func allowsReadRequests() {
        for r in Fixture.shared.readRequests { #expect(OutgoingGuard.check(hex(r.hex)).allowed, "\(r.command)") }
    }

    @Test func allowsOnlyApprovedWrites() {
        for c in Fixture.shared.setSetting {
            let expected = OutgoingGuard.approvedSettings[c.setting] != nil
            #expect(OutgoingGuard.check(hex(c.hex)).allowed == expected, "\(c.time) \(c.settingName)")
        }
        for n in NoiseControl.allCases { #expect(OutgoingGuard.check(FlyccCommand.set(n)).allowed) }
        for p in EQPreset.allCases { #expect(OutgoingGuard.check(FlyccCommand.set(p)).allowed) }
    }

    @Test func blocksEverythingElse() {
        #expect(!OutgoingGuard.check(FlyccCommand.set(setting: 0x09, value: 5)).allowed)
        #expect(!OutgoingGuard.check(FlyccCommand.set(setting: 0x0A, value: 5)).allowed)
        #expect(!OutgoingGuard.check(FlyccCommand.set(setting: 0x01, value: 2)).allowed)  // wear detection: bad value
        #expect(!OutgoingGuard.check(FlyccCommand.set(setting: 0x30, value: 1)).allowed)  // unknown id
        #expect(!OutgoingGuard.check(RaceFrame.encode(type: .command, id: 0x0A01, payload: [0x03, 0xF2, 0x41])).allowed)
        #expect(!OutgoingGuard.check(RaceFrame.encode(type: .command, id: 0x2100, payload: [0x0F, 0x09, 0, 0, 2, 0])).allowed)
        #expect(!OutgoingGuard.check(RaceFrame.encode(type: .response, id: 0x2100, payload: [0x0A])).allowed)
        #expect(!OutgoingGuard.check([1, 2, 3]).allowed)
    }
}

/// `shared/fixtures/status-pushes.json`: status pushes of several chips, as received.
@Suite struct StatusPushTests {
    struct File: Decodable {
        struct Push: Decodable {
            struct Expect: Decodable { let noise: UInt8?; let status: UInt8?; let battery: [Int]? }
            let source: String; let hex: String; let expect: Expect
        }
        let pushes: [Push]
    }

    @Test func decodesEveryPush() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/status-pushes.json")))
        for p in file.pushes {
            let msg = FlyccMessage(try RaceFrame.decode(hex(p.hex)))
            if let n = p.expect.noise {
                #expect(msg == .noiseControlChanged(NoiseControl(rawValue: n)!), "\(p.source)")
            } else if let s = p.expect.status {
                #expect(msg == .statusEvent(s), "\(p.source)")
            } else if let b = p.expect.battery {
                guard case .battery(let battery) = msg else { Issue.record("no battery: \(p.source)"); continue }
                #expect([battery.right.percent, battery.left.percent, battery.caseLevel.percent] == Array(b.prefix(3)), "\(p.source)")
            }
        }
    }
}

/// The Max V3 TB (AB1562E) settings answer from a tester's report: shorter, 3 EQ groups.
@Suite struct ShortLayoutTests {
    let max = DeviceSettings(raw: hex("0A 01 00 00 02 01 02 02 01 01 30 00 01 01 01 01 01 4B 4B 00 01 00 01 01 00 02 00 05 FF FF 01".replacingOccurrences(of: " ", with: "")))

    @Test func maxCountsAsFlyccWithoutCustomEQ() {
        #expect(max.looksLikeFlycc && !max.hasFullFlyccLayout)
        #expect(max.eqPresetCount == 3 && max.eqPreset == .slEQ && max.noiseControl == .off)
        #expect(max.value(.conversationAwareness) == nil)
        let ab1571 = DeviceSettings(raw: hex("0A 01 00 00 02 01 02 02 01 03 52 00 01 01 01 01 01 64 64 20 01 00 01 00 00 00 00 FF FF FF 01 FF FF 02 00 FF FF 00 FF".replacingOccurrences(of: " ", with: "")))
        #expect(ab1571.hasFullFlyccLayout && ab1571.eqPresetCount == 5)
    }
}
