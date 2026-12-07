import SwiftUI
import SwiftData
import ASOKit

/// One app: where it ranks in the charts, the searches it shows up for, and links
/// to everything else. Advanced tools live in the More menu and the list at the bottom.
struct AppView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Bindable var app: TrackedApp
    @State private var kind: ChartKind?
    @State private var confirmDelete = false

    private var chart: ChartKind { kind ?? app.defaultChartKind }
    private var id: PersistentIdentifier { app.persistentModelID }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let p = model.refreshing[id] {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: p.fraction)
                        Text("Checking “\(p.current)” · \(p.done) of \(p.total)").font(.subheadline).foregroundStyle(DS.textSecondary)
                    }
                    .card(padding: 14)
                }
                RankSummaryCard(app: app, kind: chart)
                searchesCard
                moreCard
            }
            .screenColumn()
        }
        .canvasBackground()
        .navigationTitle(DS.isMac ? app.name : "")
        .inlineTitle()
        .refreshable { await model.refresh(app) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { moreMenu }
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
            AppIcon(url: app.iconURL, size: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.title.weight(.heavy)).foregroundStyle(DS.text)
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                Text("\(app.categoryName) · \(app.storefront.name)").font(.body).foregroundStyle(DS.textSecondary)
            }
            Spacer(minLength: 0)
        }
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
                    ForEach(Array(all.prefix(3).enumerated()), id: \.element.persistentModelID) { i, k in
                        if i > 0 { Divider() }
                        Button { model.open(.keyword(k.persistentModelID)) } label: { SearchLine(keyword: k) }
                            .buttonStyle(.plain)
                    }
                }
                MoreLink(title: "See all \(all.count) search\(all.count == 1 ? "" : "es")") { model.open(.searches(id)) }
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
            Picker("Chart", selection: Binding(get: { chart }, set: { kind = $0 })) {
                ForEach(ChartKind.allCases) { Text("Top \($0.title)").tag($0) }
            }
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
