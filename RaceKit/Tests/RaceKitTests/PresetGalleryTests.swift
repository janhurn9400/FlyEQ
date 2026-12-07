import Foundation
import Testing
@testable import RaceKit

/// The preset gallery, same vectors as the Kotlin tests (shared/fixtures/gallery.json), plus the real gallery.
struct PresetGalleryTests {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardized

    static func fixture() throws -> [String: Any] {
        let data = try Data(contentsOf: root.appending(path: "shared/fixtures/gallery.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static func data(_ object: Any?) throws -> Data {
        try JSONSerialization.data(withJSONObject: try #require(object))
    }

    @Test func keepsOnlyValidEntriesNewestFirst() throws {
        let f = try Self.fixture()
        let g = try PresetGallery(data: Self.data(f["index"]))
        #expect(g.entries.map(\.id) == f["expectIDs"] as? [String])
        #expect(g.entries.filter(\.official).map(\.id) == f["expectOfficial"] as? [String])
        for (id, text) in try #require(f["expectDescriptions"] as? [String: String]) {
            #expect(g.entries.first { $0.id == id }?.description == text, "\(id)")
        }
        #expect(g.entries.first { $0.id == "new-one" }?.github == "some-one")
        let clamped = try #require(g.entries.first { $0.id == "clamped" })
        #expect(clamped.preset.curve == .basic(f["expectClampedTone"] as! [Int]))
        let search = try #require(f["search"] as? [String: Any])
        #expect(g.search(search["query"] as! String).map(\.id) == search["ids"] as? [String])
        #expect(g.search("  ").count == g.entries.count)
    }

    @Test func rejectsOtherFilesAndNewerVersions() throws {
        let f = try Self.fixture()
        #expect(throws: PresetError.unsupportedVersion(2)) { try PresetGallery(data: Self.data(f["newerVersion"])) }
        #expect(throws: PresetError.notAPreset) { try PresetGallery(data: Data("[]".utf8)) }
        #expect(throws: PresetError.notAPreset) { try PresetGallery(data: Data("{\"format\":\"flyeq-preset\"}".utf8)) }
    }

    @Test func theRealGalleryIsValid() throws {
        let data = try Data(contentsOf: Self.root.appending(path: "gallery/index.json"))
        let raw = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let g = try PresetGallery(data: data)
        #expect(!g.entries.isEmpty)
        #expect(g.entries.count == (raw["presets"] as? [Any])?.count, "every entry of gallery/index.json must be valid")
    }

    @Test func submissionCarriesThePresetAsFileAndLink() throws {
        let p = SharedPreset(name: "Warm Vocals", author: "u/example", base: 2, curve: .basic([2, 1, -1]))
        #expect(throws: PresetError.invalid("description")) { try IssueLink.gallerySubmission(p, description: " \n ") }
        let issue = try IssueLink.gallerySubmission(p, description: "Warm\nvocals for folk")
        #expect(issue.body.contains("**Description:** Warm vocals for folk"))
        #expect(issue.title == "Gallery: Warm Vocals")
        #expect(issue.body.contains("\"tone\""))
        #expect(issue.body.contains(try p.link().absoluteString))
        #expect(issue.url.absoluteString.hasPrefix(IssueLink.newIssue.absoluteString + "?title=Gallery"))
        // The JSON block parses back into the same preset (what tools/gallery_add.py reads).
        let block = try #require(issue.body.components(separatedBy: "```json\n").last?.components(separatedBy: "\n```").first)
        #expect(try SharedPreset(fileData: Data(block.utf8)) == p.validated())
    }
}
