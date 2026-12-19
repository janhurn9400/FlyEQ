import Foundation
import Testing
@testable import RaceKit

/// The same cases as android/race (shared/fixtures/device-profiles.json).
struct DeviceProfileFixtureTests {
    nonisolated(unsafe) static let fixture: [String: Any] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/device-profiles.json").standardized
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }()

    static let profiles: [(DeviceProfile, String?)] = (fixture["profiles"] as! [[String: Any]]).map { p in
        (DeviceProfile(name: p["name"] as! String, nameIsAuto: false, linkIDs: p["linkIDs"] as! [String],
                       bluetoothName: p["bluetoothName"] as? String, chip: p["chip"] as? String), p["model"] as? String)
    }

    static func expected(_ c: [String: Any], in list: [DeviceProfile]) -> ProfileMatch {
        let id = (c["profile"] as? String).flatMap { name in list.first { $0.name == name }?.id }
        return switch c["match"] as! String {
        case "known": .known(id!)
        case "adopt": .adopt(id ?? list[0].id)
        case "ask": .ask(id!)
        default: .new
        }
    }

    @Test func find() {
        let list = Self.profiles.map(\.0)
        for c in Self.fixture["find"] as! [[String: Any]] {
            let match = ProfileMatch.find(linkID: c["linkID"] as! String, name: c["name"] as! String,
                                          chip: c["chip"] as? String, in: list)
            #expect(match == Self.expected(c, in: list), "\(c["case"]!)")
        }
    }

    @Test func candidates() {
        let list = Self.profiles.map(\.0)
        var models: [UUID: String] = [:]
        for (p, m) in Self.profiles { if let m { models[p.id] = m } }
        for c in Self.fixture["candidates"] as! [[String: Any]] {
            let found = ProfileMatch.candidates(name: c["name"] as! String, chip: c["chip"] as? String,
                                                model: c["model"] as? String, in: list, models: models)
            #expect(found.map(\.name) == c["expect"] as! [String], "\(c["case"]!)")
        }
    }

    @Test func unclaimed() {
        for c in Self.fixture["unclaimed"] as! [[String: Any]] {
            let old = DeviceProfile(name: "My Earbuds", chip: c["chip"] as? String)
            let match = ProfileMatch.find(linkID: c["linkID"] as! String, name: c["name"] as! String,
                                          chip: c["earbudsChip"] as? String, in: [old])
            #expect(match == Self.expected(c, in: [old]), "\(c["case"]!)")
        }
    }
}
