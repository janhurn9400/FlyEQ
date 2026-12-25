import Foundation
import Testing
@testable import RaceKit

/// Custom EQ slots as Flycc Android saved them on the real buds (shared/fixtures/custom-slots-ab1571.json).
@Suite struct PEQSlotTests {
    static let nvkeys: [UInt16: [UInt8]] = {
        struct F: Decodable { let nvkeys: [String: String] }
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardized
        let f = try! JSONDecoder().decode(F.self, from: Data(contentsOf: root.appending(path: "shared/fixtures/custom-slots-ab1571.json")))
        return Dictionary(uniqueKeysWithValues: f.nvkeys.map { k, v in
            let b = bytes(fromHex: v)!
            return (UInt16(k.dropFirst(2), radix: 16)!, Array(b.dropFirst(2)))  // strip the length prefix
        })
    }()

    static func frame(_ id: UInt16, _ payload: [UInt8]) -> [UInt8] {
        RaceFrame.encode(type: .command, id: id, payload: payload)
    }

    @Test(arguments: [0, 1]) func flyccSlotsRoundTrip(slot: Int) throws {
        let k = PEQSlots.keys(slot)
        let ui = Self.nvkeys[k.ui]!
        let bands = try #require(PEQSlots.decodeUI(ui))
        #expect(PEQSlots.uiData(bands) == ui)
        #expect(PEQSlots.extraData(slot: slot, bandCount: bands.count) == Self.nvkeys[k.extra]!)
        #expect(try PEQSlots.coefficientData(bands) == Self.nvkeys[k.coef]!)
    }

    @Test func emptySlotsDecodeAsEmpty() {
        #expect(PEQSlots.decodeUI(Self.nvkeys[0xEF02]!) == nil)
    }

    @Test func groupList() throws {
        let list = Self.nvkeys[PEQSlots.groupList]!
        let groups = try #require(PEQSlots.parseGroupList(list))
        #expect(groups.count == 7)
        #expect(PEQSlots.selectionIndex(list, slot: 0) == 6)
        #expect(PEQSlots.selectionIndex(list, slot: 1) == 7)
        #expect(PEQSlots.selectionIndex(list, slot: 2) == nil)
        #expect(PEQSlots.groupList(list, adding: 1) == list)
        let added = try #require(PEQSlots.groupList(list, adding: 2))
        #expect(PEQSlots.selectionIndex(added, slot: 2) == 8)
        #expect(added.count == list.count + 6)
        #expect(PEQSlots.parseGroupList(Array(list.dropLast())) == nil)
    }

    @Test func guardAllowsSlotFrames() throws {
        let bands = PEQSlots.flatBands.enumerated().map { PEQBand(frequency: $1.frequency, gain: $0 == 5 ? 4 : 0, q: 2) }
        let k = PEQSlots.keys(3)
        let list = try #require(PEQSlots.groupList(Self.nvkeys[PEQSlots.groupList]!, adding: 3))
        let writes: [[UInt8]] = [
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(k.ui) + PEQSlots.uiData(bands)),
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(k.extra) + PEQSlots.extraData(slot: 3, bandCount: 10)),
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(k.coef) + (try PEQSlots.coefficientData(bands))),
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(PEQSlots.groupList) + list),
        ]
        for w in writes {
            #expect(OutgoingGuard.check(w).allowed)
            #expect(OutgoingGuard.check(Self.frame(RaceID.relay, [5, 6] + w)).allowed)
        }
        #expect(OutgoingGuard.check(Self.frame(RaceID.nvkeyPrepare, [0xB9, 0])).allowed)
        #expect(OutgoingGuard.check(Self.frame(RaceID.peqGroupApply, [0, 0x2F, 0xE4])).allowed)
        #expect(OutgoingGuard.check(Self.frame(RaceID.eqSelect, [0, 0, 9])).allowed)
        #expect(OutgoingGuard.check(Self.frame(RaceID.eqCurrent, [0, 0])).allowed)
        #expect(OutgoingGuard.check(Self.frame(RaceID.relay, [5, 6] + FlyccCommand.requestNVKey(0xEF00))).allowed)
    }

    @Test func guardRefusesEverythingElse() throws {
        let bad: [[UInt8]] = [
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xE430) + Self.nvkeys[0xE430]!),   // "slot 5"
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xE410) + Self.nvkeys[0xE42C]!),   // factory preset
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF203) + [0x41, 0x42]),           // device name
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xEF00) + [1, 0, 0, 0]),          // truncated UI data
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xEF10) + PEQSlots.extraData(slot: 1, bandCount: 10)),
            Self.frame(RaceID.peqGroupApply, [0, 0x30, 0xE4]),
            Self.frame(RaceID.eqSelect, [0, 0, 10]),
            Self.frame(RaceID.nvkeyPrepare, [0, 0]),
            Self.frame(RaceID.relay, [5, 6] + Self.frame(RaceID.eqSelect, [0, 0, 6])),
            Self.frame(RaceID.relay, [5, 6] + Self.frame(RaceID.relay, [5, 6] + Self.frame(RaceID.eqCurrent, [0, 0]))),
            Self.frame(RaceID.relay, [5, 6] + Self.frame(RaceID.vendor, [0x0F, 0x09, 0, 0, 1])),
        ]
        for b in bad { #expect(!OutgoingGuard.check(b).allowed, "\(hexString(b))") }
        // a group list naming an unknown key
        var list = Self.nvkeys[PEQSlots.groupList]!
        list[list.count - 2] = 0x00; list[list.count - 1] = 0xF0
        #expect(!OutgoingGuard.check(Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(PEQSlots.groupList) + list)).allowed)
    }

    /// Old layout (Max V3 TB, approved 2026-12-15): only slot coefficients, the empty marker and a clean group list.
    @Test func guardOldLayout() throws {
        let coef = try OldLayoutSlots.coefficientData([PEQBand(frequency: 80, gain: 9, q: 0.8)], masterGain: -6)
        let list = hex("0400" + "0100000060f2" + "0100000061f2" + "0100000062f2" + "0100000063f2")
        let longer = try #require(OldLayoutSlots.groupList(list, adding: 0))
        #expect(longer.index == 5)
        #expect(OldLayoutSlots.groupList(longer.list, adding: 0) == nil)  // already there
        let allowed: [[UInt8]] = [
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF27C) + coef),
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF27C) + [0]),
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF234) + longer.list),
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF234) + list),
            Self.frame(RaceID.peqGroupApply, [0, 0x7C, 0xF2]),
        ]
        for f in allowed { #expect(OutgoingGuard.check(f).allowed, "\(hexString(f))") }
        var foreign = list
        foreign[foreign.count - 1] = 0xE4  // 0xE463: not an EQ key
        let refused: [[UInt8]] = [
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF27C) + [1, 2, 3]),        // not coefficients
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF280) + coef),             // not a slot
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF260) + coef),             // factory curve
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF234) + foreign),
            Self.frame(RaceID.nvkeyWrite, PEQSlots.le16(0xF233) + hex("0100000034f2")),
            Self.frame(RaceID.peqGroupApply, [0, 0x60, 0xF2]),
        ]
        for f in refused { #expect(!OutgoingGuard.check(f).allowed, "\(hexString(f))") }
    }

    /// Relay partner address in a Targets answer: the second-to-last 2-byte pair, past the `00 00` header the Max
    /// sends (`payload[:2]` would read the header, which is the bug the old `partnerAddress` had on the Max).
    @Test func oldLayoutPartnerFromTargets() {
        #expect(OldLayoutSlots.partner(fromTargets: hex("000005070305")) == [5, 7])
        #expect(OldLayoutSlots.partner(fromTargets: hex("0000020805070305")) == [5, 7])
        #expect(OldLayoutSlots.partner(fromTargets: hex("0000")) == nil)   // only one cup named
        #expect(OldLayoutSlots.partner(fromTargets: []) == nil)
    }

    /// Adding then removing a slot round-trips the group list; removing is refused when it would empty the list.
    @Test func oldLayoutGroupListAddRemove() throws {
        let base = hex("0200" + "0100000060f2" + "0100000061f2")   // two factory curves
        let added = try #require(OldLayoutSlots.groupList(base, adding: 1))
        #expect(added.index == 3 && OldLayoutSlots.selectionIndex(added.list, slot: 1) == 3)
        let removed = try #require(OldLayoutSlots.groupList(added.list, removing: 1))
        #expect(removed == base && OldLayoutSlots.selectionIndex(removed, slot: 1) == nil)
        // removing a slot that is not in the list leaves it unchanged
        #expect(OldLayoutSlots.groupList(base, removing: 2) == base)
        // never empty the list: a list whose only group is slot 0 cannot be reduced
        let onlySlot = hex("0100" + "0100" + "0000" + "7cf2")   // 1 group, 1 entry, path 0, key 0xF27C
        #expect(OldLayoutSlots.groupList(onlySlot, removing: 0) == nil)
    }
}
