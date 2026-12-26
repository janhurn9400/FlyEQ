// Custom EQ slots on the old PEQ layout (AB1562 / AB155x, e.g. the Max V3 TB), as the Airoha SDK saves them
// (AirReps156X libpeq: MgrPeqData, PeqStageSaveCoef, PeqStageUpdatePeqSubset; docs/protocol.md → Max V3 TB).
// Mirror of android/race OldLayoutSlots.kt.
//
// Slot i (0…3): coefficients 0xF27C + i (the 0x0E03 payload without its leading 00, same block layout as the factory
// keys 0xF260 + n). The slot is appended to the group list 0xF234 (the A2DP subset 0xF233 points to), then
// 0x09FD 00 <key> and 0x0900 00 00 <index>. Approved by the maintainer 2026-12-15 for the function test's save trial
// on the Max V3 TB, and 2026-12-26 for "Save to earbuds" (both cups, verified on the headphones).

public enum OldLayoutSlots {
    public static let count = 4
    public static let coefBase: UInt16 = 0xF27C
    public static let groupList: UInt16 = 0xF234
    /// What an unused slot reads as on the Max V3 TB (one zero byte); the trial writes it back when it undoes itself.
    public static let empty: [UInt8] = [0]
    /// Keys a group list may contain: the factory curves 0xF260…0xF265 and the custom slots.
    static let groupKeys: Set<UInt16> = Set((0..<6).map { 0xF260 + $0 } + (0..<count).map { coefBase + UInt16($0) })

    public static func coefKey(_ slot: Int) -> UInt16 {
        precondition((0..<count).contains(slot))
        return coefBase + UInt16(slot)
    }

    /// 1-based `0x0900` index of the group holding this slot's coefficients, nil when it is not in the list.
    public static func selectionIndex(_ groupList: [UInt8], slot: Int) -> Int? {
        let key = coefKey(slot)
        return PEQSlots.parseGroupList(groupList)?.firstIndex { $0.contains { $0.key == key } }.map { $0 + 1 }
    }

    static func isCoefKey(_ key: UInt16) -> Bool { key >= coefBase && Int(key - coefBase) < count }

    /// Partner (secondary cup) address in a `0x0D00` Targets answer. The Max's answer is a list of 2-byte link
    /// addresses led by a `00 00` header, e.g. `00 00 [..] 05 07 03 05`; the relay destination is the second-to-last
    /// pair, not the first (which is the header). Nil when the answer names only one cup.
    public static func partner(fromTargets payload: [UInt8]) -> [UInt8]? {
        guard payload.count >= 4 else { return nil }
        let partner = Array(payload[(payload.count - 4)..<(payload.count - 2)])
        return partner == [0, 0] ? nil : partner
    }

    /// The group list with the slot's group removed (freeing it), nil when the list is malformed or that would empty it.
    public static func groupList(_ current: [UInt8], removing slot: Int) -> [UInt8]? {
        guard var groups = PEQSlots.parseGroupList(current) else { return nil }
        let key = coefKey(slot)
        groups.removeAll { $0.contains { $0.key == key } }
        guard !groups.isEmpty else { return nil }
        var out = PEQSlots.le16(UInt16(groups.count))
        for g in groups {
            out += PEQSlots.le16(UInt16(g.count))
            for e in g { out += PEQSlots.le16(e.path) + PEQSlots.le16(e.key) }
        }
        return out
    }

    /// The slot's coefficients: the live `0x0E03` payload without its leading 00, in the rate order the Max accepts
    /// live and keeps in its factory keys.
    public static func coefficientData(_ bands: [PEQBand], masterGain: Double = 0) throws(PEQError) -> [UInt8] {
        Array(try AirohaPEQ.realtimePayload(bands, masterGain: masterGain).dropFirst())
    }

    /// The group list with the slot appended as a group of its own (path 0), and the slot's 1-based `0x0900` index.
    /// Nil when the list is malformed or already holds the slot.
    public static func groupList(_ current: [UInt8], adding slot: Int) -> (list: [UInt8], index: Int)? {
        guard var groups = PEQSlots.parseGroupList(current) else { return nil }
        let key = coefKey(slot)
        guard !groups.contains(where: { $0.contains { $0.key == key } }) else { return nil }
        groups.append([(0, key)])
        var out = PEQSlots.le16(UInt16(groups.count))
        for g in groups {
            out += PEQSlots.le16(UInt16(g.count))
            for e in g { out += PEQSlots.le16(e.path) + PEQSlots.le16(e.key) }
        }
        return (out, groups.count)
    }

    // MARK: - Outgoing guard

    /// Structure check for a `0x0A01` write: nil = not an old-layout key, `.some(nil)` = allowed, `.some(reason)` =
    /// refused.
    static func checkWrite(key: UInt16, data: [UInt8]) -> String?? {
        if isCoefKey(key) {
            if data == empty { return .some(nil) }
            return .some(OutgoingGuard.checkRealtimePEQ([0] + data).map { "invalid coefficients: \($0)" })
        }
        if key == groupList {
            guard let groups = PEQSlots.parseGroupList(data), (1...8).contains(groups.count),
                  groups.allSatisfy({ $0.count == 1 && $0[0].path == 0 && groupKeys.contains($0[0].key) }) else {
                return .some("invalid group list")
            }
            return .some(nil)
        }
        return nil
    }
}
