import Foundation
import Testing
@testable import RaceKit

/// The report for earbuds without RACE: same JSON as android/race (shared/fixtures/diagnose-unknown-devices.json).
@Suite struct UnknownDevicesTests {
    static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "shared/fixtures/diagnose-unknown-devices.json")

    /// The report the fixture describes.
    static var sample: Diagnostics {
        var android = UnknownDevice(
            name: "Pro 2 Clone", source: "bonded", connected: true, race: false, deviceClass: "0x240404", type: "dual",
            uuids: ["0000110b-0000-1000-8000-00805f9b34fb", "0000111e-0000-1000-8000-00805f9b34fb",
                    "00001101-0000-1000-8000-00805f9b34fb", "74ec2172-0bad-4d01-8f77-997b2be0722a"])
        android.guess = "huilian"
        android.probe = ["C0 03 Model": "C0 03 05 33 37 37 48 33", "C0 05 Firmware": "no answer"]
        let apple = UnknownDevice(
            name: "Pro 2 Clone", source: "connected", connected: true, race: false,
            services: [
                GATTService(uuid: UnknownDevice.normalizedUUID("180A"), primary: true, characteristics: [
                    GATTCharacteristic(uuid: UnknownDevice.normalizedUUID("2A29"), properties: GATTCharacteristic.propertyNames(0x02)),
                ]),
                GATTService(uuid: UnknownDevice.normalizedUUID("AE00"), primary: true, characteristics: [
                    GATTCharacteristic(uuid: UnknownDevice.normalizedUUID("AE01"), properties: GATTCharacteristic.propertyNames(0x14)),
                ]),
            ],
            deviceInfo: ["manufacturer": "Huilian", "pnpId": "01 5D 00 01 00 01 00"])
        let report = UnknownDevicesReport(methods: ["bonded", "connected"], devices: [android, apple],
                                          earbuds: "Pro 2, AliExpress")
        return Diagnostics(unknownDevices: report, created: Date(timeIntervalSince1970: 1_796_464_800), platform: "Test")
    }

    static func object(_ data: Data) throws -> NSDictionary {
        let dict = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return dict.filter { $0.key != "_comment" } as NSDictionary
    }

    @Test func encodesLikeTheSharedFixture() throws {
        let expected = try Self.object(Data(contentsOf: Self.fixtureURL))
        let actual = try Self.object(Self.sample.jsonData())
        #expect(actual == expected)
    }

    @Test func decodesTheFixture() throws {
        let decoded = try JSONDecoder.isoDates.decode(Diagnostics.self, from: Data(contentsOf: Self.fixtureURL))
        #expect(decoded.unknownDevices == Self.sample.unknownDevices)
        #expect(decoded.access == Diagnostics.noRaceAccess)
        #expect(decoded.chip == nil)
    }

    @Test func raceReportsStayUnchanged() throws {
        // A normal report has neither field, so older readers see the same JSON as before.
        let report = Diagnostics(created: Date(timeIntervalSince1970: 0), chip: "AB1571AM", firmware: "1.0", access: "verified")
        let dict = try Self.object(report.jsonData())
        #expect(dict["unknownDevices"] == nil)
        #expect(dict["platform"] == nil)
        #expect(dict["format"] as? String == "flyeq-diagnose-1")
    }

    @Test func fileNameSaysNoRace() {
        #expect(Self.sample.fileName.hasPrefix("FlyEQ-Diagnostics-no-RACE-"))
    }

    @Test func normalizesUUIDs() {
        #expect(UnknownDevice.normalizedUUID("180A") == "0000180a-0000-1000-8000-00805f9b34fb")
        #expect(UnknownDevice.normalizedUUID("0000FE2C") == "0000fe2c-0000-1000-8000-00805f9b34fb")
        #expect(UnknownDevice.normalizedUUID("5052494D-2DAB-0341-6972-6F6861424C45") == "5052494d-2dab-0341-6972-6f6861424c45")
        #expect(UnknownDevice.raceUUIDs.contains("00000000-0000-0000-0099-aabbccddeeff"))
    }

    @Test func recognisesStarFunService() {
        let starFun = GATTService(uuid: "FFF00000-E8A5-BFE5-AE89-E7BB85E8819A", primary: true, characteristics: [])
        let generic = GATTService(uuid: "0000fff0-0000-1000-8000-00805f9b34fb", primary: true, characteristics: [])
        #expect(UnknownDevice.gattGuess(services: [generic, starFun]) == "huilian")
        #expect(UnknownDevice.gattGuess(services: [generic]) == nil)
        #expect(UnknownDevice.gattGuess(services: nil, uuids: [UnknownDevice.starFunService]) == "huilian")
        #expect(UnknownDevice.gattGuess(services: nil) == nil)
        // Huilian earbuds advertise as "StarFun BLE" (AirReps Studio #60); a known service wins over the name.
        #expect(UnknownDevice.gattGuess(services: [generic], name: "StarFun BLE") == "huilian")
        #expect(UnknownDevice.gattGuess(services: [generic], name: "Earbuds") == nil)
    }

    @Test func namesPropertyBits() {
        #expect(GATTCharacteristic.propertyNames(0x1A) == ["read", "write", "notify"])
        #expect(GATTCharacteristic.propertyNames(0x0C) == ["writeWithoutResponse", "write"])
        #expect(GATTCharacteristic.propertyNames(0) == [])
    }
}

extension JSONDecoder {
    static let isoDates: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

/// Reports about headphones FlyEQ can't support open no issue (issues #3, #4, #7, #8).
@Suite struct ReportGateTests {
    /// SOUNDPEATS H3 from issue #3: Qualcomm services, no RACE.
    static let soundpeats = UnknownDevice(
        name: "SOUNDPEATS H3", source: "bonded", connected: true, race: false, type: "dual",
        uuids: ["00001101-0000-1000-8000-00805f9b34fb", "0000eb04-d102-11e1-9b23-00025b00a5a5"])
    /// TRACER XtremeBeat Lite from issue #7: only the audio profiles.
    static let tracer = UnknownDevice(
        name: "TRACER XtremeBeat Lite", source: "bonded", connected: true, race: false, type: "classic",
        uuids: ["0000110b-0000-1000-8000-00805f9b34fb", "0000110e-0000-1000-8000-00805f9b34fb"])
    static let raceBuds = UnknownDevice(name: "Between 3ANC", source: "bonded", connected: false, race: true,
                                        uuids: ["00000000-0000-0000-0099-aabbccddeeff"])

    @Test func qualcommIsRecognised() {
        #expect(UnknownDevice.gattGuess(services: nil, uuids: Self.soundpeats.uuids) == "qualcomm")
        #expect(UnknownDevice.gattGuess(services: [GATTService(
            uuid: "00001100-D102-11E1-9B23-00025B00A5A5", primary: true, characteristics: [])]) == "qualcomm")
        #expect(UnknownDevice.gattGuess(services: nil, uuids: Self.tracer.uuids) == nil)
    }

    @Test func gate() {
        var qualcomm = Self.soundpeats
        qualcomm.guess = "qualcomm"
        typealias R = UnknownDevicesReport
        // A Qualcomm chip blocks whatever the user answers; a paired RACE device doesn't count.
        #expect(R.gate(devices: [qualcomm, Self.raceBuds], clone: .yes, reported: []) == .otherChip("qualcomm"))
        // Not only Qualcomm among the connected devices: the user decides.
        #expect(R.gate(devices: [qualcomm, Self.tracer], clone: nil, reported: []) == .open)
        #expect(R.gate(devices: [Self.tracer], clone: .no, reported: []) == .notAClone)
        #expect(R.gate(devices: [Self.tracer], clone: .unsure, reported: []) == .open)
        #expect(R.reportKeys([Self.tracer, Self.raceBuds]) == ["tracer xtremebeat lite"])
        #expect(R.gate(devices: [Self.tracer], clone: .yes, reported: ["tracer xtremebeat lite"]) == .alreadyReported)
        // No name, no key: never counted as reported.
        let unnamed = UnknownDevice(name: nil, source: "connected", connected: true)
        #expect(R.gate(devices: [unnamed], clone: .yes, reported: []) == .open)
        // Not connected devices count when nothing is connected.
        var away = Self.tracer
        away.connected = false
        #expect(R.reportKeys([away]) == ["tracer xtremebeat lite"])
    }

    /// The issue #13 shape: two pairs connected to one Mac. "AirPods Pro" answered the Bluetrum reads, the target
    /// "CsPro2 Hybird" (BES2600) answered nothing. The summary must keep each answer tied to its own device.
    static func multiDeviceReport() -> UnknownDevicesReport {
        var answered = UnknownDevice(name: "AirPods Pro", source: "classic", connected: true)
        answered.guess = "xiaobai"
        answered.probe = ["EQ?# EQ": "45 51 31 2A 06 00 0C", "ANC? Noise control": "41 4E 43 2A",
                          "C0 03 Model": "no answer"]
        var silent = UnknownDevice(name: "CsPro2 Hybird", source: "classic", connected: true)
        silent.probe = ["EQ?# EQ": "no answer", "C0 59 ANC mode": "no answer"]
        return UnknownDevicesReport(methods: ["connected", "classic"], devices: [answered, silent])
    }

    @Test func focusSummaryTiesAnswerToTheRightDevice() {
        let r = Self.multiDeviceReport()
        let s = r.focusSummaries()
        #expect(s.count == 2)
        let airpods = s.first { $0.name == "AirPods Pro" }
        let cspro2 = s.first { $0.name == "CsPro2 Hybird" }
        #expect(airpods?.answered == true)
        #expect(airpods?.confirmedByRead == true)
        #expect(airpods?.chip == "xiaobai")
        #expect(cspro2?.answered == false)
        #expect(cspro2?.confirmedByRead == false)
        #expect(r.focusSpansMultipleDevices)
    }

    @Test func singleDeviceDoesNotWarn() {
        var one = UnknownDevice(name: "CsPro2 Hyb", source: "classic", connected: true)
        one.guess = "bes"
        let r = UnknownDevicesReport(methods: ["connected"], devices: [one])
        #expect(!r.focusSpansMultipleDevices)
        let s = r.focusSummaries().first
        #expect(s?.guessedFromScanOnly == true)  // BLE fingerprint only, no read answered
        #expect(s?.confirmedByRead == false)
    }

    @Test func isHexReplyDistinguishesAnswers() {
        #expect(UnknownDevicesReport.isHexReply("45 51 31 2A"))
        #expect(!UnknownDevicesReport.isHexReply("no answer"))
        #expect(!UnknownDevicesReport.isHexReply("could not connect: timeout"))
        #expect(!UnknownDevicesReport.isHexReply(""))
    }

    @Test func deviceSummaryMarkdownWarnsOnMultiplePairs() {
        let md = Self.multiDeviceReport().deviceSummaryMarkdown()
        #expect(md.contains("**Devices read:**"))
        #expect(md.contains("- AirPods Pro — Bluetrum (XiaoBai), confirmed by read"))
        #expect(md.contains("- CsPro2 Hybird — no read answer"))
        #expect(md.contains("[!IMPORTANT]"))
        #expect(md.contains("Match each result to its earbuds by name"))
        // A single pair gets the list but no warning.
        var one = UnknownDevice(name: "Pro 3 SE", source: "classic", connected: true)
        one.guess = "xiaobai"
        one.probe = ["EQ?# EQ": "45 51 31 2A 06 00 0C"]
        let single = UnknownDevicesReport(methods: ["connected"], devices: [one]).deviceSummaryMarkdown()
        #expect(single.contains("- Pro 3 SE — Bluetrum (XiaoBai), confirmed by read"))
        #expect(!single.contains("[!IMPORTANT]"))
    }
}
