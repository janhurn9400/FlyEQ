// Custom EQ slots stored on the buds ("Customize 1–4"), the way Flycc Android 2.0.29 saves them.
// HCI capture 2026-12-05, verified with tools/race_cli.py peq-save on both buds (docs/protocol.md).
// Mirror of tools/peq_slots.py.
//
// Per slot n (0…3), each NVKEY first to the partner bud (relay 0x0D01), then to the agent, every write preceded
// by 0x0A03 <data length>:
//   0xEF00+n  UI data (the bands as the editor shows them)
//   0xEF10+n  extra: 0x65+n, group 6+n, 44100, band count
//   0xE42C+n  coefficients: the 0x0E03 payload without its leading 00, 48 kHz block first
// A slot not yet in the PEQ group list 0xE402 is appended there. Then 0x09FD 00 <key> and 0x0900 00 00 <index>.
// 0xE430 ("slot 5") holds a flat system curve and is never written.

public enum PEQSlots {
    public static let count = 4
    public static let uiBase: UInt16 = 0xEF00
    public static let extraBase: UInt16 = 0xEF10
    public static let coefBase: UInt16 = 0xE42C
    public static let groupList: UInt16 = 0xE402
    /// Rate order Flycc uses for saved slots.
    public static let rates: [Double] = [48000, 44100]
    /// Flycc's starting point for a custom EQ, also what "reset slot" writes: ten bands at 0 dB, Q 2.
    public static let flatBands: [PEQBand] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
        .map { PEQBand(frequency: $0, gain: 0, q: 2) }
    /// Keys a group list may contain: the five factory presets, their path-1 variants and the custom slots.
    static let groupKeys: Set<UInt16> = Set((0..<5).map { 0xE410 + $0 } + [0xE42A, 0xE42B] + (0..<count).map { coefBase + UInt16($0) })

    public static func keys(_ slot: Int) -> (ui: UInt16, extra: UInt16, coef: UInt16) {
        precondition((0..<count).contains(slot))
        let n = UInt16(slot)
        return (uiBase + n, extraBase + n, coefBase + n)
    }

    /// `0xEF00+n`: `01 00 00 00`, ten 18-byte records, one trailing `00`. Unused records: type `00 00 02`, rest 0.
    public static func uiData(_ bands: [PEQBand]) -> [UInt8] {
        var out: [UInt8] = [1, 0, 0, 0]
        for i in 0..<AirohaPEQ.maxBands {
            if i < bands.count {
                let b = bands[i]
                out += [0, 1, 2]
                out += le32(UInt32((b.frequency * 100).rounded()))
                out += le32(UInt32(bitPattern: Int32((b.gain * 100).rounded())))
                out += le32(UInt32(b.frequency / b.q * 100))
                out += le16(UInt16((b.q * 100).rounded()))
                out += [0]
            } else {
                out += [0, 0, 2] + [UInt8](repeating: 0, count: 15)
            }
        }
        return out + [0]
    }

    /// Bands from `0xEF00+n`; nil when the slot is empty or the layout is unknown.
    public static func decodeUI(_ d: [UInt8]) -> [PEQBand]? {
        guard d.count == 185, d[0..<4] == [1, 0, 0, 0] else { return nil }
        var bands: [PEQBand] = []
        for i in 0..<AirohaPEQ.maxBands {
            let r = 4 + 18 * i
            guard d[r..<r + 3] == [0, 1, 2] else { continue }
            let hz = Double(u32(d, r + 3)) / 100
            let gain = Double(Int32(bitPattern: u32(d, r + 7))) / 100
            let q = Double(u16(d, r + 15)) / 100
            bands.append(PEQBand(frequency: hz, gain: gain, q: q))
        }
        return bands
    }

    /// `0xEF10+n`.
    public static func extraData(slot: Int, bandCount: Int) -> [UInt8] {
        le32(UInt32(0x65 + slot)) + le32(UInt32(6 + slot)) + le32(44100) + le32(UInt32(bandCount)) + [0, 0]
    }

    /// `0xE42C+n`: the realtime payload without the leading 00, 48 kHz first.
    /// Flycc always stores master gain 0; FlyEQ stores the level-matching gain it also sends live (the factory
    /// presets carry one too, e.g. SL EQ about -4 dB).
    public static func coefficientData(_ bands: [PEQBand], masterGain: Double = 0) throws(PEQError) -> [UInt8] {
        Array(try AirohaPEQ.realtimePayload(bands, masterGain: masterGain, rates: rates).dropFirst())
    }

    /// Group list: count u16, per group: entry count u16, per entry path u16 + key u16. Nil when malformed.
    public static func parseGroupList(_ d: [UInt8]) -> [[(path: UInt16, key: UInt16)]]? {
        guard d.count >= 2 else { return nil }
        var off = 2
        var groups: [[(UInt16, UInt16)]] = []
        for _ in 0..<Int(u16(d, 0)) {
            guard off + 2 <= d.count else { return nil }
            let n = Int(u16(d, off))
            off += 2
            guard off + 4 * n <= d.count else { return nil }
            groups.append((0..<n).map { (u16(d, off + 4 * $0), u16(d, off + 4 * $0 + 2)) })
            off += 4 * n
        }
        return off == d.count ? groups : nil
    }

    /// The group list with the slot's coefficient key appended (unchanged when it is already there).
    public static func groupList(_ current: [UInt8], adding slot: Int) -> [UInt8]? {
        guard var groups = parseGroupList(current) else { return nil }
        let key = keys(slot).coef
        if groups.contains(where: { $0.contains { $0.key == key } }) { return current }
        groups.append([(0, key)])
        var out = le16(UInt16(groups.count))
        for g in groups {
            out += le16(UInt16(g.count))
            for e in g { out += le16(e.path) + le16(e.key) }
        }
        return out
    }

    /// `0x0900` index (1-based) of the group holding the slot's coefficients, nil when it is not in the list.
    public static func selectionIndex(_ groupList: [UInt8], slot: Int) -> Int? {
        let key = keys(slot).coef
        return parseGroupList(groupList)?.firstIndex { $0.contains { $0.key == key } }.map { $0 + 1 }
    }

    // MARK: - Outgoing guard

    /// Structure check for the slot frames, mirror of check_slot_frame() in tools/race_cli.py. Nil = allowed.
    static func check(id: UInt16, payload d: [UInt8], relayed: Bool = false) -> String? {
        switch id {
        case RaceID.nvkeyPrepare:
            guard d.count == 2, (1...1024).contains(u16(d, 0)) else { return "invalid length" }
            return nil
        case RaceID.eqCurrent:
            return d == [0, 0] ? nil : "invalid"
        case RaceID.eqSelect:
            return !relayed && d.count == 3 && d[0] == 0 && d[1] == 0 && (1...9).contains(d[2]) ? nil : "invalid"
        case RaceID.peqGroupApply:
            guard d.count == 3, d[0] == 0,
                  (0..<count).contains(Int(u16(d, 1)) - Int(coefBase)) || OldLayoutSlots.isCoefKey(u16(d, 1)) else { return "invalid" }
            return nil
        case RaceID.relay:
            guard !relayed, d.count >= 8, let inner = try? RaceFrame.decode(Array(d[2...])),
                  inner.type == .command, inner.bytes == Array(d[2...]) else { return "invalid relay" }
            if inner.id == RaceID.nvkeyRead, inner.payload.count == 4 { return nil }
            guard [RaceID.nvkeyWrite, RaceID.nvkeyPrepare, RaceID.peqGroupApply].contains(inner.id) else {
                return "relay: command not allowed"
            }
            return check(id: inner.id, payload: inner.payload, relayed: true)
        case RaceID.nvkeyWrite:
            guard d.count >= 3 else { return "too short" }
            let key = u16(d, 0), data = Array(d[2...])
            if slotIndex(key, base: uiBase) != nil {
                guard let bands = decodeUI(data), !bands.isEmpty, uiData(bands) == data,
                      (try? AirohaPEQ.validate(bands)) != nil else { return "invalid UI data" }
                return nil
            }
            if let slot = slotIndex(key, base: extraBase) {
                return (1...AirohaPEQ.maxBands).contains { data == extraData(slot: slot, bandCount: $0) } ? nil : "invalid extra data"
            }
            if slotIndex(key, base: coefBase) != nil {
                return OutgoingGuard.checkRealtimePEQ([0] + data)
                    .map { "invalid coefficients: \($0)" }
            }
            if key == groupList {
                guard let groups = parseGroupList(data), (5...9).contains(groups.count),
                      groups.allSatisfy({ $0.allSatisfy { groupKeys.contains($0.key) } }) else { return "invalid group list" }
                return nil
            }
            // Old layout (Max V3 TB): approved 2026-12-15 for the function test's save trial.
            if let verdict = OldLayoutSlots.checkWrite(key: key, data: data) { return verdict }
            // Max V3 TB bass fix: approved 2026-12-26, written before with a local script (docs/protocol.md).
            if key == MusicLimiter.nvkey { return MusicLimiterFix.checkWrite(data) }
            return "NVKEY 0x\(String(key, radix: 16)) not allowed"
        default:
            return "unknown"
        }
    }

    private static func slotIndex(_ key: UInt16, base: UInt16) -> Int? {
        key >= base && Int(key - base) < count ? Int(key - base) : nil
    }

    // MARK: - Bytes

    static func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    static func le32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8(v >> (8 * $0) & 0xFF) } }
    static func u16(_ d: [UInt8], _ i: Int) -> UInt16 { UInt16(d[i]) | UInt16(d[i + 1]) << 8 }
    static func u32(_ d: [UInt8], _ i: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(d[i + $1]) << (8 * $1) } }
}

/// What a custom slot on the buds holds.
public enum CustomSlotContent: Equatable, Sendable {
    /// Not in the group list: nothing was ever saved there.
    case empty
    /// Saved, all bands at 0 dB (also what "reset" writes): shown as free.
    case flat
    case bands([PEQBand])
    /// Saved, but the UI data could not be read (another app's layout); still selectable.
    case unknown

    public var isFree: Bool { self == .empty || self == .flat }
}

public struct CustomSlot: Equatable, Sendable, Identifiable {
    /// 0…3 ("Customize 1–4").
    public let index: Int
    public let content: CustomSlotContent
    /// `0x0900` index, nil when the slot is not in the group list.
    public let selection: Int?
    /// Old layout only: the coefficients as stored. They cannot be turned back into bands, but they recognise the EQ
    /// they were computed from.
    public var coef: [UInt8]? = nil
    public var id: Int { index }
}
