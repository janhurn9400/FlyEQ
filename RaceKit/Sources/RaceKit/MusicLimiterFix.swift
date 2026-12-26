import CryptoKit
import Foundation

/// The Max V3 TB bass fix, as pure data: what is in NVKEY `0xE106` and what it becomes. `BudsSession.setMusicLimiter`
/// writes it (approved by the maintainer 2026-12-26: this key, this change and the way back, nothing else);
/// `OutgoingGuard` lets only the two values through that `cup` recognises.
///
/// The fix raises the limit of the music compressor's stage 0 to full scale: the four levels at `0x44…0x53`, 16 of
/// 960 bytes. Everything else stays the earbuds' own data. Because the originals are known by checksum, a fixed value
/// can be turned back exactly, even without the backup.
public enum MusicLimiterFix {
    static let range = 0x44..<0x54
    /// Four times 0 dB (2^27, u32 LE).
    static let raised = [UInt8](repeating: 0, count: 3) + [8]

    /// A factory value we have seen and tested, known by its checksum and the 16 bytes the fix replaces.
    struct Original: Sendable {
        let sha256: String
        let limits: [UInt8]
    }

    /// Max V3 TB, both cups (H25, read 2026-12-25).
    /// Task local only so tests can add made-up data; the app has no way to change it.
    @TaskLocal static var originals = [
        Original(sha256: "0ee120c8ca2bf5b90e4e56f3f28c2f54ee1c049cd4fcbfd10aee6250aec8ec13",
                 limits: [0xCF, 0xAC, 0x7F, 0x04, 0xE9, 0x8F, 0xA4, 0x00, 0x48, 0x88, 0x51, 0x00, 0xCF, 0xAC, 0x7F, 0x04]),
    ]

    /// What one cup holds.
    public enum Cup: Sendable, Equatable {
        case original
        case fixed
        /// Another firmware, another tool's file, or a damaged read: only looked at, never changed.
        case unknown
    }

    /// Both cups together.
    public enum State: Sendable, Equatable {
        /// Factory values on both: can be backed up, then fixed.
        case original
        /// The fix on both: only going back is offered, and what is there is never taken as a backup.
        case fixed
        /// One cup each way, after an interrupted write: finish it or go back.
        case mixed
        case unknown
        /// The second cup did not answer.
        case oneCupMissing
    }

    public static func cup(_ value: [UInt8]) -> Cup { cup(value, originals: originals) }

    static func cup(_ value: [UInt8], originals: [Original]) -> Cup {
        guard value.count == MusicLimiter.length else { return .unknown }
        if originals.contains(where: { $0.sha256 == checksum(value) }) { return .original }
        return restored(value, originals: originals) == nil ? .unknown : .fixed
    }

    public static func state(agent: [UInt8], partner: [UInt8]?) -> State {
        state(cup(agent), partner.map { cup($0) })
    }

    static func state(_ agent: Cup, _ partner: Cup?) -> State {
        guard let partner else { return .oneCupMissing }
        if agent == .unknown || partner == .unknown { return .unknown }
        if agent != partner { return .mixed }
        return agent == .original ? .original : .fixed
    }

    /// The cup's own value with the fix in it; nil unless it is a known original.
    public static func applied(to value: [UInt8]) -> [UInt8]? { applied(to: value, originals: originals) }

    static func applied(to value: [UInt8], originals: [Original]) -> [UInt8]? {
        guard cup(value, originals: originals) == .original else { return nil }
        var fixed = value
        fixed.replaceSubrange(range, with: (0..<4).flatMap { _ in raised })
        return fixed
    }

    /// The factory value a fixed one was made from, checked against its checksum; nil for anything else.
    public static func restored(_ value: [UInt8]) -> [UInt8]? { restored(value, originals: originals) }

    static func restored(_ value: [UInt8], originals: [Original]) -> [UInt8]? {
        guard value.count == MusicLimiter.length, Array(value[range]) == (0..<4).flatMap({ _ in raised }) else { return nil }
        for original in originals {
            var back = value
            back.replaceSubrange(range, with: original.limits)
            if checksum(back) == original.sha256 { return back }
        }
        return nil
    }

    public enum Role: Sendable {
        /// From this input level on the stage works.
        case threshold
        /// What it lets out for a full-scale input.
        case output
        /// Another level of the same stage; its exact role is not decoded.
        case undecoded
    }

    /// One level the fix changes (u32 LE), for showing it in the raw data.
    public struct Field: Sendable, Equatable, Identifiable {
        public let offset: Int
        public let role: Role
        public var id: Int { offset }
        public var bytes: Range<Int> { offset..<offset + 4 }
        public func levelDB(in value: [UInt8]) -> Double? { MusicLimiter.level(value, at: offset) }
    }

    public static let fields = [
        Field(offset: 0x44, role: .threshold), Field(offset: 0x48, role: .undecoded),
        Field(offset: 0x4C, role: .undecoded), Field(offset: 0x50, role: .output),
    ]

    /// Both versions of a known value, whichever of the two it is; nil for unknown data.
    public static func versions(of value: [UInt8]) -> (original: [UInt8], fixed: [UInt8])? {
        switch cup(value) {
        case .original: applied(to: value).map { (value, $0) }
        case .fixed: restored(value).map { ($0, value) }
        case .unknown: nil
        }
    }

    /// The only model the fix is for (`CloneModels` id).
    public static let model = "tb-max-v3"

    /// Whether the fix is offered: the Max V3 TB, picked or recognised, unless the headphones say they are another
    /// model. A picked model alone does not outvote them.
    public static func isOffered(model: String?, detected: String?) -> Bool {
        model == self.model && (detected == nil || detected == self.model)
    }

    /// Checked again before every write, whatever the app shows: a chip the Max V3 TB is built with, and headphones
    /// that do not say they are another model.
    static func fits(chipName: String?, firmware: String?, info: [UInt8]?) -> Bool {
        CloneModels.candidates(chipName: chipName).contains { $0.id == model }
            && isOffered(model: model, detected: CloneModels.detect(chipName: chipName, firmware: firmware, info: info)?.id)
    }

    /// The factory value that may replace unreadable data after a write of ours broke off, else nil. Only on the
    /// headphones it broke off on: the same link id, or (paired again, another kind of link) one cup that still holds
    /// known data. Only one cup is written at a time, so the other one is whole.
    public static func recovery(backup: MusicLimiterReading, brokeOffOn: String?, now: MusicLimiterReading,
                                device: String?) -> [UInt8]? {
        guard backup.agent == backup.partner, cup(backup.agent) == .original, let partner = now.partner else { return nil }
        let sameLink = brokeOffOn != nil && brokeOffOn == device
        guard sameLink || cup(now.agent) != .unknown || cup(partner) != .unknown else { return nil }
        return backup.agent
    }

    /// For `OutgoingGuard`: nil when `0xE106` may be written with this value.
    static func checkWrite(_ data: [UInt8]) -> String? {
        cup(data) == .unknown ? "music limiter: neither the known factory value nor the bass fix" : nil
    }

    static func checksum(_ value: [UInt8]) -> String {
        SHA256.hash(data: value).map { String(format: "%02x", $0) }.joined()
    }
}

/// `0xE106` of both cups as read, for the backup file.
public struct MusicLimiterReading: Sendable, Equatable {
    public let agent: [UInt8]
    public let partner: [UInt8]?

    public init(agent: [UInt8], partner: [UInt8]?) {
        self.agent = agent
        self.partner = partner
    }

    public var state: MusicLimiterFix.State { MusicLimiterFix.state(agent: agent, partner: partner) }
}
