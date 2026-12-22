import SwiftUI
import Charts
import ASOKit

/// "Where you rank": one sentence, Day / Week / Month, and two lines — the app's
/// category (solid orange) and the overall chart (dashed blue). #1 is at the top.
struct RankSummaryCard: View {
    enum Period: String, CaseIterable, Identifiable {
        case day = "Day", week = "Week", month = "Month"
        var id: String { rawValue }
        var range: ChartRange {
            switch self { case .day: return .h24; case .week: return .d7; case .month: return .d30 }
        }
        init(range: ChartRange) {
            switch range {
            case .h24, .h48, .h72: self = .day
            case .d7: self = .week
            default: self = .month
            }
        }
    }

    @Environment(AppModel.self) private var model
    let app: TrackedApp
    let kind: ChartKind
    @State private var loading = false
    @State private var error: String?

    private var period: Period { Period(range: model.rankRange) }
    private var range: ChartRange { period.range }
    private var history: ChartRankHistory? { model.cachedChartHistory(app, kind: kind, range: range) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading("Where you rank", subtitle: "Top \(kind.title) · \(model.chartDevice.title) · \(app.storefront.name)")
            Text(sentence)
                .font(.body).foregroundStyle(DS.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("rankSentence")
            Picker("Time period", selection: Binding(get: { period }, set: { model.rankRange = $0.range })) {
                ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .frame(minHeight: DS.minTouch)
            .accessibilityIdentifier("rankPeriod")

            if let error, history == nil {
                ErrorNote(message: error) { Task { await load() } }
            }
            graph
            legend
            MoreLink(title: "See full history") { model.open(.appTab(app.persistentModelID, .rankings)) }
                .accessibilityIdentifier("fullHistory")
        }
        .card(padding: 18)
        .task(id: "\(kind.rawValue)-\(range.rawValue)-\(app.appId)-\(model.chartDevice.rawValue)") { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            try await model.loadChartHistory(app, kind: kind, range: range)
            error = nil
        } catch {
            self.error = "Couldn't load chart positions. Check your connection and try again."
        }
    }

    // MARK: Words

    private var sentence: String {
        guard let h = history else { return loading ? "Checking where \(app.name) ranks…" : "Chart positions aren't available yet." }
        let cat = h.current(category: true), all = h.current(category: false)
        if cat == nil && all == nil {
            if h.lastSampledAt == nil { return "We've started checking the charts every hour. The first result appears within the hour." }
            return "\(app.name) isn't in the top \(kind.depth) \(kind.title.lowercased()) apps right now, overall or in \(app.categoryName). We check every hour."
        }
        var first: String
        switch (cat, all) {
        case let (c?, a?): first = "You're #\(c) in \(app.categoryName) and #\(a) overall in Top \(kind.title)."
        case let (c?, nil): first = "You're #\(c) in \(app.categoryName) in Top \(kind.title). You're not in the overall top \(kind.depth)."
        case let (nil, a?): first = "You're #\(a) overall in Top \(kind.title)."
        default: first = ""
        }
        let delta = cat != nil ? h.windowChange(category: true) : h.windowChange(category: false)
        let scope = cat != nil ? " in \(app.categoryName)" : " overall"
        if let words = RankWords.change(delta) {
            first += " \(words)\(scope) in the \(range.periodLabel)."
        } else {
            first += " No change in the \(range.periodLabel)."
        }
        return first
    }

    // MARK: Graph

    private struct Plot: Identifiable {
        let id: String
        let t: Date
        let rank: Double
        let series: String
    }

    private var categorySeries: String { app.categoryName }

    private var plots: [Plot] {
        guard let h = history else { return [] }
        let c = h.category.map { Plot(id: "c\($0.id)", t: $0.t, rank: $0.value(for: range), series: categorySeries) }
        let o = h.overall.map { Plot(id: "o\($0.id)", t: $0.t, rank: $0.value(for: range), series: "Overall") }
        return c + o
    }

    @ViewBuilder private var graph: some View {
        let data = plots
        if data.isEmpty {
            VStack(spacing: 10) {
                if loading { ProgressView() } else {
                    Image(systemName: "chart.xyaxis.line").font(.title).foregroundStyle(DS.textTertiary).accessibilityHidden(true)
                }
                Text(loading ? "Loading…" : "The graph fills in as hourly checks build up.")
                    .font(.subheadline).foregroundStyle(DS.textSecondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            let ticks = yTicks(data)
            Chart(data) { p in
                LineMark(x: .value("Time", p.t), y: .value("Rank", p.rank), series: .value("Chart", p.series))
                    .foregroundStyle(p.series == "Overall" ? DS.accent : DS.categoryLine)
                    .lineStyle(p.series == "Overall" ? StrokeStyle(lineWidth: 2.5, dash: [6, 4]) : StrokeStyle(lineWidth: 3))
                    .interpolationMethod(.monotone)
                if data.count <= 8 {
                    PointMark(x: .value("Time", p.t), y: .value("Rank", p.rank))
                        .foregroundStyle(p.series == "Overall" ? DS.accent : DS.categoryLine)
                        .symbolSize(50)
                }
            }
            .chartYScale(domain: [ticks.last ?? 10, 1], range: .plotDimension(padding: 10))
            .chartYAxis {
                AxisMarks(position: .leading, values: ticks) { v in
                    AxisGridLine()
                    AxisValueLabel { if let r = v.as(Double.self) { Text("#\(Int(r))").font(.caption) } }
                }
            }
            .chartXScale(domain: xDomain)
            .chartXAxis {
                AxisMarks(values: xTicks) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: xFormat, collisionResolution: .greedy)
                }
            }
            .chartLegend(.hidden)
            .frame(height: DS.isMac ? 240 : 200)
            .accessibilityLabel("Rank graph")
            .accessibilityValue(sentence)
            .accessibilityIdentifier("rankGraph")
        }
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { legendItems }
            VStack(alignment: .leading, spacing: 8) { legendItems }
        }
    }

    @ViewBuilder private var legendItems: some View {
        legendItem(color: DS.categoryLine, dashed: false, title: app.categoryName, rank: history?.current(category: true))
        legendItem(color: DS.accent, dashed: true, title: "Overall", rank: history?.current(category: false))
    }

    private func legendItem(color: Color, dashed: Bool, title: String, rank: Int?) -> some View {
        HStack(spacing: 8) {
            Canvas { ctx, size in
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height / 2))
                path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: dashed ? [5, 4] : []))
            }
            .frame(width: 26, height: 10)
            .accessibilityHidden(true)
            Text(title).font(.subheadline).foregroundStyle(DS.textSecondary)
            Text(rank.map { "#\($0)" } ?? "\(kind.depth)+").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(DS.text)
        }
        .accessibilityElement(children: .combine)
    }

    /// The chosen window, but starting where the samples start (with a sensible minimum),
    /// so a few hours of history still fill the graph.
    private var xDomain: ClosedRange<Date> {
        let now = Date()
        let minimum: TimeInterval
        switch period {
        case .day: minimum = 6 * 3600
        case .week: minimum = 2 * 86_400
        case .month: minimum = 7 * 86_400
        }
        let first = plots.map(\.t).min() ?? now.addingTimeInterval(-range.span)
        let lo = max(now.addingTimeInterval(-range.span), min(first, now.addingTimeInterval(-minimum)))
        let pad = (now.timeIntervalSince(lo)) * 0.04
        return lo.addingTimeInterval(-pad)...now.addingTimeInterval(pad)
    }

    private var xTicks: [Date] {
        let cal = Calendar.current
        let domain = xDomain
        let hours = domain.upperBound.timeIntervalSince(domain.lowerBound) / 3600
        let (component, step): (Calendar.Component, Int) = {
            if hours <= 30 {
                let h = [1, 2, 3, 6].first { hours / Double($0) <= 5 } ?? 6
                return (.hour, h)
            }
            let days = hours / 24
            let d = [1, 2, 7].first { days / Double($0) <= (DS.isMac ? 8 : 5) } ?? 7
            return (.day, d)
        }()
        var t = cal.dateInterval(of: component == .hour ? .hour : .day, for: domain.lowerBound)?.start ?? domain.lowerBound
        if component == .hour {
            let h = cal.component(.hour, from: t)
            t = cal.date(byAdding: .hour, value: (step - h % step) % step, to: t) ?? t
        }
        let edge = domain.upperBound.addingTimeInterval(-domain.upperBound.timeIntervalSince(domain.lowerBound) * 0.08)
        var ticks: [Date] = []
        while t <= edge {
            if t >= domain.lowerBound { ticks.append(t) }
            guard let next = cal.date(byAdding: component, value: step, to: t) else { break }
            t = next
        }
        return ticks
    }

    private var xFormat: Date.FormatStyle {
        let hours = xDomain.upperBound.timeIntervalSince(xDomain.lowerBound) / 3600
        if hours <= 30 { return .dateTime.hour() }
        return period == .month && hours > 24 * 9 ? .dateTime.month(.abbreviated).day() : .dateTime.weekday(.abbreviated).day()
    }

    /// Rank ticks that start at #1.
    private func yTicks(_ data: [Plot]) -> [Double] {
        let maxRank = data.map(\.rank).max() ?? 10
        let steps: [Double] = [1, 2, 5, 10, 20, 25, 50]
        let step = steps.first { maxRank / $0 <= 4 } ?? 50
        var ticks: [Double] = [1]
        var v = step
        while v <= maxRank + step {
            if v > 1 { ticks.append(v) }
            v += step
        }
        return ticks
    }
}
