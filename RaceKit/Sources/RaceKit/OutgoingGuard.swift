// Safety gate for everything RaceKit sends (CLAUDE.md "Harte Regeln").
// Mirror of check_outgoing() in tools/race_cli.py. A write gets in here only
// after it was tested with the CLI and approved by the user, and it is listed
// in docs/protocol.md under "Freigegebene Schreib-Befehle".

public enum OutgoingGuard {
    /// Writes: setting id → allowed values.
    public static let approvedSettings: [UInt8: Set<UInt8>] = [
        SettingID.noiseControl: [1, 2, 3, 4],  // approved + verified 2026-12-03
        SettingID.eqPreset: [0, 1, 2, 3, 4],    // approved + verified 2026-12-03
        // Approved by the user 2026-12-04 without a prior CLI test (commands from Flycc capture / sonabud).
        // The session reads the settings back after every write.
        SettingID.wearDetection: [0, 1],
        SettingID.ancFilter: [1, 2, 3],
        SettingID.gameMode: [0, 1],
        SettingID.windNoise: [0, 1],
        SettingID.headTracking: [1, 2, 3],
        SettingID.conversationAwareness: [1, 2],
        // Flycc Android capture, approved + verified with the CLI 2026-12-05 (tools/test_new_settings.sh).
        BudsOption.pressSensitivityLeft.rawValue: Set(BudsOption.pressSensitivityRange),
        BudsOption.pressSensitivityRight.rawValue: Set(BudsOption.pressSensitivityRange),
        BudsOption.pressTiming.rawValue: Set(BudsOption.pressTiming.choices.map(\.value)),
        BudsOption.windSensitivity.rawValue: [0, 1, 2],
        BudsOption.endCall.rawValue: [0, 1],
    ]

    /// Whether every value of a further setting may be written (the UI enables its control only then).
    public static func isApproved(_ option: BudsOption) -> Bool {
        guard let allowed = approvedSettings[option.rawValue] else { return false }
        return Set(option.choices.map(\.value)).isSubset(of: allowed)
    }

    /// Read only: `0x2C83` modules from the Airoha SDK (touch, auto power off, in-ear, share mode).
    static let mmiReadModules: Set<UInt16> = [0, 1, 2, 12]

    public struct Verdict: Equatable, Sendable {
        public let allowed: Bool
        public let reason: String
    }

    public static func check(_ frame: [UInt8]) -> Verdict {
        guard let p = try? RaceFrame.decode(frame) else {
            return Verdict(allowed: false, reason: "kein gültiger RACE-Frame: \(hexString(frame))")
        }
        guard p.type == .command else { return Verdict(allowed: false, reason: "nur CMD (0x5A) erlaubt") }
        let d = p.payload

        if p.id == RaceID.peqRealtime {
            // approved + verified 2026-12-03 (audible, both buds, frequency/sign checked with test tones)
            if let why = checkRealtimePEQ(d) { return Verdict(allowed: false, reason: "Custom EQ ungültig: \(why)") }
            return Verdict(allowed: true, reason: "Custom EQ live (freigegeben)")
        }
        if [RaceID.nvkeyWrite, RaceID.nvkeyPrepare, RaceID.relay, RaceID.peqGroupApply, RaceID.eqSelect,
            RaceID.eqCurrent].contains(p.id) {
            // custom EQ slots: approved + verified with the CLI 2026-12-05 (overwrite slot 1, create free slot 3)
            if let why = PEQSlots.check(id: p.id, payload: d) { return Verdict(allowed: false, reason: "EQ-Platz: \(why)") }
            return Verdict(allowed: true, reason: "EQ-Platz (freigegeben)")
        }
        if p.id == RaceID.targets, d.isEmpty { return Verdict(allowed: true, reason: "Ziele lesen") }
        if p.id == RaceID.nvkeyRead, d.count == 4 { return Verdict(allowed: true, reason: "NVKEY lesen") }
        if p.id == RaceID.mmiConfigGet, d.count == 2, mmiReadModules.contains(UInt16(d[0]) | UInt16(d[1]) << 8) {
            return Verdict(allowed: true, reason: "MMI-Konfiguration lesen")
        }
        if p.id == RaceID.vendor, let sub = d.first {
            if sub == VendorSub.settings, d.count == 1 { return Verdict(allowed: true, reason: "Einstellungen lesen") }
            if sub == VendorSub.info, d.count == 7 { return Verdict(allowed: true, reason: "Geräteinfo lesen") }
            if sub == VendorSub.set, d.count == 5, d[2] == 0, d[3] == 0,
               let allowed = approvedSettings[d[1]], allowed.contains(d[4]) {
                return Verdict(allowed: true, reason: "Setting 0x\(String(d[1], radix: 16)) setzen (freigegeben)")
            }
        }
        return Verdict(allowed: false, reason: "nicht freigegeben: \(hexString(frame))")
    }

    /// Structure check for `0x0E03` payloads, mirror of check_peq_realtime() in tools/race_cli.py.
    /// Returns the reason it is refused, or nil.
    static func checkRealtimePEQ(_ payload: [UInt8]) -> String? {
        guard let blocks = AirohaPEQ.parseRealtimePayload(payload) else { return "Aufbau" }
        let allowedRates = Set(AirohaPEQ.realtimeRates.compactMap { AirohaPEQ.rateIDs[$0] })
        guard (1...allowedRates.count).contains(blocks.count) else { return "\(blocks.count) Blöcke" }
        let rates = blocks.map(\.rateID)
        guard Set(rates).count == rates.count, Set(rates).isSubset(of: allowedRates) else { return "Raten \(rates)" }
        for b in blocks {
            let n = Int(b.shorts.first ?? 0)
            guard (1...AirohaPEQ.maxBands).contains(n), b.shorts.count == 3 + 10 * n else { return "Bandzahl \(n)" }
        }
        return nil
    }
}
