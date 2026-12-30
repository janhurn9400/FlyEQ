import Foundation

/// What the two ear cups of the Max V3 TB hold, side by side. Each cup keeps its own copy of the EQs and of the music limiter,
/// and nothing but a comparison shows when they went apart.
public struct SidesReport: Equatable, Sendable {
    public enum Part: CaseIterable, Sendable { case reachable, firmware, equalizers, bassFix }
    public enum Finding: Equatable, Sendable {
        case same
        case different
        /// No answer, or the headphones do not say (the maintainer's Max leaves its firmware number empty).
        case unread
    }

    public private(set) var findings: [Part: Finding] = [:]

    public init(_ findings: [Part: Finding] = [:]) { self.findings = findings }
    public subscript(part: Part) -> Finding? { get { findings[part] } set { findings[part] = newValue } }

    public var isDifferent: Bool { findings.values.contains(.different) || findings[.reachable] == .unread }
    /// Everything FlyEQ can compare was read. A firmware number that is not there says nothing.
    public var isComplete: Bool { [.reachable, .equalizers, .bassFix].allSatisfy { (part: Part) in findings[part].map { $0 != .unread } == true } }
}

extension BudsSession {
    /// Compares the two cups, part by part (read only, the reads the slots and the Bass Fix use anyway). `onFound` runs
    /// after each part.
    public func compareSides(pause: Duration = .seconds(2), onFound: (SidesReport) -> Void = { _ in }) async throws -> SidesReport {
        var report = SidesReport()
        func found(_ part: SidesReport.Part, _ finding: SidesReport.Finding) {
            report[part] = finding
            onFound(report)
        }
        guard isReady else { throw BudsError.notConnected }
        let link = link
        guard let partner = try await oldLayoutPartner() else {
            found(.reachable, .unread)
            return report
        }

        /// An answer does not name its key: after a missing one a late answer is waited out before anything else is asked.
        func read(_ key: UInt16, far: Bool) async throws -> [UInt8]? {
            for attempt in 0..<2 {
                guard isReady, link == self.link else { throw BudsError.notConnected }
                do {
                    return far ? try await readNVKey(key, via: partner, timeout: .seconds(20)) : try await readNVKey(key, timeout: .seconds(8))
                } catch BudsError.timeout {
                    if attempt == 0 || !far { try await Task.sleep(for: pause) }
                }
            }
            return nil
        }
        /// Different counts only when a second look says the same.
        func compare(_ key: UInt16) async throws -> (SidesReport.Finding, [UInt8]) {
            for attempt in 0..<2 {
                guard let near = try await read(key, far: false), let other = try await read(key, far: true) else { return (.unread, []) }
                if near == other { return (near.isEmpty ? .unread : .same, near) }
                // Cut short on the way, not a difference.
                if near.isEmpty || other.isEmpty {
                    if attempt == 0 { continue }
                    return (.unread, [])
                }
                if attempt == 0 { try await Task.sleep(for: pause) }
            }
            return (.different, [])
        }

        let list = try await compare(OldLayoutSlots.groupList)
        found(.reachable, list.0 == .unread ? .unread : .same)
        guard list.0 != .unread else { return report }
        found(.firmware, try await compare(ChipInfo.firmwareKey).0)
        var equalizers = list.0
        for key in PEQSlots.parseGroupList(list.1)?.flatMap({ $0.map(\.key) }) ?? [] where equalizers == .same {
            equalizers = try await compare(key).0
        }
        found(.equalizers, equalizers)
        let limiter = try await compare(MusicLimiter.nvkey)
        found(.bassFix, limiter.0)
        return report
    }
}
