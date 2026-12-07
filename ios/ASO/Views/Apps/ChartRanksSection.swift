import SwiftUI
import Charts
import ASOKit

/// Top-chart rank history for one app: hourly / daily / weekly movement in the
/// overall chart and in the app's own category.
struct ChartRanksSection: View {
    static let graphAnchor = "chart-ranks-controls"
    @Environment(AppModel.self) private var model
    let app: TrackedApp

    @State private var range: ChartRange = .hour
    @State private var kind: ChartKind?
    @State private var loading = false
    @State private var error: String?

    private var chart: ChartKind { kind ?? app.defaultChartKind }
    private var history: ChartRankHistory? { model.cachedChartHistory(app, kind: chart, range: range) }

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
        .task(id: "\(chart.rawValue)-\(range.rawValue)") { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            try await model.loadChartHistory(app, kind: chart, range: range)
            error = nil
        } catch {
            self.error = "Couldn't load chart history. \(error.localizedDescription)"
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Resolution", selection: $range) {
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
                    if loading { ProgressView().controlSize(.small).padding(.leading, 4) }
                }
            }
        }
    }

    // MARK: KPIs

    private var kpis: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            KPITile(label: "Overall · Top \(chart.title)", value: rankText(category: false), delta: history?.change(category: false),
                    footnote: footnote(category: false), systemImage: "chart.line.uptrend.xyaxis")
            KPITile(label: app.categoryName, value: rankText(category: true), delta: history?.change(category: true),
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
        return history.isUnranked(category: category) ? "200+" : "—"
    }

    private func footnote(category: Bool) -> String {
        guard let history else { return "Loading…" }
        if history.current(category: category) != nil { return range == .hour ? "vs previous hour" : (range == .day ? "vs previous day" : "vs previous week") }
        return history.isUnranked(category: category) ? "not in top 200" : "no samples yet"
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

    private var xDomain: ClosedRange<Date> {
        let now = Date()
        let dates = plots.map(\.t)
        let minSpan: TimeInterval = range == .hour ? 12 * 3600 : (range == .day ? 7 * 86_400 : 8 * 7 * 86_400)
        let lo = min(dates.min() ?? now, now.addingTimeInterval(-minSpan))
        let pad: TimeInterval = range == .hour ? 1800 : (range == .day ? 43_200 : 3 * 86_400)
        let hi = max(dates.max() ?? now, now)
        return lo.addingTimeInterval(-pad)...hi.addingTimeInterval(pad)
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("\(range.title) movement", subtitle: "Top \(chart.title) · \(app.storefront.flag) \(app.storefront.name) · \(range.periodLabel)")
            let data = plots
            if data.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line").font(.title).foregroundStyle(DS.textTertiary)
                    Text(emptyMessage).font(.subheadline).foregroundStyle(DS.textSecondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                Chart(data) { p in
                    LineMark(x: .value("Time", p.t), y: .value("Rank", p.rank))
                        .foregroundStyle(by: .value("Chart", p.series))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                    PointMark(x: .value("Time", p.t), y: .value("Rank", p.rank))
                        .foregroundStyle(by: .value("Chart", p.series))
                        .symbolSize(data.count <= 4 ? 70 : 18)
                }
                .chartForegroundStyleScale(["Overall": DS.accent, app.categoryName: DS.series[1]])
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartYAxis {
                    AxisMarks(position: .leading) { v in
                        AxisGridLine()
                        AxisValueLabel { if let r = v.as(Double.self) { Text("#\(Int(r))") } }
                    }
                }
                .chartXScale(domain: xDomain)
                .chartXAxis { xAxis }
                .chartLegend(position: .top, alignment: .leading)
                .frame(height: DS.isMac ? 280 : 230)
                .accessibilityIdentifier("chart-rank-graph")
            }
        }
        .card()
    }

    private var xAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: DS.isMac ? 8 : 5)) { _ in
            AxisGridLine()
            AxisValueLabel(format: range == .hour ? Date.FormatStyle.dateTime.hour() : Date.FormatStyle.dateTime.month(.abbreviated).day())
        }
    }

    private var emptyMessage: String {
        guard let history else { return loading ? "Loading chart history…" : "No chart history yet." }
        if history.lastSampledAt == nil { return "Sampling has started. The first hourly snapshot appears within the hour." }
        return "\(app.name) isn't in the top 200 \(chart.title.lowercased()) apps overall or in \(app.categoryName) right now. It's checked every hour."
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
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle(range == .hour ? "Hour by hour" : (range == .day ? "Day by day" : "Week by week"))
                    .padding(.bottom, 10)
                HStack {
                    Text(range == .hour ? "Hour" : (range == .day ? "Day" : "Week of")).frame(maxWidth: .infinity, alignment: .leading)
                    Text("Overall").frame(width: 84, alignment: .trailing)
                    Text(app.categoryName).lineLimit(1).frame(width: 96, alignment: .trailing)
                }
                .font(.dsLabel).foregroundStyle(DS.textTertiary)
                .padding(.vertical, 6)
                let shown = Array(all.prefix(range == .hour ? 24 : 30))
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, row in
                    Divider()
                    HStack {
                        Text(label(row.t)).font(.subheadline).foregroundStyle(DS.text).frame(maxWidth: .infinity, alignment: .leading)
                        cell(row.overall, previous: i + 1 < shown.count ? shown[i + 1].overall : nil).frame(width: 84, alignment: .trailing)
                        cell(row.category, previous: i + 1 < shown.count ? shown[i + 1].category : nil).frame(width: 96, alignment: .trailing)
                    }
                    .frame(minHeight: DS.minTouch)
                }
            }
            .card()
        }
    }

    private func label(_ t: Date) -> String {
        switch range {
        case .hour: return t.formatted(.dateTime.weekday(.abbreviated).hour())
        case .day: return t.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        case .week: return t.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    @ViewBuilder private func cell(_ p: ChartRankPoint?, previous: ChartRankPoint?) -> some View {
        if let p {
            HStack(spacing: 4) {
                if let previous, previous.latest != p.latest {
                    DeltaBadge(delta: previous.latest - p.latest)
                }
                Text(range == .hour ? "#\(p.latest)" : String(format: "#%.0f", p.average))
                    .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(DS.rankColor(p.latest))
            }
        } else {
            Text("—").font(.subheadline).foregroundStyle(DS.textTertiary)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    model.showChart(chart, categoryId: app.genreId, country: app.country)
                } label: { Label("Open \(app.categoryName) chart", systemImage: "list.number") }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: false, prominent: false))
                Button {
                    model.showChart(chart, categoryId: nil, country: app.country)
                } label: { Label("Overall chart", systemImage: "chart.bar") }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: false, prominent: false))
            }
            if let history {
                Text(sampleNote(history)).font(.footnote).foregroundStyle(DS.textTertiary)
            }
            Text(range == .hour ? "Hourly points show the rank at each sample." : "\(range.title) points show the average rank across that period's hourly samples.")
                .font(.footnote).foregroundStyle(DS.textTertiary)
        }
    }

    private func sampleNote(_ h: ChartRankHistory) -> String {
        var parts: [String] = []
        if let since = h.watchingSince { parts.append("Sampled hourly since \(since.formatted(date: .abbreviated, time: .shortened))") }
        if let last = h.lastSampledAt { parts.append("last sample \(last.relative)") }
        parts.append("Apple doesn't publish chart history, so it builds from the first sample.")
        return parts.joined(separator: " · ")
    }
}
