import SwiftUI
import Charts
import ASOKit

/// Top-chart rank history for one app: hour-by-hour movement over the last 24–72 hours
/// or 7 days, and daily / weekly movement over 30 days, 90 days and a year, in the
/// overall chart and in the app's own category.
struct ChartRanksSection: View {
    static let graphAnchor = "chart-ranks-controls"
    @Environment(AppModel.self) private var model
    let app: TrackedApp

    @State private var kind: ChartKind?
    @State private var loading = false
    @State private var error: String?
    @State private var selectedDate: Date?
    @State private var showAllRows = false

    private var chart: ChartKind { kind ?? app.defaultChartKind }
    private var history: ChartRankHistory? { model.cachedChartHistory(app, kind: chart, range: range) }
    private var bucket: ChartBucket { range.bucket }
    private var range: ChartRange { model.rankRange }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            controls.id(Self.graphAnchor)
            if let error, history == nil {
                ErrorNote(message: error) { Task { await load() } }
            }
            kpis
            chartCard
            tableCard
            footer
        }
        .task(id: "\(chart.rawValue)-\(range.rawValue)-\(model.chartDevice.rawValue)") {
            selectedDate = nil
            showAllRows = false
            await load()
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            try await model.loadChartHistory(app, kind: chart, range: range)
            error = nil
        } catch where error.isCancellation {
        } catch {
            self.error = "Couldn't load chart history. \(error.localizedDescription)"
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Time range", selection: Binding(get: { model.rankRange }, set: { model.rankRange = $0 })) {
                ForEach(ChartRange.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: DS.minTouch)
            .accessibilityIdentifier("chart-range")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ChartKind.allCases) { k in
                        Chip(title: "Top \(k.title)", isSelected: chart == k) { kind = k }
                    }
                    Divider().frame(height: 24)
                    ForEach(ChartDevice.allCases) { d in
                        Chip(title: d.title, isSelected: model.chartDevice == d) { model.chartDevice = d }
                            .accessibilityIdentifier("chart-device-\(d.rawValue)")
                    }
                    if loading { ProgressView().controlSize(.small).padding(.leading, 4) }
                }
            }
        }
    }

    // MARK: KPIs

    private var kpis: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            KPITile(label: "\(model.chartDevice.title) · Top \(chart.title)", value: rankText(category: false), delta: history?.windowChange(category: false),
                    footnote: footnote(category: false), systemImage: "chart.line.uptrend.xyaxis")
            KPITile(label: app.categoryName, value: rankText(category: true), delta: history?.windowChange(category: true),
                    footnote: footnote(category: true), systemImage: "square.grid.2x2", tint: DS.series[1])
            KPITile(label: "Best overall", value: history?.best(category: false).map { "#\($0)" } ?? "—",
                    footnote: range.periodLabel, systemImage: "trophy", tint: DS.gold)
            KPITile(label: "Best in category", value: history?.best(category: true).map { "#\($0)" } ?? "—",
                    footnote: range.periodLabel, systemImage: "rosette", tint: DS.positive)
        }
    }

    private func rankText(category: Bool) -> String {
        guard let history else { return "—" }
        if let r = history.current(category: category) { return "#\(r)" }
        return history.isUnranked(category: category) ? "\(chart.depth)+" : "—"
    }

    private func footnote(category: Bool) -> String {
        guard let history else { return "Loading…" }
        if history.current(category: category) != nil {
            return history.windowChange(category: category) == nil ? "now" : "over \(range.title)"
        }
        return history.isUnranked(category: category) ? "not in top \(chart.depth)" : "no samples yet"
    }

    // MARK: Chart

    private struct Plot: Identifiable {
        let id: String
        let t: Date
        let rank: Double
        let series: String
    }

    private var plots: [Plot] {
        guard let history else { return [] }
        let overall = history.overall.map { Plot(id: "o\($0.id)", t: $0.t, rank: $0.value(for: range), series: "Overall") }
        let category = history.category.map { Plot(id: "c\($0.id)", t: $0.t, rank: $0.value(for: range), series: app.categoryName) }
        return overall + category
    }

    /// Hourly windows always show the full window; longer windows start where history starts.
    private var xDomain: ClosedRange<Date> {
        let now = Date()
        let windowStart = now.addingTimeInterval(-range.span)
        let pad: TimeInterval
        let lo: Date
        switch bucket {
        case .hour:
            pad = 1800
            lo = windowStart
        case .day, .week:
            pad = bucket == .day ? 43_200 : 3 * 86_400
            let first = plots.map(\.t).min() ?? now
            let minimum: TimeInterval = bucket == .day ? 7 * 86_400 : 8 * 7 * 86_400
            lo = max(windowStart, min(first, now.addingTimeInterval(-minimum)))
        }
        return lo.addingTimeInterval(-pad)...now.addingTimeInterval(pad)
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("\(range.resolutionTitle) movement · \(range.title)",
                         subtitle: "Top \(chart.title) · \(app.storefront.flag) \(app.storefront.name) · \(range.periodLabel)")
            let data = plots
            if data.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line").font(.title).foregroundStyle(DS.textTertiary)
                    Text(emptyMessage).font(.subheadline).foregroundStyle(DS.textSecondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                Chart {
                    ForEach(data) { p in
                        LineMark(x: .value("Time", p.t), y: .value("Rank", p.rank))
                            .foregroundStyle(by: .value("Chart", p.series))
                            .interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                        PointMark(x: .value("Time", p.t), y: .value("Rank", p.rank))
                            .foregroundStyle(by: .value("Chart", p.series))
                            .symbolSize(data.count <= 6 ? 70 : (data.count > 200 ? 0 : 16))
                    }
                    if let row = selectedRow {
                        RuleMark(x: .value("Selected", row.t))
                            .foregroundStyle(DS.textTertiary.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                selectionCallout(row)
                            }
                    }
                }
                .chartForegroundStyleScale(["Overall": DS.accent, app.categoryName: DS.series[1]])
                .chartYScale(domain: yDomain(data), range: .plotDimension(padding: 8))
                .chartYAxis {
                    AxisMarks(position: .leading, values: yTicks(data)) { v in
                        AxisGridLine()
                        AxisValueLabel { if let r = v.as(Double.self) { Text("#\(Int(r))") } }
                    }
                }
                .chartXScale(domain: xDomain)
                .chartXAxis { xAxis }
                .chartXSelection(value: $selectedDate)
                .chartLegend(position: .top, alignment: .leading)
                .padding(.top, selectedRow == nil ? 0 : 44)
                .frame(height: (DS.isMac ? 280 : 230) + (selectedRow == nil ? 0 : 44))
                .accessibilityIdentifier("chart-rank-graph")
                Label(DS.isMac ? "Hover or drag across the chart to read the rank at any point." : "Touch and drag across the chart to read the rank at any point.",
                      systemImage: "hand.point.up.left")
                    .font(.footnote).foregroundStyle(DS.textTertiary)
            }
        }
        .card()
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: xTicks) { _ in
            AxisGridLine()
            AxisValueLabel(format: axisFormat, collisionResolution: .greedy)
        }
    }

    /// Tick dates inside the window, kept clear of the right edge so labels aren't clipped.
    private var xTicks: [Date] {
        let cal = Calendar.current
        let domain = xDomain
        let (component, step): (Calendar.Component, Int) = {
            switch range {
            case .h24: return (.hour, DS.isMac ? 3 : 6)
            case .h48: return (.hour, DS.isMac ? 6 : 12)
            case .h72: return (.day, 1)
            case .d7: return (.day, DS.isMac ? 1 : 2)
            case .d30: return (.day, 7)
            case .d90: return (.month, 1)
            case .y1: return (.month, DS.isMac ? 1 : 2)
            }
        }()
        var start = cal.dateInterval(of: component == .month ? .month : (component == .day ? .day : .hour), for: domain.lowerBound)?.start ?? domain.lowerBound
        if component == .hour {
            let h = cal.component(.hour, from: start)
            start = cal.date(byAdding: .hour, value: (step - h % step) % step, to: start) ?? start
        }
        let edge = domain.upperBound.addingTimeInterval(-(domain.upperBound.timeIntervalSince(domain.lowerBound)) * 0.07)
        var ticks: [Date] = []
        var t = start
        while t <= edge {
            if t >= domain.lowerBound { ticks.append(t) }
            guard let next = cal.date(byAdding: component, value: step, to: t) else { break }
            t = next
        }
        return ticks
    }

    /// Reversed rank domain so #1 sits at the top.
    private func yDomain(_ data: [Plot]) -> [Double] {
        let top = yTicks(data)
        return [top.last ?? 10, 1]
    }

    /// Rank ticks that start at #1, never #0.
    private func yTicks(_ data: [Plot]) -> [Double] {
        let maxRank = data.map(\.rank).max() ?? 10
        let steps: [Double] = [1, 2, 5, 10, 20, 25, 50]
        let step = steps.first { maxRank / $0 <= 5 } ?? 50
        var ticks: [Double] = [1]
        var v = step
        while v <= maxRank + step {
            if v > 1 { ticks.append(v) }
            v += step
        }
        return ticks
    }

    private var axisFormat: Date.FormatStyle {
        switch range {
        case .h24, .h48: return .dateTime.hour()
        case .h72, .d7: return .dateTime.weekday(.abbreviated).day()
        case .d30, .d90: return .dateTime.month(.abbreviated).day()
        case .y1: return .dateTime.month(.abbreviated)
        }
    }

    private var selectedRow: Row? {
        guard let selectedDate else { return nil }
        return rows.min { abs($0.t.timeIntervalSince(selectedDate)) < abs($1.t.timeIntervalSince(selectedDate)) }
    }

    private func selectionCallout(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label(row.t, long: true)).font(.caption.weight(.semibold)).foregroundStyle(DS.text)
            HStack(spacing: 10) {
                calloutValue("Overall", row.overall, color: DS.accent)
                calloutValue(app.categoryName, row.category, color: DS.series[1])
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(DS.cardRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DS.border))
    }

    private func calloutValue(_ title: String, _ p: ChartRankPoint?, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).font(.caption2).foregroundStyle(DS.textSecondary).lineLimit(1)
            Text(p.map { rankLabel($0) } ?? "\(chart.depth)+").font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(DS.text)
        }
    }

    private func rankLabel(_ p: ChartRankPoint) -> String {
        bucket == .hour ? "#\(p.latest)" : String(format: "#%.0f", p.average)
    }

    private var emptyMessage: String {
        guard let history else { return loading ? "Loading chart history…" : "No chart history yet." }
        if history.lastSampledAt == nil { return "Sampling has started. The first hourly snapshot appears within the hour." }
        return "\(app.name) isn't in the top \(chart.depth) \(chart.title.lowercased()) apps overall or in \(app.categoryName) in the \(range.periodLabel). It's checked every hour."
    }

    // MARK: Table

    private struct Row: Identifiable {
        let t: Date
        var overall: ChartRankPoint?
        var category: ChartRankPoint?
        var id: Date { t }
    }

    private var rows: [Row] {
        guard let history else { return [] }
        var map: [Date: Row] = [:]
        for p in history.overall { map[p.t, default: Row(t: p.t)].overall = p }
        for p in history.category { map[p.t, default: Row(t: p.t)].category = p }
        return map.values.sorted { $0.t > $1.t }
    }

    @ViewBuilder private var tableCard: some View {
        let all = rows
        if !all.isEmpty {
            let limit = 12
            let shown = showAllRows ? all : Array(all.prefix(limit))
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle(bucket == .hour ? "Hour by hour" : (bucket == .day ? "Day by day" : "Week by week"),
                             subtitle: "\(all.count) \(bucket.noun)\(all.count == 1 ? "" : "s") with data · \(range.periodLabel)")
                    .padding(.bottom, 10)
                HStack {
                    Text(bucket == .hour ? "Hour" : (bucket == .day ? "Day" : "Week of")).frame(maxWidth: .infinity, alignment: .leading)
                    Text("Overall").frame(width: 92, alignment: .trailing)
                    Text(app.categoryName).lineLimit(1).frame(width: 100, alignment: .trailing)
                }
                .font(.dsLabel).foregroundStyle(DS.textTertiary)
                .padding(.vertical, 6)
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, row in
                    let older = i + 1 < all.count ? all[i + 1] : nil
                    Divider()
                    HStack {
                        Text(label(row.t, long: false)).font(.subheadline).foregroundStyle(DS.text).frame(maxWidth: .infinity, alignment: .leading)
                        cell(row.overall, previous: older?.overall).frame(width: 92, alignment: .trailing)
                        cell(row.category, previous: older?.category).frame(width: 100, alignment: .trailing)
                    }
                    .frame(minHeight: DS.minTouch)
                }
                if all.count > limit {
                    Divider()
                    Button(showAllRows ? "Show fewer" : "Show all \(all.count) \(bucket.noun)s") {
                        withAnimation { showAllRows.toggle() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: DS.minTouch)
                }
            }
            .card()
        }
    }

    private func label(_ t: Date, long: Bool) -> String {
        switch bucket {
        case .hour:
            return long ? t.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
                        : t.formatted(.dateTime.weekday(.abbreviated).day().hour())
        case .day: return t.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        case .week: return (long ? "Week of " : "") + t.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    @ViewBuilder private func cell(_ p: ChartRankPoint?, previous: ChartRankPoint?) -> some View {
        if let p {
            HStack(spacing: 4) {
                if let previous, previous.latest != p.latest {
                    DeltaBadge(delta: previous.latest - p.latest)
                }
                Text(rankLabel(p))
                    .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(DS.rankColor(p.latest))
            }
        } else {
            Text("—").font(.subheadline).foregroundStyle(DS.textTertiary)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { chartButtons }
                VStack(alignment: .leading, spacing: 10) { chartButtons }
            }
            if let history {
                Text(sampleNote(history)).font(.footnote).foregroundStyle(DS.textTertiary)
            }
            Text(bucket == .hour ? "Each point is the rank at that hour's sample."
                                 : "Each point is the average rank across that \(bucket.noun)'s hourly samples; the table shows the same.")
                .font(.footnote).foregroundStyle(DS.textTertiary)
        }
    }

    @ViewBuilder private var chartButtons: some View {
        Button {
            model.showChart(chart, categoryId: app.genreId, country: app.country)
        } label: { Label("Open \(app.categoryName) chart", systemImage: "list.number") }
            .buttonStyle(PrimaryButtonStyle(fullWidth: false, prominent: false))
        Button {
            model.showChart(chart, categoryId: nil, country: app.country)
        } label: { Label("Overall chart", systemImage: "chart.bar") }
            .buttonStyle(PrimaryButtonStyle(fullWidth: false, prominent: false))
    }

    private func sampleNote(_ h: ChartRankHistory) -> String {
        var parts: [String] = []
        if let since = h.watchingSince { parts.append("Sampled hourly since \(since.formatted(date: .abbreviated, time: .shortened))") }
        if let last = h.lastSampledAt { parts.append("last sample \(last.relative)") }
        parts.append("Apple doesn't publish chart history, so longer ranges fill in as samples build up.")
        return parts.joined(separator: " · ")
    }
}
