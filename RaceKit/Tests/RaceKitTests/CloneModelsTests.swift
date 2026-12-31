import Foundation
import Testing
@testable import RaceKit

/// The community model table, same as the Kotlin one (shared/fixtures/clone-models.json, checked by both test suites).
@Suite struct CloneModelsTests {
    struct Fixture: Decodable {
        struct Model: Decodable {
            let id, name, builder, app: String
            let chips, features: [String]
            let guess: String?
            let shape: String?
            let headphones: Bool?
            let presetNames: [String]?
            let options: [String]?
            let noiseModes: [String]?
            let liveEQ: Bool?
            let firmwareProjects: [Int]?
            let firmwareMajor: Int?
            let deviceProjects: [UInt8]?
            let bluetoothNames: [String]?
        }
        let models: [Model]
    }

    @Test func tableMatchesFixture() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardized
        let f = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/clone-models.json")))
        #expect(f.models.count == CloneModels.all.count)
        for (j, m) in zip(f.models, CloneModels.all) {
            #expect(m.headphones || j.shape == EarbudShape(m).rawValue)
            #expect(j.id == m.id && j.name == m.name && j.builder == m.builder && j.app == m.app)
            #expect(j.chips == m.chips && j.guess == m.guess && (j.headphones ?? false) == m.headphones && j.presetNames == m.presetNames)
            #expect(j.options == m.options?.map { "\($0)" })
            #expect(j.noiseModes == m.noiseModes?.map { "\($0)" } && (j.liveEQ ?? false) == m.liveEQ)
            #expect(j.features == m.features.map(\.rawValue))
            #expect((j.firmwareProjects ?? []) == m.firmwareProjects && (j.deviceProjects ?? []) == m.deviceProjects)
            #expect(j.firmwareMajor == m.firmwareMajor)
            #expect((j.bluetoothNames ?? []) == m.bluetoothNames)
        }
        #expect(Set(CloneModels.all.map(\.id)).count == CloneModels.all.count)
    }

    @Test func candidatesByChipName() {
        let ae = CloneModels.candidates(chipName: "AB1562AE_Earbuds").map(\.id)
        #expect(ae.contains("tb-pro2-v5.2") && ae.contains("hr-pro2-v5.3"))
        #expect(!CloneModels.candidates(chipName: "AB1562AE").contains { $0.id == "tb-pro3-v6" })
        #expect(CloneModels.candidates(chipName: "ab1571am_earbuds").map(\.id) == ["tb-pro3-v7", "tb-pro2-v5.3", "tb-4-v3"])
        #expect(CloneModels.candidates(chipName: "AB1562E_Earbuds").first?.id == "tb-pro2-v5.2")  // Issue #1
        #expect(CloneModels.candidates(chipName: "AB1562E").contains { $0.id == "tb-max-v3" && $0.headphones })  // Issue #5
        #expect(CloneModels.candidates(chipName: nil).isEmpty)
        #expect(CloneModels.candidates(chipName: "AB1585").isEmpty)
        #expect(CloneModels.candidates(guess: "huilian").count == 6)
        #expect(CloneModels.candidates(guess: "xiaobai").map(\.id) == ["jenny-pro3-se"])
        // Issue #6: the Jenny Pro 3 SE shows only its own service besides Device Information.
        #expect(UnknownDevice.gattGuess(services: [
            GATTService(uuid: "0000180a-0000-1000-8000-00805f9b34fb", primary: true, characteristics: []),
            GATTService(uuid: "4715650B-5E9D-4AC2-B898-A4FC0AA5DF78", primary: true, characteristics: []),
        ]) == "xiaobai")
        #expect(UnknownDevice.gattGuess(services: []) == nil)
    }

    @Test func detectFromBuds() {
        // The maintainer's buds (AB1571AM, firmware V310.1.705.59) and dduke2's Max (AB1562E, info 09 81 …, no firmware).
        #expect(CloneModels.detect(chipName: "AB1571AM_Earbuds", firmware: "V310.1.705.59", info: nil)?.id == "tb-pro2-v5.3")
        #expect(CloneModels.detect(chipName: "AB1571AM_Earbuds", firmware: "V310.1.865.10", info: nil)?.id == "tb-pro3-v7")
        let maxInfo: [UInt8] = [0x09, 0x81, 0xAF, 0x63, 0x63, 0x05, 0x00, 0x5C, 0x00, 0x4E, 0x5D, 0x00, 0x00]
        #expect(CloneModels.detect(chipName: "AB1562E", firmware: nil, info: maxInfo)?.id == "tb-max-v3")
        #expect(CloneModels.detect(chipName: "AB1562AE", firmware: "S505_V310.6.505.190", info: nil)?.id == "tb-pro2-v5.2")
        // The Pro 2 V5.2 with AB1562F (S52); project 230 is a Max only with 152 in front, else small earbuds (S230).
        #expect(CloneModels.detect(chipName: "AB1562F", firmware: "V130.6.52.29", info: nil)?.id == "tb-pro2-v5.2")
        #expect(CloneModels.detect(chipName: "AB1561M", firmware: "V152.6.230.5", info: nil)?.id == "tb-max-v3p")
        #expect(CloneModels.detect(chipName: "AB1562F", firmware: "V130.6.230.5", info: nil) == nil)
        // Project of another chip's model, unknown project, nothing to go on: no guess.
        #expect(CloneModels.detect(chipName: "AB1571AM", firmware: "V310.6.505.190", info: nil) == nil)
        #expect(CloneModels.detect(chipName: "AB1571AM", firmware: "V310.1.999.1", info: nil) == nil)
        #expect(CloneModels.detect(chipName: "AB1571AM", firmware: nil, info: [0x09, 0x91]) == nil)
        #expect(CloneModels.detect(chipName: nil, firmware: "V310.1.705.59", info: nil) == nil)
    }

    @Test func detectByBluetoothName() {
        func model(_ name: String?, _ guess: String?) -> String? {
            var d = UnknownDevice(name: name, source: "scan")
            d.guess = guess
            return CloneModels.detect(d)?.id
        }
        // Both spellings from the reports in issue #13, with and without the chip recognised.
        #expect(model("CsPro2 Hyb", "bes") == "bes-pro2-cs" && model("CsPro2 Hybird", nil) == "bes-pro2-cs")
        // Another chip, other BES earbuds, no name: no model.
        #expect(model("CsPro2 Hyb", "huilian") == nil && model("CsMax", "bes") == nil && model(nil, "bes") == nil)
    }

    @Test func reportEntry() throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        #expect(String(decoding: try enc.encode(CloneModels.report(id: "hr-pro2-v5.3")), as: UTF8.self)
                == #"{"builder":"HR","id":"hr-pro2-v5.3","name":"Pro 2 V5.3 HR"}"#)
        #expect(CloneModels.report(id: "not-in-table") == ModelReport(id: "unknown"))
        #expect(CloneModels.report(id: "tb-4-v2").expected == ["eq", "touch"])
    }
}
