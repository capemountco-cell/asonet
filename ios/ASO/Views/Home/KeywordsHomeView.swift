import SwiftUI
import SwiftData
import ASOKit

/// Keyword ranks for one app: visibility, every tracked search with its Google
/// Trends line, and the chosen search charted against competitors.
struct KeywordsHomeView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    @State private var newTerm = ""
    @State private var selected: String?
    @State private var visibilityError: String?

    private var app: TrackedApp? {
        apps.first { $0.persistentModelID == model.keywordsAppFilter } ?? apps.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    MacPageTitle(title: "Keywords")
                    Text("Where your apps show up when people search the App Store.").font(.body).foregroundStyle(DS.textSecondary)
                }
                if let app {
                    content(app)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Track an app first, then add the searches you want to rank for.")
                            .font(.body).foregroundStyle(DS.textSecondary)
                        Button { model.showAddApp = true } label: { Label("Track an app", systemImage: "plus") }
                            .buttonStyle(.primary(fullWidth: true))
                    }
                    .card(padding: 18)
                }
            }
            .screenColumn(maxWidth: 1000)
        }
        .canvasBackground()
        .navigationTitle("Keywords")
        .largeTitle()
        .shellToolbar()
        .refreshable { if let app { await model.refresh(app) ; await loadServer(app) } }
        .task(id: app?.appId) { if let app { await loadServer(app) } }
    }

    @ViewBuilder
    private func content(_ app: TrackedApp) -> some View {
        let keywords = app.keywords.sorted { ($0.currentPosition ?? 999, $0.term) < ($1.currentPosition ?? 999, $1.term) }
        let term = selected ?? keywords.first?.term
        VStack(alignment: .leading, spacing: 8) {
            FilterPill(title: app.name, systemImage: "app") {
                ForEach(apps) { a in
                    Button(a.name) { model.keywordsAppFilter = a.persistentModelID; selected = nil }
                }
            }
            HStack(spacing: 8) {
                Text("\(app.storefront.flag) \(app.storefront.name)")
                    .font(.subheadline).foregroundStyle(DS.textSecondary).lineLimit(1)
                Spacer(minLength: 8)
                Button { Task { await model.refresh(app, force: true); await loadServer(app) } } label: {
                    Label("Check all", systemImage: "arrow.clockwise").fixedSize()
                }
                .buttonStyle(.secondaryTinted(fullWidth: false))
                .disabled(model.isRefreshing(app))
            }
        }
        stats(app, keywords)
        if model.keywordStatus != nil, !model.hasKeywordKey {
            Label("Ranks come from the App Store on this \(Platform.deviceName). Add a SerpApi or SearchApi key to the server for search ranks of any app, history for every competitor, and Google Trends.",
                  systemImage: "info.circle")
                .font(.subheadline).foregroundStyle(DS.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .card(padding: 14)
        }
        if let term {
            KeywordOverlayPanel(apps: [OverlayApp(app)] + app.competitors.map { OverlayApp($0, genreId: app.genreId) },
                                term: term, country: app.country)
                .id("\(app.appId)-\(term)")
        }
        addField(app)
        VStack(spacing: 0) {
            if keywords.isEmpty {
                Text("No searches yet. Add a few words people might type to find \(app.name).")
                    .font(.body).foregroundStyle(DS.textSecondary).padding(.vertical, 8)
            }
            ForEach(Array(keywords.enumerated()), id: \.element.persistentModelID) { i, k in
                if i > 0 { Divider() }
                KeywordRow(keyword: k, country: app.country, selected: k.term == term,
                           onSelect: { selected = k.term },
                           onOpen: { model.open(.keyword(k.persistentModelID)) })
            }
        }
        .card(padding: 14)
        if let v = model.cachedVisibility(app), v.series.count > 1 {
            VStack(alignment: .leading, spacing: 10) {
                Heading("Visibility over time", subtitle: "Search interest you capture, out of 100")
                OverlayChart(series: [OverlaySeries(id: "vis", name: app.name, points: v.series.compactMap { d in
                    Self.dayFormatter.date(from: d.day).map { ChartPoint(date: $0, value: d.score) }
                })], rank: false, height: 180)
            }
            .card(padding: 16)
        }
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func stats(_ app: TrackedApp, _ keywords: [TrackedKeyword]) -> some View {
        let ranked = keywords.compactMap(\.currentPosition)
        let vis = model.cachedVisibility(app)
        return HStack(spacing: 0) {
            MiniStat(label: "Visibility", value: vis.map { "\(Int($0.score.rounded()))" } ?? "–", unit: "out of 100")
            MiniStat(label: "Searches", value: "\(keywords.count)", unit: "tracked")
            MiniStat(label: "Top 10", value: "\(ranked.filter { $0 <= 10 }.count)", unit: "searches")
            MiniStat(label: "Average", value: ranked.isEmpty ? "–" : "#\(ranked.reduce(0, +) / ranked.count)", unit: "position")
        }
        .card(padding: 16)
    }

    private func addField(_ app: TrackedApp) -> some View {
        HStack(spacing: 10) {
            SearchField(placeholder: "Add searches, separated by commas", text: $newTerm, identifier: "addSearchField") { add(app) }
            Button("Add") { add(app) }
                .buttonStyle(.primary(fullWidth: false))
                .disabled(newTerm.trimmingCharacters(in: .whitespaces).count < 2)
                .accessibilityIdentifier("addSearchButton")
        }
    }

    private func add(_ app: TrackedApp) {
        let terms = AppModel.parseKeywordInput(newTerm)
        guard !terms.isEmpty else { return }
        model.addKeywords(terms, to: app)
        newTerm = ""
        selected = terms.first
        let added = app.keywords.filter { terms.contains($0.term) && $0.lastChecked == nil }
        Task {
            for k in added { await model.refresh(keyword: k) }
            await loadServer(app)
        }
    }

    /// Visibility and Trends lines. Each server call is cached there, so this stays cheap.
    private func loadServer(_ app: TrackedApp) async {
        if model.keywordStatus == nil { await model.loadKeywordStatus() }
        guard model.hasKeywordKey, !app.keywords.isEmpty else { return }
        do { try await model.loadVisibility(app); visibilityError = nil } catch where !error.isCancellation { visibilityError = AppModel.keywordMessage(error) } catch {}
        for k in app.sortedKeywords.prefix(20) where model.cachedTrends(k.term, country: app.country) == nil {
            _ = try? await model.loadTrends(k.term, country: app.country)
        }
    }
}

/// One tracked search: term, Trends line, rank and change.
struct KeywordRow: View {
    @Environment(AppModel.self) private var model
    let keyword: TrackedKeyword
    let country: String
    var selected = false
    let onSelect: () -> Void
    let onOpen: () -> Void

    var body: some View {
        let trend = model.cachedTrends(keyword.term, country: country)
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Circle().fill(selected ? DS.accent : .clear).frame(width: 6, height: 6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(keyword.term).font(.body.weight(.semibold)).foregroundStyle(DS.text).lineLimit(1)
                        HStack(spacing: 6) {
                            Text(keyword.lastChecked == nil ? "Not checked yet" : RankWords.place(keyword.currentPosition))
                                .font(.footnote).foregroundStyle(DS.textSecondary)
                                .lineLimit(1).minimumScaleFactor(0.85)
                            ChangeChip(delta: keyword.change)
                        }
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 6)
                    if let trend, trend.points.count > 1 {
                        Sparkline(values: trend.points.map(\.v), color: DS.accent.opacity(0.7))
                            .frame(width: 56, height: 22)
                            .accessibilityLabel("Search interest")
                    }
                    RankPill(position: keyword.currentPosition)
                }
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows this search on the chart above")
            Button(action: onOpen) {
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(DS.textTertiary)
                    .frame(width: 36, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Details for \(keyword.term)")
        }
    }
}
