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
        android.probe = ["C0 03 Modell": "C0 03 05 33 37 37 48 33", "C0 05 Firmware": "keine Antwort"]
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
        #expect(Self.sample.fileName.hasPrefix("FlyEQ-Diagnose-ohne-RACE-"))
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
