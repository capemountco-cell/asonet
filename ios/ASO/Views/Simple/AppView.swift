import SwiftUI
import SwiftData
import ASOKit

/// One app: today's numbers, its rank over time next to competitors, the searches
/// it shows up for, and where it charts around the world.
struct AppView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Bindable var app: TrackedApp
    @State private var confirmDelete = false
    @State private var extraCountries: [String] = []
    @State private var addingCountry = false
    @State private var newCountry = ""
    @State private var showAddCompetitor = false
    @State private var allCountries = false

    private var id: PersistentIdentifier { app.persistentModelID }
    private var overlayApps: [OverlayApp] {
        [OverlayApp(app)] + app.competitors.map { OverlayApp($0, genreId: app.genreId) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let p = model.refreshing[id] {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: p.fraction)
                        Text("Checking “\(p.current)” · \(p.done) of \(p.total)").font(.subheadline).foregroundStyle(DS.textSecondary)
                    }
                    .card(padding: 14)
                }
                kpis
                ChartOverlayPanel(apps: overlayApps, countries: [app.country] + extraCountries,
                                  title: "Rank over time") { removed in
                    if removed.id != app.appId { model.removeCompetitor(removed.id, from: app) }
                }
                overlayControls
                searchesCard
                countriesCard
                moreCard
            }
            .screenColumn(maxWidth: 900)
        }
        .canvasBackground()
        .navigationTitle(DS.isMac ? app.name : "")
        .inlineTitle()
        .refreshable {
            await model.loadCountryRanks(for: [app])
            await model.refresh(app)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { moreMenu }
        }
        .task(id: app.appId) {
            if model.countryRanks[app.appId] == nil { await model.loadCountryRanks(for: [app]) }
            if model.keywordStatus == nil { await model.loadKeywordStatus() }
            if model.hasKeywordKey, !app.keywords.isEmpty { _ = try? await model.loadVisibility(app) }
        }
        .sheet(isPresented: $showAddCompetitor) { CompetitorPickerSheet(app: app) }
        .sheet(isPresented: $addingCountry) {
            NavigationStack {
                CountryList(country: $newCountry)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { addingCountry = false } } }
            }
            .sheetFrame(width: 420, height: 620)
        }
        .onChange(of: newCountry) { _, c in
            guard !c.isEmpty, c != app.country, !extraCountries.contains(c) else { return }
            extraCountries.append(c)
            newCountry = ""
        }
        .confirmationDialog("Stop tracking \(app.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Stop tracking", role: .destructive) {
                model.closeApp()
                model.deleteApp(app)
            }
        } message: { Text("Its searches and history on this \(Platform.deviceName) are deleted.") }
    }

    private var header: some View {
        HStack(spacing: 14) {
            AppIcon(url: app.iconURL, size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.title2.weight(.heavy)).foregroundStyle(DS.text)
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                Text(app.developer).font(.subheadline).foregroundStyle(DS.textSecondary).lineLimit(1)
                Text("\(app.categoryName) · \(app.storefront.flag) \(app.storefront.name)").font(.subheadline).foregroundStyle(DS.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Numbers

    private var kpis: some View {
        let head = model.headline(app.appId, country: app.country)
        let category = model.countryRanks[app.appId]?[app.country]?.category
        let categoryRank = category.flatMap { $0.topfree ?? $0.toppaid ?? $0.topgrossing }
        let reach = model.chartingCountries(app.appId)
        let vis = model.cachedVisibility(app)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            KPITile(label: head.map { "Top \($0.kind.title) today" } ?? "Chart rank today",
                    value: head.map { "#\($0.rank)" } ?? "–",
                    footnote: categoryRank.map { "#\($0) in \(app.categoryName)" } ?? (head == nil ? "Not in the top 100" : nil),
                    systemImage: "list.number")
            KPITile(label: "Rating", value: app.rating.map { String(format: "%.1f", $0) } ?? "–",
                    footnote: app.ratingCount.map { "\($0.formatted(.number.notation(.compactName))) ratings" },
                    systemImage: "star.fill", tint: DS.gold)
            KPITile(label: "Charting in", value: reach.map { "\($0)" } ?? "…",
                    footnote: "of 174 countries", systemImage: "globe")
            KPITile(label: "Keyword visibility", value: vis.map { "\(Int($0.score.rounded()))" } ?? "–",
                    footnote: vis == nil ? (model.hasKeywordKey ? "Checking…" : "Needs a keyword API key") : "out of 100",
                    systemImage: "eye")
        }
    }

    private var overlayControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button { showAddCompetitor = true } label: { Label("Compare an app", systemImage: "plus") }
                    .buttonStyle(.secondaryTinted(fullWidth: true))
                    .accessibilityIdentifier("addCompetitor")
                Button { addingCountry = true } label: { Label("Add a country", systemImage: "globe") }
                    .buttonStyle(.secondaryTinted(fullWidth: true))
            }
            if !extraCountries.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(extraCountries, id: \.self) { code in
                        let s = Storefront.forCode(code)
                        Chip(title: "\(s.flag) \(s.name)", systemImage: "xmark") { extraCountries.removeAll { $0 == code } }
                            .accessibilityLabel("Remove \(s.name)")
                    }
                }
            }
        }
    }

    struct CountryRow: Identifiable {
        let code: String
        let kind: ChartKind
        let rank: Int
        let ranks: CountryRanks
        var id: String { code }
    }

    // MARK: Countries

    private var countriesCard: some View {
        let rows = (model.countryRanks[app.appId] ?? [:])
            .compactMap { (entry: (key: String, value: CountryRanks)) -> CountryRow? in
                guard let h = entry.value.headline else { return nil }
                return CountryRow(code: entry.key, kind: h.kind, rank: h.rank, ranks: entry.value)
            }
            .sorted { ($0.rank, $0.code) < ($1.rank, $1.code) }
        let shown = allCountries ? rows : Array(rows.prefix(8))
        return VStack(alignment: .leading, spacing: 10) {
            Heading("Where it charts", subtitle: rows.isEmpty ? nil : "Best chart position in \(rows.count) countries right now")
            if model.countryRanks[app.appId] == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            } else if rows.isEmpty {
                Text("\(app.name) isn't in a top 100 chart in any country right now.")
                    .font(.subheadline).foregroundStyle(DS.textSecondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.code) { i, row in
                        if i > 0 { Divider() }
                        let s = Storefront.forCode(row.code)
                        HStack(spacing: 10) {
                            Text(s.flag).font(.title3)
                            Text(s.name).font(.body).foregroundStyle(DS.text).lineLimit(1)
                            Spacer(minLength: 6)
                            if let c = row.ranks.category.flatMap({ $0.topfree ?? $0.toppaid ?? $0.topgrossing }) {
                                Text("#\(c) category").font(.footnote).foregroundStyle(DS.textSecondary).monospacedDigit()
                            }
                            Text("#\(row.rank)").font(.body.weight(.bold)).monospacedDigit().foregroundStyle(DS.rankColor(row.rank))
                            Text(row.kind.title).font(.caption).foregroundStyle(DS.textTertiary).frame(width: 56, alignment: .leading)
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                }
                if rows.count > 8 {
                    MoreLink(title: allCountries ? "Show fewer" : "Show all \(rows.count) countries") { allCountries.toggle() }
                }
            }
        }
        .card(padding: 18)
    }

    // MARK: Searches

    private var keywords: [TrackedKeyword] {
        app.keywords.sorted { ($0.currentPosition ?? 999, $0.term) < ($1.currentPosition ?? 999, $1.term) }
    }

    private var searchesCard: some View {
        let all = keywords
        return VStack(alignment: .leading, spacing: 10) {
            Heading("Searches you show up for", subtitle: Self.searchSummary(all))
            if all.isEmpty {
                Text("Add the words people might type to find \(app.name). We'll check where it shows up.")
                    .font(.body).foregroundStyle(DS.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button { model.open(.searches(id)) } label: { Label("Add a search", systemImage: "plus") }
                    .buttonStyle(.secondaryTinted(fullWidth: true))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(all.prefix(5).enumerated()), id: \.element.persistentModelID) { i, k in
                        if i > 0 { Divider() }
                        Button { model.open(.keyword(k.persistentModelID)) } label: { SearchLine(keyword: k) }
                            .buttonStyle(.plain)
                    }
                }
                MoreLink(title: "See all \(all.count) search\(all.count == 1 ? "" : "es")") {
                    model.keywordsAppFilter = id
                    model.section = .keywords
                    model.sidebarApp = nil
                }
                .accessibilityIdentifier("seeAllSearches")
            }
        }
        .card(padding: 18)
    }

    /// "6 checked · all in the top 2" / "8 checked · 3 in the top 10".
    static func searchSummary(_ keywords: [TrackedKeyword]) -> String? {
        guard !keywords.isEmpty else { return nil }
        let checked = keywords.filter { $0.lastChecked != nil }
        guard !checked.isEmpty else { return "\(keywords.count) to check · pull down to check now" }
        let positions = checked.compactMap(\.currentPosition)
        if positions.count == checked.count, let worst = positions.max(), worst <= 10 {
            return checked.count == 1 ? "1 checked · in the top \(worst)" : "\(checked.count) checked · all in the top \(worst)"
        }
        let top10 = positions.filter { $0 <= 10 }.count
        return "\(checked.count) checked · \(top10) in the top 10"
    }

    // MARK: More

    private static let tools: [AppModel.AppTab] = [.metadata, .competitors, .reviews, .listing]

    private var moreCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Heading("More about this app")
            VStack(spacing: 0) {
                ForEach(Array(Self.tools.enumerated()), id: \.element) { i, tab in
                    if i > 0 { Divider().padding(.leading, 50) }
                    Button { model.open(.appTab(id, tab)) } label: {
                        LinkRow(title: tab.title, subtitle: tab.subtitle, systemImage: tab.systemImage)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tool-\(tab.rawValue)")
                }
            }
        }
        .card(padding: 18)
    }

    private var moreMenu: some View {
        Menu {
            Button { Task { await model.refresh(app, force: true) } } label: { Label("Check again now", systemImage: "arrow.clockwise") }
                .disabled(model.isRefreshing(app))
            Button { model.open(.searches(id)) } label: { Label("Edit searches", systemImage: "magnifyingglass") }
            Button { model.open(.appTab(id, .rankings)) } label: { Label("Full chart history", systemImage: "chart.xyaxis.line") }
            Divider()
            ForEach(Self.tools) { tab in
                Button { model.open(.appTab(id, tab)) } label: { Label(tab.title, systemImage: tab.systemImage) }
            }
            if let url = app.storeURL {
                Button { openURL(url) } label: { Label("Open in App Store", systemImage: "arrow.up.right.square") }
            }
            Divider()
            Button(role: .destructive) { confirmDelete = true } label: { Label("Stop tracking", systemImage: "trash") }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
                .frame(minWidth: DS.minTouch, minHeight: DS.minTouch)
        }
        .accessibilityIdentifier("appMore")
    }
}

/// Full-page wrapper for an app's advanced pages (history, title & description, …).
struct AppToolView: View {
    @Environment(AppModel.self) private var model
    @Bindable var app: TrackedApp
    let tab: AppModel.AppTab
    @State private var showAddCompetitor = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch tab {
                case .rankings: ChartRanksSection(app: app)
                case .metadata: MetadataEditor(app: app)
                case .competitors: CompetitorsSection(app: app, showAdd: $showAddCompetitor)
                case .reviews: ReviewsSection(app: app)
                case .listing: ListingSection(app: app)
                case .keywords: EmptyView()
                }
            }
            .padding(DS.gutter)
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .canvasBackground()
        .navigationTitle(tab.title)
        .inlineTitle()
        .sheet(isPresented: $showAddCompetitor) { CompetitorPickerSheet(app: app) }
    }
}
