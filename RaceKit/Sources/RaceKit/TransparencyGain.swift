import Foundation

// Transparency (passthrough) level: Airoha's ANC runtime gain, `0x0E06` sub `0F`, read back with `0x0901` module 7.
// Traced in the AB1571AM firmware and verified with the CLI on 2026-12-16 (docs/protocol.md, "Approved write
// commands"): -1200 … +1200 all answered and read back, audible from -1200 to about +600, saturating above. The
// command itself only changes RAM; the buds store the value in NVKEY 0xE1E0 when they power off, so the level
// survives a restart by design. Android mirror: `TransparencyGain.kt`; fixtures: shared/fixtures/transparency-gain.json.

public enum TransparencyGain {
    /// `0x0E06` RACE_ANC; only sub `0F` (runtime gain) is ever sent.
    public static let ancID: UInt16 = 0x0E06
    static let sub: UInt8 = 0x0F
    /// Payload byte 4: without 1 or 2 the firmware only answers. 2 was the value tested on the buds.
    static let target: UInt8 = 2
    /// `0x0901` module 7 (GET_PASSTHRU_GAIN).
    static let readModule: [UInt8] = [0x07, 0x00]

    /// Allowed levels in 0.01 dB: −6 … +6 dB in 1 dB steps (the CLI tested −12 … +12 dB; above +6 nothing changes).
    public static let range = -600...600
    public static let step = 100
    /// Where the slider snaps: standard, clearer, clearest.
    public static let detents = [0, 300, 600]

    /// Chips whose firmware was traced for this command. Other AB157x builds may differ, so they get no slider.
    public static func isSupported(chip: ChipInfo?) -> Bool {
        chip?.name.uppercased().hasPrefix("AB1571") == true
    }

    public static func isAllowed(_ centi: Int) -> Bool { range.contains(centi) && centi % step == 0 }

    /// `05 5A 07 00 06 0E 00 0F <gain s16 LE> 02`.
    public static func setFrame(_ centi: Int) -> [UInt8] {
        let g = UInt16(bitPattern: Int16(clamping: centi))
        return RaceFrame.encode(type: .command, id: ancID, payload: [0, sub, UInt8(g & 0xFF), UInt8(g >> 8), target])
    }

    /// `05 5A 04 00 01 09 07 00`.
    public static func readFrame() -> [UInt8] {
        RaceFrame.encode(type: .command, id: RaceID.eqCurrent, payload: readModule)
    }

    /// Answer to `readFrame()`: `07 00 <status> <gain s16 LE>`, status 0 = OK.
    public static func parseRead(_ d: [UInt8]) -> Int? {
        guard d.count >= 5, Array(d[0..<2]) == readModule, d[2] == 0 else { return nil }
        return Int(Int16(bitPattern: UInt16(d[3]) | UInt16(d[4]) << 8))
    }

    /// Answer to `setFrame`: `<status> 0F <gain s16 LE> <target> …`, status 0 = OK. Returns the echoed gain.
    public static func parseSetAnswer(_ d: [UInt8]) -> Int? {
        guard d.count >= 4, d[0] == 0, d[1] == sub else { return nil }
        return Int(Int16(bitPattern: UInt16(d[2]) | UInt16(d[3]) << 8))
    }

    /// Guard check for `0x0E06` payloads. Nil = allowed.
    static func check(_ d: [UInt8]) -> String? {
        guard d.count == 5, d[0] == 0, d[1] == sub, d[4] == target else { return "only the runtime gain with target 2" }
        let g = Int(Int16(bitPattern: UInt16(d[2]) | UInt16(d[3]) << 8))
        return isAllowed(g) ? nil : "gain \(g) outside \(range) in steps of \(step)"
    }

    /// Short label for a level, e.g. "+3 dB", "0 dB".
    public static func label(_ centi: Int) -> String {
        let db = centi / 100
        return db > 0 ? "+\(db) dB" : "\(db) dB"
    }
}
