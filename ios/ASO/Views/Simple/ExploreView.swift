import SwiftUI
import SwiftData
import ASOKit

/// Find any app or search term, and browse Apple's top charts.
struct ExploreView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    @State private var search = AppSearchModel()
    @State private var entries: [ChartEntry] = []
    @State private var loading = false
    @State private var error: String?
    @State private var shown = 25
    @State private var preview: Preview?

    struct Preview: Identifiable {
        let id: Int
        var rank: Int?
    }

    private var query: String { search.query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var loadKey: String {
        "\(model.chartKind.rawValue)-\(model.activeMarketCountry)-\(model.chartGenreId ?? 0)-\(model.chartDevice.rawValue)"
    }
    /// When the shown list was read from Apple (recorded charts only).
    @State private var readAt: Date?

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MacPageTitle(title: "Charts")
                searchBox
                if query.count >= 2 {
                    results
                } else {
                    charts
                }
            }
            .screenColumn()
        }
        .canvasBackground()
        .navigationTitle("Charts")
        .largeTitle()
        .shellToolbar()
        .refreshable { await load() }
        .task(id: loadKey) {
            shown = 25
            await load()
            // Screenshot tour: keep scrolling to the bottom so each loader row pulls in the next 25.
            guard model.scrollChartsToEnd else { return }
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(700))
                withAnimation { proxy.scrollTo("chartFooter", anchor: .bottom) }
            }
        }
        .sheet(item: $preview) { p in StoreAppSheet(appId: p.id, country: model.activeMarketCountry, rank: p.rank) }
        .task {
            if let id = model.previewStoreAppId {
                model.previewStoreAppId = nil
                try? await Task.sleep(for: .seconds(1))
                preview = Preview(id: id)
            }
        }
        }
    }

    // MARK: Search

    private var searchBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Find an app or a search term").font(.body.weight(.semibold)).foregroundStyle(DS.text)
            SearchField(placeholder: "App name, link, or words people search", text: $search.query, identifier: "exploreSearch") {
                search.search(country: model.activeMarketCountry, client: model.client, debounce: false)
            }
            .onChange(of: search.query) { _, _ in search.search(country: model.activeMarketCountry, client: model.client) }
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                model.rememberSearch(query)
                model.open(.research(query))
            } label: {
                LinkRow(title: "See who shows up for “\(query)”",
                        subtitle: "How popular this search is and how hard it is to rank for",
                        systemImage: "text.magnifyingglass")
            }
            .buttonStyle(.plain)
            .card(padding: 14)
            .accessibilityIdentifier("analyseSearch")

            Heading("Apps")
            if search.isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Searching the \(Storefront.forCode(model.activeMarketCountry).name) App Store…").font(.subheadline).foregroundStyle(DS.textSecondary)
                }
                .frame(minHeight: DS.minTouch)
            }
            if let error = search.error {
                ErrorNote(message: error) { search.search(country: model.activeMarketCountry, client: model.client, debounce: false) }
            }
            if !search.results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(search.results) { app in
                        Button { preview = Preview(id: app.id) } label: { resultRow(app) }
                            .buttonStyle(.plain)
                        if app.id != search.results.last?.id { Divider().padding(.leading, 76) }
                    }
                }
                .card(padding: 0)
            }
        }
    }

    private func resultRow(_ app: StoreApp) -> some View {
        HStack(spacing: 14) {
            AppIcon(url: app.iconURL, size: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.body.weight(.semibold)).foregroundStyle(DS.text).lineLimit(2)
                Text([app.developer, app.genre].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(DS.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if apps.contains(where: { $0.appId == app.id }) { Tag(text: "Tracking") }
            Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundStyle(DS.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 70)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: Charts

    private var charts: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 14) {
            Heading("Top charts right now", subtitle: subtitle)
            Picker("Device", selection: $model.chartDevice) {
                ForEach(ChartDevice.allCases) { d in Label(d.title, systemImage: d.systemImage).tag(d) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .frame(minHeight: DS.minTouch)
            .accessibilityIdentifier("chartDevice")
            Picker("Chart", selection: $model.chartKind) {
                ForEach(ChartKind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .frame(minHeight: DS.minTouch)
            .accessibilityIdentifier("chartKind")

            HStack(spacing: 12) {
                Text("Category").font(.body).foregroundStyle(DS.textSecondary)
                Spacer(minLength: 8)
                Picker("Category", selection: $model.chartCategory) {
                    Text("All apps").tag(AppCategory?.none)
                    ForEach(AppCategory.all) { c in Text(c.name).tag(AppCategory?.some(c)) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityIdentifier("chartCategory")
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .background(DS.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(DS.border))
            .onChange(of: model.chartCategory) { _, c in if c?.id != AppCategory.gamesId { model.chartSubcategory = nil } }

            if model.chartCategory?.id == AppCategory.gamesId {
                HStack(spacing: 12) {
                    Text("Game type").font(.body).foregroundStyle(DS.textSecondary)
                    Spacer(minLength: 8)
                    Picker("Game type", selection: $model.chartSubcategory) {
                        Text("All games").tag(AppCategory?.none)
                        ForEach(AppCategory.gameSubcategories) { c in Text(c.name).tag(AppCategory?.some(c)) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .accessibilityIdentifier("chartSubcategory")
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .background(DS.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(DS.border))
            }

            if loading && entries.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 220)
            } else if let error, entries.isEmpty {
                ErrorNote(message: error) { Task { await load() } }
            } else {
                // Lazy, so the loader row below only appears (and loads the next 25) when scrolled to.
                LazyVStack(spacing: 0) {
                    ForEach(entries.prefix(shown)) { entry in
                        Button { preview = Preview(id: entry.id, rank: entry.rank) } label: {
                            ChartRow(entry: entry, tracked: apps.contains { $0.appId == entry.id })
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("chartRow")
                        if entry.id != entries.prefix(shown).last?.id { Divider().padding(.leading, 96) }
                    }
                    Divider().id("chartFooter")
                    if entries.count > shown {
                        // Auto load: the next 25 appear as soon as this row scrolls into view.
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .onAppear { shown = min(shown + 25, entries.count) }
                            .accessibilityLabel("Loading more apps")
                    } else {
                        Text("That's the top \(entries.last?.rank ?? entries.count)")
                            .font(.footnote).foregroundStyle(DS.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                }
                .card(padding: 0)
            }
        }
    }

    private var subtitle: String {
        let store = Storefront.forCode(model.activeMarketCountry).name
        guard let readAt else { return "\(store) · \(model.chartDevice.title)" }
        return "\(store) · \(model.chartDevice.title) · updated \(readAt.formatted(.relative(presentation: .named)))"
    }

    private func load() async {
        loading = true
        model.activeLoads += 1
        defer { model.activeLoads -= 1 }
        defer { loading = false }
        let kind = model.chartKind, country = model.activeMarketCountry, genre = model.chartGenreId, device = model.chartDevice
        do {
            // The recorded chart runs to #200 for Top Free; Apple's own feed (read live) stops at #100.
            if let recorded = try? await model.chartClient.chart(country: country, kind: kind, device: device, genreId: genre),
               recorded.ids.count >= 50,
               let list = try? await model.client.chartEntries(ids: recorded.ids, country: country), !list.isEmpty {
                entries = list
                readAt = recorded.at
            } else {
                entries = try await model.client.topChart(kind, country: country, limit: 100, categoryId: genre, device: device)
                readAt = nil
            }
            error = nil
        } catch where error.isCancellation {
        } catch {
            self.error = "Couldn't load the chart. Check your connection and try again."
        }
    }
}
