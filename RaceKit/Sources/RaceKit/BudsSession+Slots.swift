// Custom EQ slots on the buds (PEQSlots.swift): read, save, select. Every write goes to the partner bud first (relay
// 0x0D01), then to the agent, and is read back from both. Approved + verified with the CLI 2026-12-05.

extension BudsSession {
    /// Reads the four custom slots (group list + UI data, agent only) and the current EQ selection.
    @discardableResult
    public func readSlots() async throws -> [CustomSlot] {
        let list = try await readNVKey(PEQSlots.groupList)
        guard PEQSlots.parseGroupList(list) != nil else { throw BudsError.rejected }
        var slots: [CustomSlot] = []
        for i in 0..<PEQSlots.count {
            let selection = PEQSlots.selectionIndex(list, slot: i)
            var content = CustomSlotContent.empty
            if selection != nil {
                let ui = try await readNVKey(PEQSlots.keys(i).ui)
                if let bands = PEQSlots.decodeUI(ui), !bands.isEmpty {
                    content = bands.allSatisfy { $0.gain == 0 } ? .flat : .bands(bands)
                } else {
                    content = .unknown
                }
            }
            slots.append(CustomSlot(index: i, content: content, selection: selection))
        }
        customSlots = slots
        return slots
    }

    /// Saves bands to a slot like Flycc's "Save" (overwrites it), activates it and verifies on both buds.
    /// With `select: false` the previous selection is restored afterwards (used for resetting a slot).
    public func saveSlot(_ slot: Int, bands: [PEQBand], masterGain: Double = 0, select: Bool = true) async throws {
        try await checkWritable()
        try checkSlotsWritable()
        guard (0..<PEQSlots.count).contains(slot) else { throw BudsError.rejected }
        try AirohaPEQ.validate(bands)
        let keys = PEQSlots.keys(slot)
        let coef = try await Task.detached(priority: .userInitiated) { try PEQSlots.coefficientData(bands, masterGain: masterGain) }.value
        var data: [(UInt16, [UInt8])] = [
            (keys.ui, PEQSlots.uiData(bands)),
            (keys.extra, PEQSlots.extraData(slot: slot, bandCount: bands.count)),
            (keys.coef, coef),
        ]
        let previous = try await readEQSelection()
        let partner = try await partnerAddress()
        let list = try await readNVKey(PEQSlots.groupList)
        guard let newList = PEQSlots.groupList(list, adding: slot),
              let index = PEQSlots.selectionIndex(newList, slot: slot) else { throw BudsError.rejected }
        if newList != list {
            if let partner, try await readNVKey(PEQSlots.groupList, via: partner) != list {
                throw BudsError.verificationFailed("EQ list differs between the buds")
            }
            data.append((PEQSlots.groupList, newList))
        }
        for (key, value) in data { try await writeNVKey(key, value, partner: partner) }
        for (key, value) in data {
            guard try await readNVKey(key) == value else {
                throw BudsError.verificationFailed(String(format: "NVKEY 0x%04X not applied", key))
            }
            if let partner, try await readNVKey(key, via: partner) != value {
                throw BudsError.verificationFailed(String(format: "NVKEY 0x%04X not applied on the second bud", key))
            }
        }
        try await applySlot(slot, partner: partner)
        try await selectEQ(index)
        if !select, let previous, previous != index { try await selectEQ(previous) }
        customEQ = nil
        try await readSlots()
    }

    /// Writes the flat curve: the slot shows as free afterwards.
    public func resetSlot(_ slot: Int) async throws {
        try await saveSlot(slot, bands: PEQSlots.flatBands, select: false)
    }

    /// Activates a saved slot (`0x0900`, read back with `0x0901`).
    public func selectSlot(_ slot: Int) async throws {
        try await checkWritable()
        try checkSlotsWritable()
        guard let index = customSlots?.first(where: { $0.index == slot })?.selection else { throw BudsError.rejected }
        try await selectEQ(index)
        customEQ = nil
    }

    // MARK: - Factory groups (function test, chips without verified slots)

    /// Which `0x0900` group plays now (`0x0901`, read only). Used by the function test on the Max V3 TB to learn how
    /// its groups are numbered before slots are ever written there.
    public func readEQGroup() async throws -> Int? {
        try await readEQSelection()
    }

    /// Switches to one of the factory groups the settings announce (`0x0900`, read back with `0x0901`). Only
    /// 1…`eqPresetCount`, so nothing but an existing factory curve can be picked; custom slots stay with `selectSlot`.
    /// Approved by the maintainer 2026-12-15 for the function test on the Max V3 TB.
    public func selectFactoryGroup(_ index: Int) async throws {
        try await checkWritable()
        let count = eqPresetCount ?? 0
        guard index >= 1, index <= count else { throw BudsError.rejected }
        try await selectEQ(index)
        customEQ = nil
    }

    // MARK: - Save trial on the old layout (function test, Max V3 TB)

    /// What the save trial changed, so it can be undone.
    public struct OldLayoutTrial: Sendable, Equatable {
        public let groupList: [UInt8]
        public let coef: [UInt8]
        public let previousGroup: Int?
        public let group: Int
    }

    /// Function test on the Max V3 TB, first half: checks and backs up (reads only). Only when `0xF233` points to
    /// `0xF234`, slot 1 is empty and not in the list yet. Keep the result to undo the trial even if saving fails.
    public func prepareOldLayoutTrial() async throws -> OldLayoutTrial {
        try await checkWritable()
        guard chip?.isVerified != true, settings?.hasFullFlyccLayout != true, allowsCustomEQ else { throw BudsError.rejected }
        guard StockCurve.oldLayoutGroupList(try await readNVKey(StockCurve.oldAudioPathKey)) == OldLayoutSlots.groupList else {
            throw BudsError.verificationFailed("EQ audio path is not 0xF234")
        }
        let key = OldLayoutSlots.coefKey(0)
        let list = try await readNVKey(OldLayoutSlots.groupList)
        guard let added = OldLayoutSlots.groupList(list, adding: 0) else {
            throw BudsError.verificationFailed("EQ group list unreadable or already holds slot 1")
        }
        let coef = try await readNVKey(key)
        guard coef == OldLayoutSlots.empty else { throw BudsError.verificationFailed("Custom slot 1 is not empty") }
        return OldLayoutTrial(groupList: list, coef: coef, previousGroup: try await readEQSelection(), group: added.index)
    }

    /// Second half (approved by the maintainer 2026-12-15): saves `bands` to custom slot 1 the way the Airoha SDK does
    /// on the old layout: `0x0A03` + `0x0A01` coefficients to `0xF27C`, the group list `0xF234` with `0xF27C`
    /// appended, `0x09FD 00 7C F2`, then `0x0900` to the new group. Every write is read back. Headphones: nothing is
    /// relayed. Undo with `undoOldLayoutTrial`.
    public func oldLayoutTrialSave(_ trial: OldLayoutTrial, bands: [PEQBand], masterGain: Double) async throws {
        try await checkWritable()
        try AirohaPEQ.validate(bands)
        let key = OldLayoutSlots.coefKey(0)
        guard let added = OldLayoutSlots.groupList(trial.groupList, adding: 0), added.index == trial.group,
              try await readNVKey(OldLayoutSlots.groupList) == trial.groupList,
              try await readNVKey(key) == trial.coef else {
            throw BudsError.verificationFailed("Earbuds changed since the backup")
        }
        let data = try await Task.detached(priority: .userInitiated) {
            try OldLayoutSlots.coefficientData(bands, masterGain: masterGain)
        }.value
        try await writeNVKey(key, data, partner: nil)
        guard try await readNVKey(key) == data else { throw BudsError.verificationFailed("NVKEY 0xF27C not applied") }
        try await writeNVKey(OldLayoutSlots.groupList, added.list, partner: nil)
        guard try await readNVKey(OldLayoutSlots.groupList) == added.list else {
            throw BudsError.verificationFailed("NVKEY 0xF234 not applied")
        }
        let prep = RaceFrame.encode(type: .command, id: RaceID.nvkeyPrepare, payload: [6, 0])
        let apply = RaceFrame.encode(type: .command, id: RaceID.peqGroupApply, payload: [0] + PEQSlots.le16(key))
        try expectPrepared(try await response(prep))
        try expect(try await response(apply), [0])
        try await selectEQ(added.index)
        customEQ = nil
    }

    /// Undoes the save trial: back to the group that played before, then the group list and slot 1 as they were,
    /// each read back. Safe to call after a trial that stopped halfway. Does not ask `checkWritable`: with group 5
    /// playing, the settings EQ byte can point past the announced presets and the layout check would block the undo;
    /// the trial itself was only possible after that check passed.
    public func undoOldLayoutTrial(_ trial: OldLayoutTrial) async throws {
        await ensureChip()
        guard chip != nil else { throw BudsError.notConnected }
        let count = settings?.eqPresetCount ?? 0
        let back = trial.previousGroup.flatMap { $0 >= 1 && $0 <= count ? $0 : nil } ?? 1
        try await selectEQ(back)
        let key = OldLayoutSlots.coefKey(0)
        if try await readNVKey(OldLayoutSlots.groupList) != trial.groupList {
            try await writeNVKey(OldLayoutSlots.groupList, trial.groupList, partner: nil)
            guard try await readNVKey(OldLayoutSlots.groupList) == trial.groupList else {
                throw BudsError.verificationFailed("NVKEY 0xF234 not restored")
            }
        }
        if try await readNVKey(key) != trial.coef {
            try await writeNVKey(key, trial.coef, partner: nil)
            guard try await readNVKey(key) == trial.coef else { throw BudsError.verificationFailed("NVKEY 0xF27C not restored") }
        }
    }

    // MARK: - Old-layout slots (Max V3 TB, 0xF27C) — the real "Save to earbuds", on both cups

    /// Reads the four old-layout custom slots: the group list 0xF234 and which coef keys hold data. The old layout
    /// stores no UI/band data on the buds, so a used slot's curve cannot be read back — content is `.unknown`
    /// (selectable) or `.empty`. The app recognises its own EQs by the stored coefficients (`CustomSlot.coef`).
    @discardableResult
    public func readOldLayoutSlots() async throws -> [CustomSlot] {
        // Only when A2DP really plays from 0xF234: the slot keys mean nothing with another group list.
        guard StockCurve.oldLayoutGroupList(try await readNVKey(StockCurve.oldAudioPathKey)) == OldLayoutSlots.groupList else {
            throw BudsError.rejected
        }
        let list = try await readNVKey(OldLayoutSlots.groupList)
        guard PEQSlots.parseGroupList(list) != nil else { throw BudsError.rejected }
        var slots: [CustomSlot] = []
        for i in 0..<OldLayoutSlots.count {
            let selection = OldLayoutSlots.selectionIndex(list, slot: i)
            var coef: [UInt8]?
            if selection != nil {
                let stored = try await readNVKey(OldLayoutSlots.coefKey(i))
                if stored.count > 1 { coef = stored }
            }
            slots.append(CustomSlot(index: i, content: coef == nil ? .empty : .unknown, selection: selection, coef: coef))
        }
        if let group = try? await readEQSelection() { playingGroup = group }
        customSlots = slots
        return slots
    }

    /// Saves bands to an old-layout slot and activates it, on BOTH cups (relay to the partner first, then the agent,
    /// each read back) — mirrors `saveSlot` for AB157x but with the old-layout keys and no UI/extra keys. With
    /// `select: false` the previous selection is restored afterwards (for resetting a slot).
    public func saveOldLayoutSlot(_ slot: Int, bands: [PEQBand], masterGain: Double = 0, select: Bool = true) async throws {
        try await checkWritable()
        try checkOldLayoutSlotsWritable()
        guard (0..<OldLayoutSlots.count).contains(slot) else { throw BudsError.rejected }
        try AirohaPEQ.validate(bands)
        let key = OldLayoutSlots.coefKey(slot)
        let coef = try await Task.detached(priority: .userInitiated) {
            try OldLayoutSlots.coefficientData(bands, masterGain: masterGain)
        }.value
        let previous = try await readEQSelection()
        let partner = try await secondCup()
        let list = try await readNVKey(OldLayoutSlots.groupList)
        // Overwrite keeps the slot's place in the list; a fresh slot is appended.
        let newList: [UInt8]
        let index: Int
        if let existing = OldLayoutSlots.selectionIndex(list, slot: slot) {
            newList = list
            index = existing
        } else if let added = OldLayoutSlots.groupList(list, adding: slot) {
            newList = added.list
            index = added.index
        } else {
            throw BudsError.rejected
        }
        var data: [(UInt16, [UInt8])] = [(key, coef)]
        if newList != list {
            if try await readNVKey(OldLayoutSlots.groupList, via: partner) != list {
                throw BudsError.verificationFailed("EQ list differs between the cups")
            }
            data.append((OldLayoutSlots.groupList, newList))
        }
        for (k, v) in data { try await writeNVKey(k, v, partner: partner) }
        for (k, v) in data {
            guard try await readNVKey(k) == v else {
                throw BudsError.verificationFailed(String(format: "NVKEY 0x%04X not applied", k))
            }
            if try await readNVKey(k, via: partner) != v {
                throw BudsError.verificationFailed(String(format: "NVKEY 0x%04X not applied on the second cup", k))
            }
        }
        try await applyOldLayout(key, partner: partner)
        try await selectEQ(index)
        if !select, let previous, previous != index { try await selectEQ(previous) }
        customEQ = nil
        try await readOldLayoutSlots()
    }

    /// Frees an old-layout slot on both cups: writes the empty marker to its coef key and drops it from the group
    /// list, so it reads back as `.empty`. If it was the active group, falls back to the first group; another slot that
    /// was playing keeps playing.
    public func resetOldLayoutSlot(_ slot: Int) async throws {
        try await checkWritable()
        try checkOldLayoutSlotsWritable()
        guard (0..<OldLayoutSlots.count).contains(slot) else { throw BudsError.rejected }
        let list = try await readNVKey(OldLayoutSlots.groupList)
        guard let index = OldLayoutSlots.selectionIndex(list, slot: slot) else {
            try await readOldLayoutSlots()
            return  // already free
        }
        guard let reduced = OldLayoutSlots.groupList(list, removing: slot) else { throw BudsError.rejected }
        let current = try await readEQSelection()
        let partner = try await secondCup()
        let writes: [(UInt16, [UInt8])] = [(OldLayoutSlots.coefKey(slot), OldLayoutSlots.empty),
                                           (OldLayoutSlots.groupList, reduced)]
        for (k, v) in writes { try await writeNVKey(k, v, partner: partner) }
        for (k, v) in writes {
            guard try await readNVKey(k) == v else {
                throw BudsError.verificationFailed(String(format: "NVKEY 0x%04X not cleared", k))
            }
            if try await readNVKey(k, via: partner) != v {
                throw BudsError.verificationFailed(String(format: "NVKEY 0x%04X not cleared on the second cup", k))
            }
        }
        // Groups behind the removed one moved up by one: select the same curve again under its new number.
        if let current, current >= index { try await selectEQ(current == index ? 1 : current - 1) }
        customEQ = nil
        _ = try? await readSettings()  // the announced group count changed
        try await readOldLayoutSlots()
    }

    /// Activates a saved old-layout slot (`0x0900`, read back with `0x0901`).
    public func selectOldLayoutSlot(_ slot: Int) async throws {
        try await checkWritable()
        try checkOldLayoutSlotsWritable()
        guard let index = customSlots?.first(where: { $0.index == slot })?.selection else { throw BudsError.rejected }
        try await selectEQ(index)
        customEQ = nil
    }

    /// Writes are allowed on the old layout when the model's live EQ is unlocked (e.g. the Max V3 TB) and the chip is
    /// not a verified / full-Flycc-layout one (those use the AB157x keys via `checkSlotsWritable`).
    func checkOldLayoutSlotsWritable() throws {
        guard allowsCustomEQ, chip?.isVerified != true, settings?.hasFullFlyccLayout != true else {
            throw BudsError.unverifiedChip(chip?.shortName ?? "unknown")
        }
    }

    /// Partner (secondary cup) address for the old-layout relay. The Max's `0x0D00` answer is a list of 2-byte link
    /// addresses led by a `00 00` header, e.g. `00 00 [..] 05 07 03 05`; the relay destination is the second-to-last
    /// pair (`payload[-4 ..< -2]`), not `payload[0 ..< 2]` as `partnerAddress` uses for AB157x. Nil when one cup answers.
    func oldLayoutPartner() async throws -> [UInt8]? {
        let msg = try await request(RaceFrame.encode(type: .command, id: RaceID.targets)) {
            if case .other(let p) = $0 { p.id == RaceID.targets && p.type == .response } else { false }
        }
        guard case .other(let p) = msg else { return nil }
        return OldLayoutSlots.partner(fromTargets: p.payload)
    }

    /// The second cup, for writes: headphones always have both, so a missing one is an error. Writing to one cup alone
    /// would leave them playing different EQs.
    private func secondCup() async throws -> [UInt8] {
        guard let partner = try await oldLayoutPartner() else {
            throw BudsError.verificationFailed("The second ear cup did not answer")
        }
        return partner
    }

    /// Reads the music limiter's key from both cups (read only), for the state of the bass fix and its backup. The 960
    /// bytes take the second cup longer than a slot does. An answer that is missing or cut short is asked for again, up
    /// to `attempts` times in all; what was read stays. `onRetry` runs before each new attempt.
    public func readMusicLimiterBothCups(
        attempts: Int = 1, pause: Duration = .seconds(1), timeouts: (connected: Duration, other: Duration) = (.seconds(10), .seconds(25)),
        onRetry: (Error?) -> Void = { _ in }
    ) async throws -> MusicLimiterReading {
        let link = link
        var agent: [UInt8]?
        var attempt = 1
        while true {
            let last = attempt >= attempts
            var failure: Error?
            do {
                if agent == nil {
                    let value = try await readNVKey(MusicLimiter.nvkey, timeout: timeouts.connected)
                    if last || value.count >= MusicLimiter.length { agent = value }
                }
                if let agent {
                    guard let partner = try await oldLayoutPartner() else { return MusicLimiterReading(agent: agent, partner: nil) }
                    let value = try await readNVKey(MusicLimiter.nvkey, via: partner, timeout: timeouts.other)
                    if last || value.count >= MusicLimiter.length { return MusicLimiterReading(agent: agent, partner: value) }
                }
            } catch {
                if last { throw error }
                failure = error
            }
            // After a new connection these may be other headphones: nothing read before may be mixed in.
            guard isReady, link == self.link else { throw failure ?? BudsError.notConnected }
            onRetry(failure)
            try await Task.sleep(for: pause)
            guard isReady, link == self.link else { throw BudsError.notConnected }
            attempt += 1
        }
    }

    /// Applies the old-layout slot's coefficients on both cups (prepare + `0x09FD`), like `applySlot`.
    private func applyOldLayout(_ key: UInt16, partner: [UInt8]?) async throws {
        let prep = RaceFrame.encode(type: .command, id: RaceID.nvkeyPrepare, payload: [6, 0])
        let apply = RaceFrame.encode(type: .command, id: RaceID.peqGroupApply, payload: [0] + PEQSlots.le16(key))
        try expectPrepared(try await response(prep))
        if let partner { try expect(try await relay(apply, to: partner), [0]) }
        try expect(try await response(apply), [0])
    }

    // MARK: - Internals

    func readEQSelection() async throws -> Int? {
        let d = try await response(RaceFrame.encode(type: .command, id: RaceID.eqCurrent, payload: [0, 0]))
        return d.count >= 4 ? Int(d[3]) : nil
    }

    private func selectEQ(_ index: Int) async throws {
        _ = try await response(RaceFrame.encode(type: .command, id: RaceID.eqSelect, payload: [0, 0, UInt8(index)]))
        let now = try await readEQSelection()
        playingGroup = now
        _ = try? await readSettings()
        guard now == index else { throw BudsError.verificationFailed("EQ selection not applied") }
    }

    /// Partner bud address from `0x0D00` (nil when only one bud is connected).
    private func partnerAddress() async throws -> [UInt8]? {
        let msg = try await request(RaceFrame.encode(type: .command, id: RaceID.targets)) {
            if case .other(let p) = $0 { p.id == RaceID.targets && p.type == .response } else { false }
        }
        guard case .other(let p) = msg, p.payload.count >= 2 else { return nil }
        return Array(p.payload.prefix(2))
    }

    private func writeNVKey(_ key: UInt16, _ data: [UInt8], partner: [UInt8]?) async throws {
        let prep = RaceFrame.encode(type: .command, id: RaceID.nvkeyPrepare, payload: PEQSlots.le16(UInt16(data.count)))
        let write = RaceFrame.encode(type: .command, id: RaceID.nvkeyWrite, payload: PEQSlots.le16(key) + data)
        if let partner {
            try expectPrepared(try await relay(prep, to: partner))
            try expect(try await relay(write, to: partner), [0])
        }
        try expectPrepared(try await response(prep))
        try expect(try await response(write), [0])
    }

    private func applySlot(_ slot: Int, partner: [UInt8]?) async throws {
        let prep = RaceFrame.encode(type: .command, id: RaceID.nvkeyPrepare, payload: [6, 0])
        let apply = RaceFrame.encode(type: .command, id: RaceID.peqGroupApply, payload: [0] + PEQSlots.le16(PEQSlots.keys(slot).coef))
        try expectPrepared(try await response(prep))
        if let partner { try expect(try await relay(apply, to: partner), [0]) }
        try expect(try await response(apply), [0])
    }

    func readNVKey(_ key: UInt16, via partner: [UInt8], timeout: Duration = .seconds(4)) async throws -> [UInt8] {
        let d = try await relay(FlyccCommand.requestNVKey(key), to: partner, timeout: timeout)
        guard d.count >= 2 else { throw BudsError.rejected }
        // One-byte values count too (the empty slot marker), as in the agent's `readNVKey`.
        let n = Int(PEQSlots.u16(d, 0))
        return d.count >= 2 + n ? Array(d[2..<2 + n]) : []
    }

    func expect(_ got: [UInt8], _ wanted: [UInt8]) throws {
        guard got == wanted else { throw BudsError.rejected }
    }

    /// Accepts an NVKEY-prepare ack. The Max's partner cup answers prepare with status 2, the AB157x with 1; both mean
    /// "ready" (the write status and the read-back are the real guard), so either passes. Verified on the Max 2026-12-26.
    func expectPrepared(_ got: [UInt8]) throws {
        guard got == [1] || got == [2] else { throw BudsError.rejected }
    }

    /// Payload of the agent's response to one command.
    func response(_ frame: [UInt8], timeout: Duration = .seconds(4)) async throws -> [UInt8] {
        let id = PEQSlots.u16(frame, 4)
        let msg = try await request(frame, timeout: timeout) {
            if case .other(let p) = $0 { p.id == id && p.type == .response } else { false }
        }
        guard case .other(let p) = msg else { throw BudsError.rejected }
        return p.payload
    }

    /// Payload of the partner's answer to a relayed command (indication `0x0D01`: address + inner response frame).
    func relay(_ inner: [UInt8], to partner: [UInt8], timeout: Duration = .seconds(4)) async throws -> [UInt8] {
        let id = PEQSlots.u16(inner, 4)
        let msg = try await request(RaceFrame.encode(type: .command, id: RaceID.relay, payload: partner + inner),
                                    timeout: timeout) {
            guard case .other(let p) = $0, p.id == RaceID.relay, p.type == .indication, p.payload.count >= 8,
                  let q = try? RaceFrame.decode(Array(p.payload[2...])) else { return false }
            return q.id == id
        }
        guard case .other(let p) = msg, let q = try? RaceFrame.decode(Array(p.payload[2...])) else { throw BudsError.rejected }
        return q.payload
    }

    /// Slots are written only on verified chips: other layouts keep their curves under other keys (the Max V3 TB
    /// uses `0xF27C + i, i = 0…3`, see docs/protocol.md), so FlyEQ's AB1571AM keys would land in the wrong place.
    func checkSlotsWritable() throws {
        guard chip?.isVerified == true else { throw BudsError.unverifiedChip(chip?.shortName ?? "unknown") }
    }
}
