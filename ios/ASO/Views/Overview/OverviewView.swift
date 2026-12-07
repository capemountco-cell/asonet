import SwiftUI
import SwiftData
import Charts
import ASOKit

/// Portfolio dashboard: KPIs, visibility trend, movers, apps and next keywords to target.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if apps.isEmpty {
                    emptyState
                } else {
                    if let error = model.lastError, !model.isRefreshingAny {
                        ErrorNote(message: error) { Task { await model.refreshAll() } }
                    }
                    kpis
                    trendCard
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 16, alignment: .top)], spacing: 16) {
                        moversCard
                        opportunitiesCard
                    }
                    ChartPositionsCard(apps: apps)
                    appsCard
                }
            }
            .padding(DS.gutter)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .canvasBackground()
        .navigationTitle("Overview")
        .largeTitle()
        .refreshable { await model.refreshAll() }
        .toolbar { toolbar }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { Task { await model.refreshAll() } } label: {
                Label("Refresh ranks", systemImage: "arrow.clockwise")
            }
            .disabled(model.isRefreshingAny || apps.isEmpty)
            Button { model.showAddApp = true } label: { Label("Track app", systemImage: "plus") }
            #if os(iOS)
            Button { model.showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            #endif
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.subheadline.weight(.medium)).foregroundStyle(DS.textSecondary)
                Text(statusLine).font(.footnote).foregroundStyle(DS.textTertiary)
            }
            Spacer()
            if model.isRefreshingAny {
                ProgressView().controlSize(.small)
            }
        }
    }

    private var statusLine: String {
        if let p = model.refreshing.values.first {
            return "Checking “\(p.current)” · \(p.done)/\(p.total)"
        }
        let s = Storefront.forCode(model.defaultCountry)
        if let last = apps.compactMap(\.lastRefreshed).max() {
            return "\(s.flag) \(s.name) · ranks updated \(last.relative)"
        }
        return "\(s.flag) \(s.name) App Store"
    }

    // MARK: Empty

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            BrandMark(size: 48)
            Text("Track your first app").font(.title2.weight(.bold)).foregroundStyle(DS.text)
            Text("Add your app (or a competitor's) to start tracking keyword ranks, visibility and reviews. We'll suggest starter keywords from its listing.")
                .font(.body).foregroundStyle(DS.textSecondary)
            Button { model.showAddApp = true } label: { Label("Track an app", systemImage: "plus") }
                .buttonStyle(.primary)
                .accessibilityIdentifier("emptyTrackApp")
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                tip("list.number", "Rank tracking", "Daily positions for every keyword, with history.")
                tip("chart.line.uptrend.xyaxis", "Visibility score", "One number for how findable your app is.")
                tip("magnifyingglass", "Keyword research", "Volume, difficulty and opportunity for any term.")
                tip("text.cursor", "Metadata workbench", "Draft title, subtitle and keywords with live checks.")
            }
        }
        .card(padding: 20)
    }

    private func tip(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(DS.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
                Text(text).font(.footnote).foregroundStyle(DS.textSecondary)
            }
        }
    }

    // MARK: KPIs

    private var kpis: some View {
        let keywords = apps.flatMap(\.keywords)
        let visibility = apps.isEmpty ? 0 : apps.map(\.visibility).reduce(0, +) / Double(apps.count)
        let visDeltas = apps.compactMap(\.visibilityDelta)
        let top10 = keywords.filter { ($0.currentPosition ?? 999) <= 10 }.count
        let prevTop10 = keywords.filter { k in
            guard let prev = k.previousSnapshot else { return (k.currentPosition ?? 999) <= 10 }
            return (prev.position ?? 999) <= 10
        }.count
        let ranked = keywords.filter { $0.currentPosition != nil }
        let avg = ranked.isEmpty ? nil : Double(ranked.compactMap(\.currentPosition).reduce(0, +)) / Double(ranked.count)
        let checked = keywords.contains { $0.lastChecked != nil }

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 12)], spacing: 12) {
            KPITile(label: "Visibility", value: checked ? String(format: "%.1f", visibility) : "—",
                    delta: visDeltas.isEmpty ? nil : visDeltas.reduce(0, +) / visDeltas.count,
                    footnote: "of 100", systemImage: "eye")
            KPITile(label: "Top 10 keywords", value: checked ? "\(top10)" : "—",
                    delta: checked && keywords.contains { $0.previousSnapshot != nil } ? top10 - prevTop10 : nil,
                    footnote: "of \(keywords.count)", systemImage: "trophy", tint: DS.gold)
            KPITile(label: "Ranked in top 200", value: checked ? "\(ranked.count)" : "—",
                    footnote: "of \(keywords.count) tracked", systemImage: "list.number", tint: DS.positive)
            KPITile(label: "Average rank", value: avg.map { String(format: "#%.0f", $0) } ?? "—",
                    footnote: "ranked keywords", systemImage: "chart.bar", tint: DS.series[2])
        }
    }

    // MARK: Trend

    private struct Series: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let points: [ChartPoint]
    }

    private var trendCard: some View {
        let series = apps.map { Series(id: $0.persistentModelID, name: $0.name, points: $0.visibilityPoints) }
        let maxPoints = series.map(\.points.count).max() ?? 0
        return VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Visibility", subtitle: "Traffic-weighted share of top positions, last 30 days")
            if maxPoints == 0 {
                Text("Your trend appears once ranks have been checked.").font(.subheadline).foregroundStyle(DS.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Chart {
                    ForEach(series) { s in
                        ForEach(s.points) { p in
                            LineMark(x: .value("Day", p.date, unit: .day), y: .value("Visibility", p.value))
                                .foregroundStyle(by: .value("App", s.name))
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                            PointMark(x: .value("Day", p.date, unit: .day), y: .value("Visibility", p.value))
                                .foregroundStyle(by: .value("App", s.name))
                                .symbolSize(s.points.count == 1 ? 80 : 18)
                        }
                    }
                }
                .chartForegroundStyleScale(domain: series.map(\.name), range: Array(DS.series.prefix(max(series.count, 1))))
                .chartYScale(domain: 0...max(10, (series.flatMap(\.points).map(\.value).max() ?? 0) * 1.2))
                .chartLegend(series.count > 1 ? .visible : .hidden)
                .chartXScale(domain: ChartDays.domain(series.flatMap(\.points).map(\.date)))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: max(1, (series.flatMap(\.points).count > 14 ? 7 : 2)))) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .frame(height: 200)
                if maxPoints < 2 {
                    Label("The line fills in as ranks are checked on more days.", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(DS.textTertiary)
                }
            }
        }
        .card()
    }

    // MARK: Movers

    private var moversCard: some View {
        let movers = model.movers(limit: 4)
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Top movers", subtitle: "Since the previous day's check")
            if movers.up.isEmpty && movers.down.isEmpty {
                Text("No rank changes yet. Movers show up after checks on two different days.")
                    .font(.subheadline).foregroundStyle(DS.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else {
                ForEach(movers.up + movers.down) { m in
                    Button { model.open(.keyword(m.keyword.persistentModelID), in: .keywords) } label: {
                        HStack(spacing: 10) {
                            AppIcon(url: m.keyword.app?.iconURL, size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.keyword.term).font(.subheadline.weight(.medium)).foregroundStyle(DS.text).lineLimit(1)
                                Text(m.keyword.app?.name ?? "").font(.caption).foregroundStyle(DS.textTertiary).lineLimit(1)
                            }
                            Spacer()
                            RankBadge(position: m.keyword.currentPosition)
                            DeltaBadge(delta: m.change)
                        }
                        .frame(minHeight: DS.minTouch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
    }

    // MARK: Opportunities

    private var opportunitiesCard: some View {
        let picks = apps.flatMap(\.keywords)
            .filter { ($0.currentPosition ?? 999) > 10 && ($0.opportunity ?? 0) > 0 }
            .sorted { ($0.opportunity ?? 0) > ($1.opportunity ?? 0) }
            .prefix(4)
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Keywords to push", subtitle: "High opportunity, not yet in the top 10")
            if picks.isEmpty {
                Text("Scores appear after the first rank check.").font(.subheadline).foregroundStyle(DS.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else {
                ForEach(Array(picks)) { k in
                    Button { model.open(.keyword(k.persistentModelID), in: .keywords) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(k.term).font(.subheadline.weight(.medium)).foregroundStyle(DS.text).lineLimit(1)
                                Text("Vol \(k.volume.map(String.init) ?? "—") · Diff \(k.difficulty.map(String.init) ?? "—")")
                                    .font(.caption).foregroundStyle(DS.textTertiary)
                            }
                            Spacer()
                            RankBadge(position: k.currentPosition)
                            Text("\(k.opportunity ?? 0)").font(.subheadline.weight(.bold)).monospacedDigit()
                                .foregroundStyle(DS.scoreColor(k.opportunity ?? 0))
                                .frame(minWidth: 30, alignment: .trailing)
                        }
                        .frame(minHeight: DS.minTouch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
    }

    // MARK: Apps

    private var appsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle("Your apps") {
                Button("See all") { model.section = .apps; model.sidebarApp = nil }.font(.subheadline.weight(.medium))
            }
            .padding(.bottom, 8)
            ForEach(apps) { app in
                Button { model.openApp(app) } label: { AppSummaryRow(app: app) }
                    .buttonStyle(.plain)
                if app.persistentModelID != apps.last?.persistentModelID { Divider() }
            }
        }
        .card()
    }
}

/// One app with its key numbers and a visibility sparkline.
struct AppSummaryRow: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp

    var body: some View {
        HStack(spacing: 12) {
            AppIcon(url: app.iconURL, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.body.weight(.semibold)).foregroundStyle(DS.text).lineLimit(2)
                if let p = model.refreshing[app.persistentModelID] {
                    ProgressView(value: p.fraction).frame(maxWidth: 160)
                    Text("Checking “\(p.current)”").font(.caption).foregroundStyle(DS.textTertiary).lineLimit(1)
                } else {
                    Text("\(app.storefront.flag) \(app.keywords.count) keywords · \(app.topTenCount) in top 10")
                        .font(.footnote).foregroundStyle(DS.textSecondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if DS.isMac {
                Sparkline(values: app.visibilityPoints.map(\.value))
                    .frame(width: 64, height: 26)
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(app.lastRefreshed == nil ? "—" : String(format: "%.1f", app.visibility))
                    .font(.dsMetric).monospacedDigit().foregroundStyle(DS.text)
                Text("visibility").font(.caption2).foregroundStyle(DS.textTertiary)
            }
            .frame(minWidth: 56, alignment: .trailing)
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(DS.textTertiary)
        }
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Where each tracked app sits in the top charts right now, overall and in its category.
struct ChartPositionsCard: View {
    @Environment(AppModel.self) private var model
    let apps: [TrackedApp]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle("Top chart positions", subtitle: "Overall and in each app's category · sampled hourly")
                .padding(.bottom, 8)
            ForEach(apps) { app in
                Button { model.openApp(app, tab: .rankings) } label: { ChartPositionRow(app: app) }
                    .buttonStyle(.plain)
                if app.persistentModelID != apps.last?.persistentModelID { Divider() }
            }
        }
        .card()
        .task(id: apps.map(\.appId)) {
            for app in apps { _ = try? await model.loadChartHistory(app, kind: app.defaultChartKind, range: .hour) }
        }
    }
}

struct ChartPositionRow: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp

    var body: some View {
        let kind = app.defaultChartKind
        let h = model.cachedChartHistory(app, kind: kind, range: .hour)
        HStack(spacing: 12) {
            AppIcon(url: app.iconURL, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.subheadline.weight(.semibold)).foregroundStyle(DS.text).lineLimit(1)
                Text("Top \(kind.title) · \(app.storefront.flag) \(app.categoryName)").font(.caption).foregroundStyle(DS.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            position(h, category: false, label: "Overall")
            position(h, category: true, label: "Category")
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(DS.textTertiary)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func position(_ h: ChartRankHistory?, category: Bool, label: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 4) {
                if let d = h?.change(category: category), d != 0 { DeltaBadge(delta: d) }
                Text(h?.current(category: category).map { "#\($0)" } ?? (h?.isUnranked(category: category) == true ? "200+" : "—"))
                    .font(.dsMetric).monospacedDigit()
                    .foregroundStyle(h?.current(category: category) == nil ? DS.textTertiary : DS.text)
            }
            Text(label).font(.caption2).foregroundStyle(DS.textTertiary)
        }
        .frame(minWidth: DS.isMac ? 96 : 58, alignment: .trailing)
    }
}
