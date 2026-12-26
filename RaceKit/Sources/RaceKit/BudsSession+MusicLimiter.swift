// The Max V3 TB bass fix on both cups (MusicLimiterFix.swift): read, back up, write, read back, undo on any failure.

/// Why the bass fix was not (fully) written.
public enum MusicLimiterError: Error, Equatable, Sendable {
    /// Not the known factory value and not the fix: nothing was written.
    case unknownData
    /// The second cup did not answer: nothing was written.
    case cupMissing
    /// Something failed; both cups hold what they held before.
    case undone
    /// Something failed and the cups could not be put back; read again and repair.
    case unfinished
}

/// What is happening, for the live log.
public enum MusicLimiterStep: Sendable, Equatable {
    public enum Cup: Sendable, Equatable { case connected, other }
    case reading
    case backedUp
    case alreadyThere(Cup)
    case writing(Cup)
    case readBack(Cup)
    case undoing
    case undone
    case finished
}

extension BudsSession {
    /// 960 bytes through the relay take longer than the usual answers (AirReps Studio's 1.8 s were too short).
    private static let limiterTimeout: Duration = .seconds(25)

    /// Puts the bass fix (`fixed`) or the factory value on both cups. Each cup's target is made from its own data.
    /// - `backup` runs after reading and before the first write; if it throws, nothing is written.
    /// - `recovery`: a known factory value for cups whose data is unreadable after a write of ours broke off.
    @discardableResult
    public func setMusicLimiter(fixed: Bool, recovery: [UInt8]? = nil,
                                backup: (MusicLimiterReading) throws -> Void,
                                progress: (MusicLimiterStep) -> Void = { _ in }) async throws -> MusicLimiterReading {
        try await checkWritable()
        try checkOldLayoutSlotsWritable()
        // The checksum does not tell the models apart: the Max V3P (AB1561M, AB1562F) holds the very same 960 bytes.
        guard MusicLimiterFix.fits(chipName: chip?.name, firmware: chip?.firmware, info: deviceInfo) else { throw BudsError.unverifiedChip(chip?.shortName ?? "unknown") }
        progress(.reading)
        guard let partner = try await oldLayoutPartner() else { throw MusicLimiterError.cupMissing }
        let before = try await readLimiter(partner)
        func target(_ value: [UInt8]) throws -> [UInt8] {
            guard let v = MusicLimiterFix.versions(of: value) ?? recovery.flatMap(MusicLimiterFix.versions) else {
                throw MusicLimiterError.unknownData
            }
            return fixed ? v.fixed : v.original
        }
        let goal = (other: try target(before.partner ?? []), connected: try target(before.agent))
        try backup(before)
        progress(.backedUp)

        do {
            try await putLimiter(goal.other, over: before.partner ?? [], partner: partner, progress)
            try await putLimiter(goal.connected, over: before.agent, partner: nil, progress)
            // Once more both together: what counts is what the headphones hold now.
            let after = try await readLimiter(partner)
            guard after.agent == goal.connected, after.partner == goal.other else {
                throw BudsError.verificationFailed("Music limiter not applied")
            }
            progress(.finished)
            return after
        } catch {
            progress(.undoing)
            guard await undoLimiter(before, partner) else { throw MusicLimiterError.unfinished }
            progress(.undone)
            throw MusicLimiterError.undone
        }
    }

    private func readLimiter(_ partner: [UInt8]) async throws -> MusicLimiterReading {
        MusicLimiterReading(agent: try await readNVKey(MusicLimiter.nvkey, timeout: Self.limiterTimeout),
                            partner: try await readNVKey(MusicLimiter.nvkey, via: partner, timeout: Self.limiterTimeout))
    }

    /// One cup: write unless it holds the value already, then read back.
    private func putLimiter(_ value: [UInt8], over now: [UInt8], partner: [UInt8]?,
                            _ progress: (MusicLimiterStep) -> Void) async throws {
        let cup: MusicLimiterStep.Cup = partner == nil ? .connected : .other
        guard value != now else { return progress(.alreadyThere(cup)) }
        progress(.writing(cup))
        let prepare = RaceFrame.encode(type: .command, id: RaceID.nvkeyPrepare, payload: PEQSlots.le16(UInt16(value.count)))
        let write = RaceFrame.encode(type: .command, id: RaceID.nvkeyWrite, payload: PEQSlots.le16(MusicLimiter.nvkey) + value)
        let back: [UInt8]
        if let partner {
            try expectPrepared(try await relay(prepare, to: partner, timeout: Self.limiterTimeout))
            try expect(try await relay(write, to: partner, timeout: Self.limiterTimeout), [0])
            back = try await readNVKey(MusicLimiter.nvkey, via: partner, timeout: Self.limiterTimeout)
        } else {
            try expectPrepared(try await response(prepare, timeout: Self.limiterTimeout))
            try expect(try await response(write, timeout: Self.limiterTimeout), [0])
            back = try await readNVKey(MusicLimiter.nvkey, timeout: Self.limiterTimeout)
        }
        guard back == value else { throw BudsError.verificationFailed("Music limiter not applied") }
        progress(.readBack(cup))
    }

    /// Puts back what the cups held, each on its own, so one that fails does not keep the other from it. True only when
    /// both read back as before.
    private func undoLimiter(_ before: MusicLimiterReading, _ partner: [UInt8]) async -> Bool {
        var good = true
        for address in [partner, nil] {
            let value = address == nil ? before.agent : before.partner ?? []
            do {
                let now = if let address {
                    try await readNVKey(MusicLimiter.nvkey, via: address, timeout: Self.limiterTimeout)
                } else {
                    try await readNVKey(MusicLimiter.nvkey, timeout: Self.limiterTimeout)
                }
                try await putLimiter(value, over: now, partner: address) { _ in }
            } catch {
                good = false
            }
        }
        return good
    }
}
