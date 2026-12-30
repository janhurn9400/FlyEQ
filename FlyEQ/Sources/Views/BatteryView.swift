import Charts
import RaceKit
import SwiftUI

/// What the battery log says, computed once per change of the log (the analysis walks every sample).
struct BatterySummary {
    var remaining: Double?
    /// The remaining time is for the current noise mode (false: across all modes, not enough in this one yet).
    var modeSpecific = false
    /// The bud that runs out first.
    var limitingSide: BatteryHistory.Side?
    var fullCharge: [BatteryHistory.Side: Double] = [:]
    var health: [BatteryHistory.Side: Double] = [:]
    var weekly: [BatteryHistory.Side: [(time: Double, hours: Double)]] = [:]
    var cycles: [BatteryHistory.Side: Double] = [:]
    var firstSample: Date?
    var measuredPercent = 0

    init(_ h: BatteryHistory, battery: Battery?, noise: NoiseControl?, headphones: Bool) {
        let n = noise?.rawValue
        let left = battery?.left.charging == false ? battery?.left.percent : nil
        // Over-ear headphones have one battery, reported in the right slot (see `BatteryRow`).
        let sides: [BatteryHistory.Side] = headphones ? [.right] : [.left, .right]
        let right = battery?.right.charging == false ? battery?.right.percent : nil
        var best: (Double, BatteryHistory.Side, Bool)?
        for (side, level) in [(BatteryHistory.Side.left, left), (.right, right)] where sides.contains(side) {
            guard let level, level > 0, let r = h.rate(side, noise: n) else { continue }
            let t = Double(level) * r.minutesPerPercent * 60
            if best == nil || t < best!.0 { best = (t, side, r.modeSpecific) }
        }
        remaining = best?.0
        limitingSide = best?.1
        modeSpecific = best?.2 ?? false
        for side in sides {
            fullCharge[side] = h.fullCharge(side)
            health[side] = h.healthChange(side)
            weekly[side] = h.weeklyFullCharge(side)
        }
        for side in headphones ? sides : BatteryHistory.Side.allCases { cycles[side] = h.chargeCycles(side) }
        firstSample = h.samples.first?.date
        measuredPercent = sides.map { h.drains($0).reduce(0) { $0 + $1.percent } }.max() ?? 0
    }

    /// A noticeably weaker side: the shorter full charge is this much below the longer one.
    var imbalance: (weaker: BatteryHistory.Side, by: Double)? {
        guard let l = fullCharge[.left], let r = fullCharge[.right], max(l, r) > 0 else { return nil }
        let by = 1 - min(l, r) / max(l, r)
        return by >= 0.15 ? (l < r ? .left : .right, by) : nil
    }
}

enum BatteryFormat {
    static func duration(_ seconds: Double) -> String {
        let minutes = (seconds / 60 / 5).rounded() * 5  // to 5 minutes: more would be false precision
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    static func hours(_ hours: Double) -> String { duration(hours * 3600) }

    static func side(_ side: BatteryHistory.Side) -> String {
        switch side {
        case .left: String(localized: "Left")
        case .right: String(localized: "Right")
        case .case: String(localized: "Case")
        }
    }
}

/// One line under the battery gauges: the time left, leading to the battery page.
struct BatteryRemainingLabel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let summary = BatterySummary(model.batteryLog.history, battery: model.battery, noise: model.noiseControl, headphones: model.isHeadphones)
        // Across all modes it must not read like the time in this one: the two cannot be compared.
        let title = summary.remaining.map {
            summary.modeSpecific ? String(localized: "About \(BatteryFormat.duration($0)) left")
                : String(localized: "About \(BatteryFormat.duration($0)) left (all noise modes)")
        }
            ?? String(localized: "Battery History")
        Label {
            // The letters roll over; the page's own animation cross-faded two times on top of each other.
            Text(title).contentTransition(.numericText()).animation(.smooth, value: title)
        } icon: {
            Image(systemName: "chart.line.downtrend.xyaxis")
        }
    }
}

/// The battery page: time left, the log as a chart, how long a full charge lasts and whether that changes.
struct BatteryView: View {
    @Environment(AppModel.self) private var model
    @State private var summary: BatterySummary?
    @State private var range: ChartRange = .day
    @State private var confirmClear = false

    enum ChartRange: String, CaseIterable, Identifiable {
        case day, week, month
        var id: Self { self }
        var seconds: Double {
            switch self {
            case .day: 24 * 3600
            case .week: 7 * 24 * 3600
            case .month: 30 * 24 * 3600
            }
        }
        var title: LocalizedStringKey {
            switch self {
            case .day: "24 Hours"
            case .week: "7 Days"
            case .month: "30 Days"
            }
        }
    }

    private var history: BatteryHistory { model.batteryLog.history }

    var body: some View {
        Form {
            remainingSection
            chartSection
            healthSection
            cyclesSection
            Section {
                Button("Delete Battery History", role: .destructive) { confirmClear = true }
                    .disabled(history.samples.isEmpty)
            } footer: {
                Text("FlyEQ records the battery levels while it is connected to your earbuds and keeps them on this device only. The longer it runs, the better the estimates get.")
            }
            .auraRows()
        }
        .formStyle(.grouped)
        .auraPage()
        .navigationTitle("Battery")
        .task(id: Shown(profile: model.currentProfileID, samples: history.samples.count, headphones: model.isHeadphones,
                        battery: model.battery)) { update() }
        .onChange(of: model.noiseControl) { update() }
        .confirmationDialog("Delete the battery history of these earbuds?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { model.batteryLog.clear(); update() }
        } message: {
            Text("The estimates start from scratch.")
        }
    }

    /// What the summary depends on: another profile can have just as many samples.
    private struct Shown: Equatable {
        let profile: UUID?
        let samples: Int
        let headphones: Bool
        let battery: Battery?
    }

    /// The batteries these have: one in headphones, else left and right.
    private var sides: [BatteryHistory.Side] { model.isHeadphones ? [.right] : [.left, .right] }
    private func name(_ side: BatteryHistory.Side) -> String {
        model.isHeadphones ? String(localized: "Headphones") : BatteryFormat.side(side)
    }

    private func update() {
        // Not when the page opens: the first values are simply there.
        withAnimation(summary == nil ? nil : .smooth) {
            summary = BatterySummary(history, battery: model.battery, noise: model.noiseControl, headphones: model.isHeadphones)
        }
    }

    // MARK: Sections

    private var remainingSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                if let s = summary, let remaining = s.remaining {
                    Text(BatteryFormat.duration(remaining))
                        .font(.app(.largeTitle, weight: .bold))
                        .contentTransition(.numericText())
                    Text(remainingDetail(s))
                        .font(.app(.callout))
                        .foregroundStyle(.secondary)
                } else {
                    Text("Still learning")
                        .font(.app(.title2, weight: .bold))
                    Text(learningDetail)
                        .font(.app(.callout))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liveRow()
        } header: {
            Text("Time Left")
        }
        .auraRows()
    }

    private func remainingDetail(_ s: BatterySummary) -> String {
        // Whole clauses per side: other languages inflect "left" and "right".
        let runsOut = model.isHeadphones ? String(localized: "the battery runs out") : s.limitingSide == .left
            ? String(localized: "the left earbud runs out") : String(localized: "the right earbud runs out")
        if s.modeSpecific, let noise = model.noiseControl {
            return String(localized: "Listening with \(L(noise.displayName)), until \(runsOut).")
        }
        return String(localized: "Until \(runsOut). Estimated across all noise modes until there is enough data for the current one.")
    }

    private func imbalanceText(_ imbalance: (weaker: BatteryHistory.Side, by: Double)) -> String {
        let percent = Int((imbalance.by * 100).rounded())
        return imbalance.weaker == .left
            ? String(localized: "The left earbud lasts \(percent) % less than the right one. Its battery may be weaker.")
            : String(localized: "The right earbud lasts \(percent) % less than the left one. Its battery may be weaker.")
    }

    private var learningDetail: String {
        let measured = summary?.measuredPercent ?? 0
        return String(localized: "FlyEQ estimates the time left once it has seen your earbuds use about \(BatteryHistory.minPercent) % while you listen (so far \(measured) %). Listen with FlyEQ connected; the app may stay in the background.")
    }

    private var chartSection: some View {
        Section {
            Picker("Range", selection: $range) {
                ForEach(ChartRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            let points = history.chartSamples(since: Date.now.timeIntervalSince1970 - range.seconds)
            if points.count < 2 {
                Text("No battery readings in this period.")
                    .font(.app(.callout))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                LevelChart(points: points, since: Date.now.addingTimeInterval(-range.seconds), headphones: model.isHeadphones)
                    .frame(height: 190)
                    .padding(.vertical, 4)
            }
        } header: {
            Text("History")
        }
        .auraRows()
    }

    @ViewBuilder private var healthSection: some View {
        Section {
            ForEach(sides, id: \.self) { side in
                LabeledContent {
                    if let hours = summary?.fullCharge[side] {
                        Text(BatteryFormat.hours(hours)).monospacedDigit()
                    } else {
                        Text("Not yet").foregroundStyle(.secondary)
                    }
                } label: {
                    Text(name(side))
                    if let change = summary?.health[side], let first = summary?.weekly[side]?.first {
                        Text(healthText(change, since: first.time))
                    }
                }
            }
            if let weekly = summary?.weekly, weekly.values.contains(where: { $0.count >= 2 }) {
                HealthChart(weekly: weekly, headphones: model.isHeadphones)
                    .frame(height: 150)
                    .padding(.vertical, 4)
            }
            if let imbalance = summary?.imbalance {
                Label {
                    Text(imbalanceText(imbalance))
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(AppColor.warn)
                }
                .font(.app(.callout))
            }
        } header: {
            Text("A Full Charge")
        } footer: {
            Text("How long a charge lasts in the noise mode you use most. Batteries lose capacity over time; FlyEQ compares the latest week with the first one it measured (from two weeks on).")
        }
        .auraRows()
    }

    /// Compared with the first week FlyEQ measured, not with new earbuds: the date says which week that was.
    private func healthText(_ change: Double, since time: Double) -> String {
        let percent = Int((abs(change) * 100).rounded())
        let week = Date(timeIntervalSince1970: time).formatted(.dateTime.day().month())
        if percent < 3 { return String(localized: "Unchanged since the week of \(week)") }
        return change < 0
            ? String(localized: "\(percent) % less than in the week of \(week)")
            : String(localized: "\(percent) % more than in the week of \(week)")
    }

    private var cyclesSection: some View {
        Section {
            ForEach(model.isHeadphones ? sides : BatteryHistory.Side.allCases, id: \.self) { side in
                LabeledContent(name(side)) {
                    Text((summary?.cycles[side] ?? 0).formatted(.number.precision(.fractionLength(1))))
                        .monospacedDigit()
                }
            }
        } header: {
            Text("Charge Cycles")
        } footer: {
            if let first = summary?.firstSample {
                Text("Since \(first.formatted(date: .abbreviated, time: .omitted)). One cycle is 100 % charged, in any number of steps.")
            }
        }
        .auraRows()
    }
}

private enum BatteryColor {
    /// Left, right, case.
    static let all = [AppColor.accent, Color(red: 0.62, green: 0.42, blue: 0.95), Color.secondary]
}

/// Left, right and case over time (headphones: their one battery).
private struct LevelChart: View {
    let points: [BatterySample]
    /// The start of the chosen range: the time axis always spans the whole range up to now.
    let since: Date
    let headphones: Bool

    var body: some View {
        Chart {
            ForEach(series, id: \.key) { s in
                ForEach(s.values, id: \.time) { v in
                    LineMark(x: .value("Time", Date(timeIntervalSince1970: v.time)), y: .value("Level", v.level),
                             series: .value("Stretch", s.key))
                        .foregroundStyle(by: .value("Earbud", s.name))
                        .lineStyle(s.dashed ? StrokeStyle(lineWidth: 1.5, dash: [3, 3]) : StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartXScale(domain: since...Date.now)
        .chartYScale(domain: 0...100)
        .chartYAxis { AxisMarks(values: [0, 50, 100]) { value in AxisGridLine(); AxisValueLabel { Text("\(value.as(Int.self) ?? 0) %") } } }
        .chartForegroundStyleScale(domain: headphones ? [BatteryFormat.side(.right)] : BatteryHistory.Side.allCases.map(BatteryFormat.side),
                                   range: headphones ? [AppColor.accent] : BatteryColor.all)
        .chartLegend(headphones ? .hidden : .visible)
        .chartLegend(position: .bottom)
    }

    private struct Series { var name: String; var key: String; var dashed: Bool; var values: [(time: Double, level: Int)] }

    /// One line per side and stretch: a gap longer than the log's limit (not connected) breaks the line instead of
    /// joining two sessions with a slope.
    private var series: [Series] {
        var out: [Series] = []
        for side in headphones ? [BatteryHistory.Side.right] : [.left, .right, .case] {
            var part: [(time: Double, level: Int)] = []
            var index = 0
            func flush() {
                if !part.isEmpty {
                    out.append(Series(name: BatteryFormat.side(side), key: "\(side.rawValue)-\(index)", dashed: side == .case, values: part))
                }
                part = []
                index += 1
            }
            for p in points {
                guard let level = p.level(side) else { flush(); continue }
                if let last = part.last, p.time - last.time > BatteryHistory.maxGap * 2 { flush() }
                part.append((p.time, level))
            }
            flush()
        }
        return out
    }
}

/// A full charge per week, both sides.
private struct HealthChart: View {
    let weekly: [BatteryHistory.Side: [(time: Double, hours: Double)]]
    let headphones: Bool

    var body: some View {
        Chart {
            ForEach(headphones ? [BatteryHistory.Side.right] : [.left, .right], id: \.self) { side in
                ForEach(weekly[side] ?? [], id: \.time) { w in
                    LineMark(x: .value("Week", Date(timeIntervalSince1970: w.time)), y: .value("Hours", w.hours),
                             series: .value("Earbud", BatteryFormat.side(side)))
                        .foregroundStyle(by: .value("Earbud", BatteryFormat.side(side)))
                        .symbol(.circle)
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: true))
        .chartYAxis { AxisMarks { value in AxisGridLine(); AxisValueLabel { Text("\((value.as(Double.self) ?? 0).formatted(.number.precision(.fractionLength(0)))) h") } } }
        .chartForegroundStyleScale(domain: (headphones ? [BatteryHistory.Side.right] : [.left, .right]).map(BatteryFormat.side),
                                   range: headphones ? [AppColor.accent] : Array(BatteryColor.all.prefix(2)))
        .chartLegend(headphones ? .hidden : .visible)
        .chartLegend(position: .bottom)
    }
}
