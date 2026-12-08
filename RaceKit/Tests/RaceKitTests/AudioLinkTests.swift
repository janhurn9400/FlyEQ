import Foundation
import Testing
@testable import RaceKit

/// Codec and build queries, same vectors as the Kotlin tests (shared/fixtures/sdk-queries.json, real AB1571AM answers).
struct AudioLinkTests {
    static func fixture() throws -> [String: Any] {
        let url = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/fixtures/sdk-queries.json").standardized
        return try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    static func bytes(_ hex: String) -> [UInt8] {
        stride(from: 0, to: hex.count, by: 2).map { i in
            let s = hex.index(hex.startIndex, offsetBy: i)
            return UInt8(hex[s..<hex.index(s, offsetBy: 2)], radix: 16)!
        }
    }

    @Test func requestsAndGuard() throws {
        let r = try #require(try Self.fixture()["requests"] as? [String: String])
        #expect(FlyccCommand.requestAudioLink() == Self.bytes(r["audioLink"]!))
        #expect(FlyccCommand.requestBuildInfo() == Self.bytes(r["buildInfo"]!))
        #expect(OutgoingGuard.check(FlyccCommand.requestAudioLink()).allowed)
        #expect(OutgoingGuard.check(FlyccCommand.requestBuildInfo()).allowed)
        // Only without payload.
        #expect(!OutgoingGuard.check(RaceFrame.encode(type: .command, id: RaceID.audioLink, payload: [0])).allowed)
        #expect(!OutgoingGuard.check(RaceFrame.encode(type: .command, id: RaceID.buildInfo, payload: [0])).allowed)
    }

    @Test func audioLink() throws {
        for c in try #require(try Self.fixture()["audioLink"] as? [[String: Any]]) {
            let link = AudioLink(payload: Self.bytes(c["payload"] as! String))
            guard let e = c["expect"] as? [String: Any] else {
                #expect(link == nil, "\(c["name"]!)")
                continue
            }
            let l = try #require(link, "\(c["name"]!)")
            #expect(l.codec.name == e["codec"] as? String)
            #expect(l.bitRate == e["bitRate"] as? Int)
            #expect(l.latency == e["latency"] as? Int)
            #expect(l.summary == e["summary"] as? String)
        }
    }

    @Test func buildInfo() throws {
        for c in try #require(try Self.fixture()["buildInfo"] as? [[String: Any]]) {
            let info = BuildInfo(payload: Self.bytes(c["payload"] as! String))
            guard let e = c["expect"] as? [String: Any] else {
                #expect(info == nil, "\(c["name"]!)")
                continue
            }
            let b = try #require(info, "\(c["name"]!)")
            #expect(b.board == e["board"] as? String)
            #expect(b.sdk == e["sdk"] as? String)
            #expect(b.buildTime == e["buildTime"] as? String)
            #expect(b.summary == e["summary"] as? String)
        }
    }
}
