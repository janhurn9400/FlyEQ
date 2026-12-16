#if DEBUG
import Foundation
import RaceKit

/// Debug-only stand-in for the earbuds, so the UI can be checked without hardware
/// (Simulator, screenshots). Start the app with the launch argument `-demo`.
/// Answers like the real buds did on 2026-12-03; sends nothing over Bluetooth.
@MainActor
final class DemoBuds: RaceTransport {
    var onReady: (() -> Void)?
    var onData: (([UInt8]) -> Void)?
    var onDisconnect: (() -> Void)?
    let isReady = true

    private var transparencyGain: [UInt8] = [0, 0]
    private var settings: [UInt8] = bytes(fromHex: "0a0100000201020201025400010101010164642001000100000000ffffff01ffff0100ffff00ff")!

    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    /// `-demoForeign`: buds that do not speak the Flycc channel (`0x2100`) and have no real-time PEQ, like an
    /// AB1562 per the Airoha SDK. Only NVKEY and MMI reads are answered.
    private static let foreign = ProcessInfo.processInfo.arguments.contains("-demoForeign")
    /// `-demoNoChip`: the chip name NVKEY is not answered.
    private static let noChip = ProcessInfo.processInfo.arguments.contains("-demoNoChip")

    func write(_ frame: [UInt8]) throws(TransportError) {
        let verdict = OutgoingGuard.check(frame)
        guard verdict.allowed else { throw .blocked(verdict.reason) }
        guard let p = try? RaceFrame.decode(frame) else { return }
        // `-demoSilent`: connected, but the buds answer nothing (as when another device holds them).
        if ProcessInfo.processInfo.arguments.contains("-demoSilent") { return }
        if p.id == RaceID.nvkeyRead, p.payload.count == 4 {
            let key = UInt16(p.payload[0]) | UInt16(p.payload[1]) << 8
            if key == ChipInfo.nameKey, Self.noChip { return }
            if Self.foreign, (0xE400...0xE4FF).contains(key) { reply([0, 0], id: RaceID.nvkeyRead); return }
            let value = key == ChipInfo.nameKey ? Array(Self.chipName.utf8)
                : key == ChipInfo.firmwareKey ? Array("V310.1.705.59".utf8)
                : Self.nvkeys[key].flatMap { bytes(fromHex: $0) } ?? [0]
            reply([UInt8(value.count & 0xFF), UInt8(value.count >> 8)] + value, id: RaceID.nvkeyRead)
            return
        }
        if p.id == RaceID.mmiConfigGet, p.payload.count == 2 {
            reply([0x00] + p.payload + [0x01], id: RaceID.mmiConfigGet)  // status OK, module, value 1
            return
        }
        if Self.foreign { return }
        // Real answers of AB1571AM (shared/fixtures/sdk-queries.json): build info, and the audio link while music plays.
        if p.id == RaceID.buildInfo {
            reply(bytes(fromHex: "006162313537785f65766b000000000000496f545f53444b5f666f725f42545f417564696f5f56332e31302e302e63343373705f5946595f310000000000000000323032362f30362f31352031353a30353a333920474d54202b30383a3030000000000000000000000000000000000000") ?? [], id: RaceID.buildInfo)
            return
        }
        if p.id == RaceID.audioLink {
            reply(bytes(fromHex: "0000e022020002ffff00e80300") ?? [], id: RaceID.audioLink)
            return
        }
        if p.id == RaceID.peqRealtime {
            reply([0x00], id: RaceID.peqRealtime)
            return
        }
        // Transparency level (TransparencyGain): echo the set like the real buds, answer the read with the value.
        if p.id == TransparencyGain.ancID, p.payload.count == 5 {
            transparencyGain = Array(p.payload[2...3])
            reply([0x00, 0x0F] + transparencyGain + [p.payload[4], 0x02], id: TransparencyGain.ancID)
            return
        }
        if p.id == RaceID.eqCurrent, p.payload == [0x07, 0x00] {
            reply([0x07, 0x00, 0x00] + transparencyGain, id: RaceID.eqCurrent)
            return
        }
        switch p.payload.first {
        case VendorSub.info:
            // right 100 %, left 95 % charging, case 62 %, lid open
            reply([0x09, 0x91, 0xAD, 0x63, 0x63, 0x21, 0x78, 0x1B, 0x00, 0x64, 0xDF, 0x3E, 0x85])
        case VendorSub.settings:
            reply(settings)
        case VendorSub.set:
            let (id, value) = (p.payload[1], p.payload[4])
            if id == SettingID.noiseControl { settings[DeviceSettings.noiseControlIndex] = value }
            if id == SettingID.eqPreset { settings[DeviceSettings.eqPresetIndex] = 0x50 + value }
            if BudsOption(rawValue: id) != nil, Int(id) < settings.count { settings[Int(id)] = value }
            reply([0x0F, id, 0x01, 0x00, 0x00])
        default:
            break
        }
    }

    /// Chip name like the real buds report it; `-demoChip AB1565` simulates unverified buds (read-only mode).
    private static let chipName: String = {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-demoChip"), i + 1 < args.count { return args[i + 1] }
        return "AB1571AM_Earbuds"
    }()

    /// Factory tuning as read from the real buds on 2026-12-04 (shared/fixtures/stock-presets-ab1571.json).
    private static let nvkeys: [UInt16: String] = [
        0xE410: "02000000010067000a00906b0022b72b00adc21a004138430099894e005cff7f00ff20a300ff4143007ba996003a775d00fbff7f00ffa9ff00be303d00d19cff00d68159003dff7f00ff99e00034ba5c004595de0058e46a005cff7f00ff958000a7d67e0008768000e0137f0018ff7f00ff258800d0e67000d47b850026427600fbff7f00ff2291007f366f00859e8f007c7b7200b9ff7f00ff1b820053327c002be78100299a7c00abff7f00ff4482008c917b000cfd8200641f7a0036ff7f00ffaaa7003b5f6c0095a3ac0092105f00497b0200d1020067000a00906b0022e41f00c3021400eb4432003d104900f2ff7f00ff9ba00059fa4600fcaf94000dd95f00c4ff7f00ffa0f3000f9d3d001dc9f10064c85900e9ff7f00ff8dd500aad65d0037ebd200a4986b00d2ff7f00ff8980007eee7e00246d800038267f0047ff7f00ff7a8700870e7200e7018500b6057700ddff7f00ff368f00347070000cc88d00a07b73005eff7f00ffec81003a807c0023bc81002de07c005fff7f00ff1582002aeb7b00c6bf820090967a00dcff7f00ffb2a200de9d6d0049a3a700410961003685020034",
        0xE411: "02000000010067000a00906b0022b7ae0042543f00f67a900060776a00d4ff7f00ffa8a400edf85800d6219e00367b6800e1ff7f00ffd08000dd5f7e009aa6800004b47e00cfff7f00ff258800d0e67000d47b850026427600fbff7f00ffa7ff0039b74200869eff009f96550000ff7f00ff61380019392d00a4044000b2b2440034ff7f00ff4a980011ed630040db94009e776b00d5ff7f00ff1dcf00671a4b00c7f9cb00b5255800e7ff7f00ff1b820053327c002be78100299a7c00abff7f00ff4482008c917b000cfd8200641f7a003673020054020067000a00906b0022b8ac007526420042d78e00c7086c00c1ff7f00fffca0008f6c5b0095a69a00290f6a005aff7f00ffbf8000f2817e003c9880008fcf7e0098ff7f00ff7a8700870e7200e7018500b6057700ddff7f00ff44f300201d4300be0af2007ce355008eff7f00ff6b2900a2ae2500899e2f00e47b3e0091ff7f00ffd1950025dd6500068d9200b4ed6c0092ff7f00fff9c6009e484d00ca79c3001ce4590022ff7f00ffec81003a807c0023bc81002de07c005fff7f00ff1582002aeb7b00c6bf820090967a00dc6d0200d7",
        0xE412: "0200000001005d000900906b0022a79500fe2369006cd18000645e7e008fff7f00ffbe310074d6180090a94400f3f852002fff7f00ff459f00995d4b006d7a900060776a00d4ff7f00ffacff00685a3700239bff00301e5d00ebff7f00ffa8a400edf85800d6219e00367b6800e1ff7f00ff258800d0e67000d47b850026427600fbff7f00ff4a980011ed630040db94009e776b00d5ff7f00ff1dcf00671a4b00c7f9cb00b5255800e7ff7f00ff1b820053327c002be78100299a7c00ab4e03005f02005d000900ea660079289a0008c8640054c080006d807e0047ff7f00ff28240068a110009f773300b4de4d00d1ff7f00ffe59c00beb74e00c4d78e00c7086c00c1ff7f00ff01f40039cc3700498df10059605d00eeff7f00fffca0008f6c5b0095a69a00290f6a005aff7f00ff7a8700870e7200e7018500b6057700ddff7f00ffd1950025dd6500068d9200b4ed6c0092ff7f00fff9c6009e484d00ca79c3001ce4590022ff7f00ffec81003a807c0023bc81002de07c005f7b0300ce",
        0xE413: "02000000010049000700906b00221f950062326a0038a6800004b47e00cfff7f00fff88600d5f1720073a68400779a770089ff7f00ffc3840020157800daf983003cac790046ff7f00ffa6970032556500655d95005a5a6a00b8ff7f00ff0a82003c007c00bfb1820049b27a008aff7f00ff658d00f5b667004512950075c85b00b8ff7f00ff0fa400eb386d00838fb4003fa742005be002008f020049000700906b00221195002a4e6a007c9880008fcf7e0098ff7f00ff66860069f37300b2408400314378008aff7f00ff538400ceb578002d9983003a2c7a0064ff7f00ff359500012f670007089300d8e26b00ffff7f00ffdf8100a1527c00ad798200911e7b00b5ff7f00ff508c00a1806900fa639300614a5e0079ff7f00ff8c9f0098706e0083ecaf0082f5450087ea020083",
        0xE414: "02000000010017000200906b002234b6003b745700ae0eb30050564b0098ff7f00ff7f8100e91a7d007b858400490f77001c12040030020017000200906b002224b20017b758001d2fae005c404e0049ff7f00ff60810011567d001729840057c377000e1c04005a",
    ]

    private func reply(_ payload: [UInt8], id: UInt16 = RaceID.vendor) {
        let frame = RaceFrame.encode(type: .response, id: id, payload: payload)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            self?.onData?(frame)
        }
    }
}
#endif
