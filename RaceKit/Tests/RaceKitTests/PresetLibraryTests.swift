import Foundation
import Testing
@testable import RaceKit

@Suite struct PresetLibraryTests {
    static let library = PresetLibrary(presets: [
        SharedPreset(name: "Bass", base: 0, curve: .basic([4, 0, -1])),
        SharedPreset(name: "Grafik", author: "Jan", base: nil, curve: .graphic([3, 2, 1, 0, 0, 0, 1, 2, 3, 4]), theme: 3),
        SharedPreset(name: "Frei ü", base: 2, curve: .parametric([PEQBand(frequency: 120, gain: 3.5, q: 1.4),
                                                                  PEQBand(frequency: 8000, gain: -2, q: 0.7)])),
    ])

    @Test func linkRoundTrip() throws {
        let url = try Self.library.link()
        #expect(PresetLibrary.isLibraryLink(url))
        #expect(try PresetLibrary(link: url) == Self.library)
        #expect(Self.library.qrLink() != nil)
        // A preset import must not take it for a single preset.
        #expect(throws: PresetError.self) { try SharedPreset(link: url) }
    }

    @Test func fileRoundTrip() throws {
        let data = try Self.library.fileData()
        #expect(try PresetLibrary(fileData: data) == Self.library)
        #expect(throws: PresetError.self) { try SharedPreset(fileData: data) }
        #expect(throws: PresetError.self) { try PresetLibrary(fileData: try Self.library.presets[0].fileData()) }
    }

    @Test func rejectsDamagedData() throws {
        var b = try Self.library.binary()
        b[5] ^= 0x40
        #expect(throws: PresetError.self) { try PresetLibrary(binary: b) }
        #expect(throws: PresetError.self) { try PresetLibrary(binary: Array(try Self.library.binary().dropLast(3))) }
        #expect(throws: PresetError.self) { try PresetLibrary(presets: []).binary() }
        let tooMany = PresetLibrary(presets: Array(repeating: Self.library.presets[0], count: PresetLibrary.maxCount + 1))
        #expect(throws: PresetError.self) { try tooMany.fileData() }
    }

    @Test func manyEQsFallBackToTheFile() {
        let many = PresetLibrary(presets: (0..<30).map { i in
            SharedPreset(name: "Parametrischer EQ \(i)", base: 0,
                         curve: .parametric((0..<10).map { PEQBand(frequency: 30 * pow(2, Double($0)), gain: 1, q: 1) }))
        })
        #expect(many.qrLink() == nil)
        #expect((try? many.fileData()) != nil)
    }
}
