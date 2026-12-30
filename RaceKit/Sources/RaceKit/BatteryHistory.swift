import Foundation

/// One reading of the battery status push, as the app stores it. Times are Unix seconds so the same JSON drives the
/// Swift and Kotlin tests (`shared/fixtures/battery-history.json`).
public struct BatterySample: Codable, Equatable, Sendable {
    public var time: Double
    /// 1...100; nil when the bud was not reported (the push says 0 for a bud that is off or out of range).
    public var left: Int?
    public var right: Int?
    public var caseLevel: Int?
    public var leftCharging: Bool
    public var rightCharging: Bool
    public var caseCharging: Bool
    /// `NoiseControl` raw value while the sample was taken, nil when unknown.
    public var noise: UInt8?

    public init(time: Double, left: Int?, right: Int?, caseLevel: Int?, leftCharging: Bool = false,
                rightCharging: Bool = false, caseCharging: Bool = false, noise: UInt8? = nil) {
        self.time = time
        self.left = left
        self.right = right
        self.caseLevel = caseLevel
        self.leftCharging = leftCharging
        self.rightCharging = rightCharging
        self.caseCharging = caseCharging
        self.noise = noise
    }

    public init(_ b: Battery, noise: NoiseControl?, at date: Date) {
        func level(_ l: Level) -> Int? { (1...100).contains(l.percent) ? l.percent : nil }
        self.init(time: date.timeIntervalSince1970, left: level(b.left), right: level(b.right),
                  caseLevel: level(b.caseLevel), leftCharging: b.left.charging, rightCharging: b.right.charging,
                  caseCharging: b.caseLevel.charging, noise: noise?.rawValue)
    }

    public var date: Date { Date(timeIntervalSince1970: time) }

    public func level(_ side: BatteryHistory.Side) -> Int? {
        switch side {
        case .left: left
        case .right: right
        case .case: caseLevel
        }
    }

    public func charging(_ side: BatteryHistory.Side) -> Bool {
        switch side {
        case .left: leftCharging
        case .right: rightCharging
        case .case: caseCharging
        }
    }

    enum CodingKeys: String, CodingKey {
        case time = "t", left = "l", right = "r", caseLevel = "c"
        case leftCharging = "lc", rightCharging = "rc", caseCharging = "cc", noise = "n"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        time = try c.decode(Double.self, forKey: .time)
        left = try c.decodeIfPresent(Int.self, forKey: .left)
        right = try c.decodeIfPresent(Int.self, forKey: .right)
        caseLevel = try c.decodeIfPresent(Int.self, forKey: .caseLevel)
        leftCharging = try c.decodeIfPresent(Bool.self, forKey: .leftCharging) ?? false
        rightCharging = try c.decodeIfPresent(Bool.self, forKey: .rightCharging) ?? false
        caseCharging = try c.decodeIfPresent(Bool.self, forKey: .caseCharging) ?? false
        noise = try c.decodeIfPresent(UInt8.self, forKey: .noise)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(time, forKey: .time)
        try c.encodeIfPresent(left, forKey: .left)
        try c.encodeIfPresent(right, forKey: .right)
        try c.encodeIfPresent(caseLevel, forKey: .caseLevel)
        if leftCharging { try c.encode(true, forKey: .leftCharging) }
        if rightCharging { try c.encode(true, forKey: .rightCharging) }
        if caseCharging { try c.encode(true, forKey: .caseCharging) }
        try c.encodeIfPresent(noise, forKey: .noise)
    }

    /// Same levels, charging flags and noise mode: a repeated push that adds nothing.
    func sameReading(as o: BatterySample) -> Bool {
        left == o.left && right == o.right && caseLevel == o.caseLevel && leftCharging == o.leftCharging
            && rightCharging == o.rightCharging && caseCharging == o.caseCharging && noise == o.noise
    }
}

/// The battery log and what it tells about the buds: how long a charge lasts in each noise mode, how much is left,
/// whether the batteries hold less than they used to, and how many charge cycles they have done.
///
/// The reported level flickers by 1-2 % without any charging (46, 44, 46, 44 within minutes), so only a new *low* counts:
/// from the moment a bud first drops to one level until it first drops to a later one, exactly that many percent were
/// used. The time before the first and after the last low of a stretch is only part of a percent and is left out.
/// The first minutes of a stretch are left out too: after the case or a change of the noise mode the level settles by
/// several percent. Above 95 % the buds report a quick sag right after charging (100 → 93 in three minutes in a
/// capture), so lows count only from 95 % down.
public struct BatteryHistory: Equatable, Sendable {
    public enum Side: String, CaseIterable, Sendable { case left, right, `case` }

    /// A stretch of uninterrupted listening on one bud: no charging, no gap, one noise mode.
    public struct Drain: Equatable, Sendable {
        public var start: Double
        public var end: Double
        /// Percent used between `start` and `end`.
        public var percent: Int
        public var noise: UInt8?
        public var minutes: Double { (end - start) / 60 }
    }

    /// Samples further apart than this belong to different stretches (the app was not connected in between).
    public static let maxGap: Double = 15 * 60
    /// Changes above this level are the post-charge sag, not representative drain.
    public static let sagLevel = 95
    /// A rise up to this many percent is flicker; more means the bud was charged unseen, and a new stretch begins.
    public static let flicker = 3
    /// The level settles this long after the case, a gap or a change of the noise mode.
    public static let settle: Double = 5 * 60
    /// Shorter stretches say more about the flicker than about the drain.
    public static let minStretch: Double = 15 * 60
    /// Enough drain to trust a rate: about a fifth of a charge.
    public static let minPercent = 20
    /// A repeated reading is still stored after this long, so gaps stay visible as gaps.
    public static let heartbeat: Double = 10 * 60
    /// How far back the log goes.
    public static let keep: Double = 180 * 24 * 3600

    public private(set) var samples: [BatterySample]

    public init(samples: [BatterySample] = []) {
        self.samples = samples.sorted { $0.time < $1.time }
    }

    // MARK: - Recording

    /// Adds a reading unless it repeats the last one within `heartbeat`. Drops readings older than `keep`.
    /// Returns whether anything changed (so the caller knows whether to save).
    @discardableResult
    public mutating func record(_ s: BatterySample) -> Bool {
        guard s.left != nil || s.right != nil || s.caseLevel != nil else { return false }
        if let last = samples.last {
            guard s.time >= last.time else { return false }
            if s.sameReading(as: last), s.time - last.time < Self.heartbeat { return false }
        }
        samples.append(s)
        let cutoff = s.time - Self.keep
        if let first = samples.first, first.time < cutoff { samples.removeAll { $0.time < cutoff } }
        return true
    }

    // MARK: - Drain

    /// The listening stretches of one bud, oldest first.
    public func drains(_ side: Side) -> [Drain] {
        var result: [Drain] = []
        // Current stretch: its begin, the lowest level so far, and the first and last new low once it has settled.
        var begin = 0.0
        var low: Int?
        var noise: UInt8?
        var first: (time: Double, level: Int)?
        var last: (time: Double, level: Int)?
        var previousTime: Double?

        func close() {
            if let f = first, let l = last, l.time - f.time >= Self.minStretch {
                result.append(Drain(start: f.time, end: l.time, percent: f.level - l.level, noise: noise))
            }
            first = nil
            last = nil
            low = nil
        }

        for s in samples {
            let gap = previousTime.map { s.time - $0 > Self.maxGap } ?? false
            previousTime = s.time
            guard let now = s.level(side), !s.charging(side) else { close(); continue }
            guard let lowest = low, !gap, s.noise == noise, now <= lowest + Self.flicker else {
                close()
                begin = s.time
                low = now
                noise = s.noise
                continue
            }
            guard now < lowest else { continue }
            low = now
            if s.time - begin >= Self.settle, now <= Self.sagLevel {
                if first == nil { first = (s.time, now) } else { last = (s.time, now) }
            }
        }
        close()
        return result
    }

    /// Minutes one percent lasts, from stretches that end after `since`. With `noise`, only stretches in that mode;
    /// nil without at least `minPercent` of drain.
    public func minutesPerPercent(_ side: Side, noise: UInt8? = nil, since: Double = -.infinity,
                                  until: Double = .infinity) -> Double? {
        let ds = drains(side).filter { $0.end > since && $0.end <= until && (noise == nil || $0.noise == noise) }
        let percent = ds.reduce(0) { $0 + $1.percent }
        guard percent >= Self.minPercent else { return nil }
        return ds.reduce(0) { $0 + $1.minutes } / Double(percent)
    }

    /// The rate for `noise` if there is enough data in that mode, otherwise across all modes.
    public func rate(_ side: Side, noise: UInt8?) -> (minutesPerPercent: Double, modeSpecific: Bool)? {
        if let noise, let r = minutesPerPercent(side, noise: noise) { return (r, true) }
        return minutesPerPercent(side).map { ($0, false) }
    }

    /// Listening time left for a bud at `level` in `noise` mode, in seconds.
    public func remaining(_ side: Side, level: Int, noise: UInt8?) -> Double? {
        rate(side, noise: noise).map { Double(level) * $0.minutesPerPercent * 60 }
    }

    /// Listening time left until the first bud runs out (the one that ends the listening).
    public func remaining(left: Int?, right: Int?, noise: UInt8?) -> Double? {
        let times = [left.flatMap { remaining(.left, level: $0, noise: noise) },
                     right.flatMap { remaining(.right, level: $0, noise: noise) }].compactMap { $0 }
        return times.min()
    }

    // MARK: - Health

    /// The noise mode with the most measured drain: battery health compares like with like.
    public func mainNoise(_ side: Side) -> UInt8? {
        var percent: [UInt8: Int] = [:]
        for d in drains(side) { if let n = d.noise { percent[n, default: 0] += d.percent } }
        return percent.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
    }

    /// A full charge in hours, per week (7-day bins from the first sample), in the main noise mode. Weeks without
    /// enough drain are left out. `time` is the start of the week.
    public func weeklyFullCharge(_ side: Side) -> [(time: Double, hours: Double)] {
        guard let start = samples.first?.time, let end = samples.last?.time else { return [] }
        let week: Double = 7 * 24 * 3600
        let noise = mainNoise(side)
        var out: [(Double, Double)] = []
        var t = start
        while t <= end {
            if let r = minutesPerPercent(side, noise: noise, since: t, until: t + week) { out.append((t, r * 100 / 60)) }
            t += week
        }
        return out
    }

    /// How a full charge now compares with the first measured week: -0.12 = lasts 12 % less. Needs two measured
    /// weeks at least two weeks apart.
    public func healthChange(_ side: Side) -> Double? {
        let weeks = weeklyFullCharge(side)
        guard let first = weeks.first, let last = weeks.last, last.time - first.time >= 14 * 24 * 3600 else { return nil }
        return last.hours / first.hours - 1
    }

    /// Charge cycles: all charged percent added up, divided by 100.
    public func chargeCycles(_ side: Side) -> Double {
        var charged = 0
        var previous: Int?
        var previousTime: Double?
        for s in samples {
            let level = s.level(side)
            if let level, let p = previous, level > p, s.charging(side),
               let pt = previousTime, s.time - pt <= Self.maxGap {
                charged += level - p
            }
            previous = level
            previousTime = s.time
        }
        return Double(charged) / 100
    }

    /// Full charge in hours on both buds: the left/right difference shows a weaker side.
    public func fullCharge(_ side: Side) -> Double? {
        minutesPerPercent(side, noise: mainNoise(side)).map { $0 * 100 / 60 }
            ?? minutesPerPercent(side).map { $0 * 100 / 60 }
    }

    // MARK: - Chart

    /// Samples from `since` on, thinned to about `maxPoints` (keeping the first and last).
    public func chartSamples(since: Double, maxPoints: Int = 400) -> [BatterySample] {
        let window = samples.filter { $0.time >= since }
        guard window.count > maxPoints, maxPoints > 1 else { return window }
        let step = Double(window.count - 1) / Double(maxPoints - 1)
        return (0..<maxPoints).map { window[Int((Double($0) * step).rounded())] }
    }
}
