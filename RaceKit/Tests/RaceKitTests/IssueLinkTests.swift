import Foundation
import Testing
@testable import RaceKit

/// Prefilled GitHub issue for the report on earbuds without RACE (same steps as android/race IssueLinkTest).
@Suite struct IssueLinkTests {
    static func query(_ link: IssueLink) -> [String: String] {
        let items = URLComponents(url: link.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    static func jsonBlock(_ body: String) -> String {
        let start = body.range(of: "```json\n")!.upperBound
        let end = body.range(of: "\n```", range: start..<body.endIndex)!.lowerBound
        return String(body[start..<end])
    }

    @Test func smallReportGoesInWhole() throws {
        let report = UnknownDevicesTests.sample
        let link = IssueLink.unknownEarbuds(report)
        #expect(!link.shortened)
        #expect(link.url.absoluteString.hasPrefix("https://github.com/janhurn9400/FlyEQ/issues/new?title="))
        #expect(link.url.absoluteString.count <= IssueLink.maxLength)
        let q = Self.query(link)
        #expect(q["title"] == "Unknown earbuds: Pro 2, AliExpress")
        #expect(q["body"] == link.body)
        #expect(link.body.contains("**Platform:** Test"))
        // The block is the report itself.
        let decoded = try JSONDecoder.isoDates.decode(Diagnostics.self, from: Data(Self.jsonBlock(link.body).utf8))
        #expect(decoded.unknownDevices == report.unknownDevices)
    }

    @Test func bigReportIsShortenedBelowTheLimit() throws {
        let chars = (0..<12).map { GATTCharacteristic(uuid: UnknownDevice.normalizedUUID(String(format: "2A%02X", $0)), properties: ["read", "notify"]) }
        let services = (0..<8).map { GATTService(uuid: UnknownDevice.normalizedUUID(String(format: "FE%02X", $0)), primary: true, characteristics: chars) }
        let devices = (0..<12).map { UnknownDevice(name: "Device \($0)", source: "connected", connected: true, services: services) }
        let report = Diagnostics(unknownDevices: UnknownDevicesReport(methods: ["connected"], devices: devices),
                                 created: Date(timeIntervalSince1970: 0), platform: "Test")
        let link = IssueLink.unknownEarbuds(report)
        #expect(link.shortened)
        #expect(link.url.absoluteString.count <= IssueLink.maxLength)
        #expect(link.body.contains("attach the saved file `FlyEQ-Diagnostics-no-RACE-"))
        #expect(Self.query(link)["body"] == link.body)
        // Still valid JSON with the devices that fit.
        let decoded = try JSONDecoder.isoDates.decode(Diagnostics.self, from: Data(Self.jsonBlock(link.body).utf8))
        #expect(decoded.unknownDevices?.devices.first?.name == "Device 0")
        #expect(decoded.unknownDevices?.devices.first?.services?.first?.characteristics.isEmpty == true)
    }

    /// All unread wishes in one issue: once each, on one line, nothing that breaks out of the code block.
    @Test func unreadWishesInOneIssue() {
        let link = IssueLink.unreadWishes(["mach es\nflauschiger", "```@someone", "Mach es flauschiger", " "], app: "1.0 (1), Test")
        #expect(link.title == "Describe your sound: 2 wishes not understood")
        #expect(link.body == "**App:** FlyEQ 1.0 (1), Test\n\nWishes \"Describe your sound\" did not understand:\n\n```text\nmach es flauschiger\n'''@someone\n```\n")
        #expect(!link.shortened)
        #expect(Self.query(link)["body"] == link.body)
        let many = IssueLink.unreadWishes((0..<60).map { "\($0) " + String(repeating: "schön ", count: 30) }, app: "1.0 (1), Test")
        #expect(many.shortened)
        #expect(many.url.absoluteString.count <= IssueLink.maxLength)
        #expect(many.body.contains("\n0 schön") && many.body.contains("older did not fit"))
    }

    @Test func encodesLikeAndroid() {
        #expect(IssueLink.encode("a b&c/ä?#=\n`") == "a%20b%26c%2F%C3%A4%3F%23%3D%0A%60")
    }

    /// The issue body carries the per-device summary and, with two pairs connected, the match-by-name warning (#13).
    @Test func bodyCarriesTheMultiDeviceSummary() {
        let report = Diagnostics(unknownDevices: ReportGateTests.multiDeviceReport(),
                                 created: Date(timeIntervalSince1970: 0), platform: "Test")
        let link = IssueLink.unknownEarbuds(report)
        #expect(link.body.contains("**Devices read:**"))
        #expect(link.body.contains("- AirPods Pro — Bluetrum (XiaoBai), confirmed by read"))
        #expect(link.body.contains("- CsPro2 Hybird — no read answer"))
        #expect(link.body.contains("[!IMPORTANT]"))
        #expect(link.url.absoluteString.count <= IssueLink.maxLength)
        #expect(Self.query(link)["body"] == link.body)
    }
}
