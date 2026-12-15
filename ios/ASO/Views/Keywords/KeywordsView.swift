import SwiftUI
import SwiftData
import Charts
import ASOKit

/// Every tracked keyword across apps: the rank tracker.
// MARK: - Keyword detail

struct KeywordDetailView: View {
    @Environment(AppModel.self) private var model
    @Bindable var keyword: TrackedKeyword
    @State private var serp: [StoreApp] = []
    @State private var serpError: String?
    @State private var loadingSerp = false
    @State private var checking = false
    @State private var confirmRemove = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 16, alignment: .top)], spacing: 16) {
                    historyCard
                    scoresCard
                }
                if let app = keyword.app, !app.competitors.isEmpty { competitorsCard(app) }
                serpCard
            }
            .padding(DS.gutter)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .canvasBackground()
        .navigationTitle(keyword.term)
        .inlineTitle()
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { Task { await check() } } label: { Label("Check now", systemImage: "arrow.clockwise") }.disabled(checking)
                Menu {
                    Button { model.open(.research(keyword.term)) } label: { Label("Research keyword", systemImage: "magnifyingglass") }
                    Button { Platform.copy(keyword.term) } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Divider()
                    Button(role: .destructive) { confirmRemove = true } label: { Label("Stop tracking keyword", systemImage: "trash") }
                } label: { Label("More", systemImage: "ellipsis.circle") }
            }
        }
        .confirmationDialog("Stop tracking “\(keyword.term)”?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                for s in AppModel.Section.allCases { model.paths[s]?.removeAll { $0 == .keyword(keyword.persistentModelID) } }
                model.deleteKeyword(keyword)
            }
        }
        .task { if serp.isEmpty { await loadSerp() } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let app = keyword.app {
                HStack(spacing: 8) {
                    AppIcon(url: app.iconURL, size: 22)
                    Text("\(app.name) · \(app.storefront.flag) \(app.storefront.name)").font(.footnote).foregroundStyle(DS.textSecondary).lineLimit(1)
                }
            }
            Text(keyword.term).font(.title.weight(.bold)).foregroundStyle(DS.text)
            VStack(alignment: .leading, spacing: 4) {
                Text("Current rank").font(.caption.weight(.semibold)).foregroundStyle(DS.textSecondary)
                HStack(spacing: 8) {
                    RankBadge(position: keyword.currentPosition, large: true)
                    ChangeChip(delta: keyword.change)
                }
            }
            HStack(spacing: 8) {
                stat("Best", keyword.bestPosition.map { "#\($0)" } ?? "—")
                stat("Checks", "\(keyword.snapshots.count)")
                stat("Last check", keyword.lastChecked?.relative ?? "Never")
            }
            if let error = keyword.lastError { ErrorNote(message: error) { Task { await check() } } }
        }
        .card()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.headline).monospacedDigit().foregroundStyle(DS.text)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var historyCard: some View {
        let points = keyword.rankPoints
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Rank history", subtitle: "Lower is better · 1 is the top result")
            if points.isEmpty {
                Text(keyword.lastChecked == nil ? "Not checked yet." : "Not in the top 200 on any check so far.")
                    .font(.subheadline).foregroundStyle(DS.textSecondary).frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Chart(points) { p in
                    LineMark(x: .value("Day", p.date, unit: .day), y: .value("Rank", p.value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(DS.accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                    PointMark(x: .value("Day", p.date, unit: .day), y: .value("Rank", p.value))
                        .foregroundStyle(DS.accent)
                        .symbolSize(points.count == 1 ? 90 : 24)
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartXScale(domain: ChartDays.domain(points.map(\.date)))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: points.count > 14 ? 7 : 2)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .frame(height: 180)
                if points.count < 2 {
                    Label("Checks on more days draw the line.", systemImage: "info.circle").font(.footnote).foregroundStyle(DS.textTertiary)
                }
            }
        }
        .card()
    }

    private var scoresCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Keyword scores", subtitle: keyword.scoredAt.map { "Scored \($0.relative)" } ?? "Scored on first check")
            ScoreBar(label: "Search volume", value: keyword.volume)
            ScoreBar(label: "Difficulty", value: keyword.difficulty, inverted: true)
            ScoreBar(label: "Opportunity", value: keyword.opportunity)
            Text(verdict).font(.footnote).foregroundStyle(DS.textSecondary)
            if let n = keyword.resultCount {
                Text("\(n >= 200 ? "200+" : "\(n)") apps compete for this search.").font(.caption).foregroundStyle(DS.textTertiary)
            }
        }
        .card()
    }

    private var verdict: String {
        guard let v = keyword.volume, let d = keyword.difficulty else { return "Scores estimate search popularity from App Store autocomplete and competition from the top 10 results." }
        switch (v, d) {
        case (60..., ..<50): return "Strong pick: popular and beatable. Put it in your title or subtitle."
        case (60..., _): return "Popular but competitive. Target it once you rank for easier variants."
        case (30..<60, ..<50): return "A moderate search that newer apps can win. A strong keyword-field candidate."
        case (..<30, _): return "Low search volume. Worth keeping only if it's highly relevant."
        default: return "Moderate volume, tough competition. Look for longer variants."
        }
    }

    private func competitorsCard(_ app: TrackedApp) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("You vs competitors", subtitle: "Positions from the latest check")
            HStack(spacing: 10) {
                AppIcon(url: app.iconURL, size: 28)
                Text("You").font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
                Spacer()
                RankBadge(position: keyword.currentPosition)
            }
            .frame(minHeight: DS.minTouch)
            ForEach(app.competitors) { c in
                Divider()
                HStack(spacing: 10) {
                    AppIcon(url: c.iconURL.flatMap(URL.init(string:)), size: 28)
                    Text(c.name).font(.subheadline).foregroundStyle(DS.text).lineLimit(1)
                    Spacer()
                    RankBadge(position: keyword.competitorPositions[c.id])
                }
                .frame(minHeight: DS.minTouch)
            }
        }
        .card()
    }

    private var serpCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Top results now", subtitle: keyword.app.map { "\($0.storefront.flag) \($0.storefront.name) App Store" })
            if loadingSerp && serp.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 100)
            } else if let serpError, serp.isEmpty {
                ErrorNote(message: serpError) { Task { await loadSerp() } }
            } else {
                ForEach(Array(serp.prefix(10).enumerated()), id: \.element.id) { index, app in
                    SerpRow(rank: index + 1, app: app, keyword: keyword.term, highlight: app.id == keyword.app?.appId)
                    if index < min(serp.count, 10) - 1 { Divider() }
                }
            }
        }
        .card()
    }

    private func loadSerp() async {
        model.activeLoads += 1
        defer { model.activeLoads -= 1 }
        guard let app = keyword.app else { return }
        loadingSerp = true
        defer { loadingSerp = false }
        do {
            serp = try await model.client.search(keyword.term, country: app.country, limit: 200)
            serpError = nil
            model.record(results: serp, for: keyword, in: app)
            model.save()
        } catch where !error.isCancellation { serpError = error.localizedDescription } catch {}
    }

    private func check() async {
        checking = true
        await model.refresh(keyword: keyword)
        checking = false
        await loadSerp()
    }
}

/// One search result row with title-match tag.
struct SerpRow: View {
    let rank: Int
    let app: StoreApp
    let keyword: String
    var highlight = false

    var body: some View {
        HStack(spacing: 12) {
            Text("\(rank)").font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(rank <= 3 ? DS.text : DS.textTertiary).frame(width: 24)
            AppIcon(url: app.iconURL, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.subheadline.weight(.semibold)).foregroundStyle(highlight ? DS.accent : DS.text).lineLimit(1)
                HStack(spacing: 6) {
                    if let count = app.ratingCount { Text("\(count.compact) ratings").font(.caption).foregroundStyle(DS.textTertiary) }
                    if Scoring.titleTargets(app.name, keyword: keyword) {
                        Text("Title match").font(.caption2.weight(.bold)).foregroundStyle(DS.accent)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(DS.accent.opacity(0.12), in: Capsule())
                    }
                    if highlight {
                        Text("You").font(.caption2.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(DS.accent, in: Capsule())
                    }
                }
            }
            Spacer(minLength: 0)
            if let rating = app.rating {
                Text(String(format: "%.1f★", rating)).font(.caption.weight(.medium)).foregroundStyle(DS.textSecondary)
            }
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}
