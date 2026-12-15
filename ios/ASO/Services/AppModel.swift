import Foundation
import SwiftData
import SwiftUI
import ASOKit

/// Central app state and the workflows that touch the network and the store.
@MainActor
@Observable
final class AppModel {
    struct RefreshProgress: Equatable {
        var done: Int
        var total: Int
        var current: String
        var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
    }

    /// Top-level destinations: iPhone tabs and Mac sidebar rows. Settings is a sheet.
    enum Section: String, Hashable, CaseIterable, Identifiable {
        case apps, compare, keywords, charts
        var id: String { rawValue }
        var title: String {
            switch self {
            case .apps: return "My apps"
            case .compare: return "Compare"
            case .keywords: return "Keywords"
            case .charts: return "Charts"
            }
        }
        var systemImage: String {
            switch self {
            case .apps: return "square.grid.2x2"
            case .compare: return "chart.line.uptrend.xyaxis"
            case .keywords: return "text.magnifyingglass"
            case .charts: return "list.number"
            }
        }
    }

    /// Extra pages reachable from an app's screen.
    enum AppTab: String, Hashable, CaseIterable, Identifiable {
        case keywords, rankings, metadata, competitors, reviews, listing
        var id: String { rawValue }
        var title: String {
            switch self {
            case .keywords: return "Searches"
            case .rankings: return "Full chart history"
            case .metadata: return "Title & description"
            case .competitors: return "Competitors"
            case .reviews: return "Reviews"
            case .listing: return "Store listing"
            }
        }
        var systemImage: String {
            switch self {
            case .keywords: return "magnifyingglass"
            case .rankings: return "chart.xyaxis.line"
            case .metadata: return "text.cursor"
            case .competitors: return "person.2"
            case .reviews: return "star.bubble"
            case .listing: return "photo.on.rectangle"
            }
        }
        var subtitle: String {
            switch self {
            case .keywords: return "Words people search to find this app"
            case .rankings: return "Hour by hour, day by day, up to a year"
            case .metadata: return "Draft better words for the App Store"
            case .competitors: return "Apps you compete with for searches"
            case .reviews: return "What people are saying"
            case .listing: return "Screenshots and details as Apple shows them"
            }
        }
    }

    /// Pushed destinations inside a section's navigation stack.
    enum Route: Hashable {
        case app(PersistentIdentifier)
        case searches(PersistentIdentifier)
        case appTab(PersistentIdentifier, AppTab)
        case keyword(PersistentIdentifier)
        case research(String)
        case countries
    }

    let context: ModelContext
    let client: AppStoreClient

    var section: Section = .apps
    /// Mac sidebar can also select a tracked app directly.
    var sidebarApp: PersistentIdentifier?
    var paths: [Section: [Route]] = [:]
    /// Mac only: pages pushed on top of the app chosen in the sidebar.
    var appPath: [Route] = []
    var showSettings = false
    /// Network work in flight anywhere in the app; drives the loading bar.
    var activeLoads = 0
    /// Compare screen's starting metric ("chart" or "keyword"); set by launch options.
    var compareMetric = "chart"
    var chartKind: ChartKind = .topFree
    /// Country override for Research and Charts ("" = default country).
    var marketCountry = ""
    var activeMarketCountry: String { marketCountry.isEmpty ? defaultCountry : marketCountry }
    var chartCategory: AppCategory?
    /// Games sub-category picked in Charts (only while the category is Games).
    var chartSubcategory: AppCategory?
    /// iPhone or iPad charts, shared by Charts, rank history and overlays.
    var chartDevice: ChartDevice = .iphone
    /// Genre the Charts list shows: the Games sub-category if one is picked, else the category.
    var chartGenreId: Int? { chartSubcategory?.id ?? chartCategory?.id }
    /// Time window last picked on an app's Chart ranks tab (shared across apps).
    var rankRange: ChartRange = .h24
    /// Keywords screen filter: nil = all apps.
    var keywordsAppFilter: PersistentIdentifier?
    var showAddApp = false
    var refreshing: [PersistentIdentifier: RefreshProgress] = [:]
    var lastError: String?
    var syncStatus: String?
    var isSyncing = false

    var defaultCountry: String {
        didSet { UserDefaults.standard.set(defaultCountry, forKey: Keys.country) }
    }
    var hasOnboarded: Bool {
        didSet { UserDefaults.standard.set(hasOnboarded, forKey: Keys.onboarded) }
    }
    var autoBackup: Bool {
        didSet { UserDefaults.standard.set(autoBackup, forKey: Keys.autoBackup) }
    }
    var lastBackup: Date? {
        didSet { UserDefaults.standard.set(lastBackup, forKey: Keys.lastBackup) }
    }
    var recentSearches: [String] {
        didSet { UserDefaults.standard.set(recentSearches, forKey: Keys.recent) }
    }
    /// Compare screens saved under a label, newest first. Kept on the device and in the backup.
    var savedViews: [SavedCompareView] {
        didSet {
            if let data = try? WorkspaceBackup.encoder.encode(savedViews) { UserDefaults.standard.set(data, forKey: Keys.savedViews) }
        }
    }
    /// Pinned apps ("appId|country"), first pinned first. Shown above the rest on My apps.
    /// Screenshot tour only: scroll the chart to its end so auto loading shows.
    var scrollChartsToEnd = false
    /// Screenshot tour: open this app's store sheet from the Charts screen.
    var previewStoreAppId: Int?
    /// Screenshot tour: open the store sheet's screenshot viewer once it loads.
    var openScreenshotViewer = false
    /// Light, dark or follow the device.
    var appearance: AppearanceMode {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    /// Which dark look to use: black, charcoal or graphite.
    var darkTheme: DarkTheme {
        didSet {
            DarkTheme.current = darkTheme
            UserDefaults.standard.set(darkTheme.rawValue, forKey: Keys.darkTheme)
        }
    }
    var pinnedApps: [String] {
        didSet { UserDefaults.standard.set(pinnedApps, forKey: Keys.pinned) }
    }
    /// A saved view to load into Compare the next time it appears.
    var pendingCompareView: SavedCompareView?
    /// One-off action for the Compare screen from a launch option: "saved", "save" or "reset".
    var compareAction: String?
    private(set) var identity: DeviceIdentity

    private enum Keys {
        static let country = "aso.country", onboarded = "aso.onboarded", autoBackup = "aso.autoBackup"
        static let lastBackup = "aso.lastBackup", recent = "aso.recentSearches", savedViews = "aso.compareViews", pinned = "aso.pinnedApps"
        static let appearance = "aso.appearance", darkTheme = "aso.darkTheme"
    }

    init(context: ModelContext, client: AppStoreClient = .shared, defaults: UserDefaults = .standard, identity: DeviceIdentity? = nil) {
        self.context = context
        self.client = client
        defaultCountry = defaults.string(forKey: Keys.country) ?? (Locale.current.region?.identifier.lowercased()).map { Storefront.forCode($0).code } ?? "us"
        hasOnboarded = defaults.bool(forKey: Keys.onboarded)
        autoBackup = defaults.object(forKey: Keys.autoBackup) as? Bool ?? true
        lastBackup = defaults.object(forKey: Keys.lastBackup) as? Date
        recentSearches = defaults.stringArray(forKey: Keys.recent) ?? []
        pinnedApps = defaults.stringArray(forKey: Keys.pinned) ?? []
        appearance = AppearanceMode(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        let stored = defaults.string(forKey: Keys.darkTheme) ?? ""
        let theme = DarkTheme(rawValue: stored == "navy" ? "charcoal" : stored) ?? .black
        darkTheme = theme
        DarkTheme.current = theme
        savedViews = defaults.data(forKey: Keys.savedViews).flatMap { try? WorkspaceBackup.decoder.decode([SavedCompareView].self, from: $0) } ?? []
        self.identity = identity ?? DeviceIdentity.loadOrCreate()
    }

    // MARK: Queries

    func apps() -> [TrackedApp] {
        (try? context.fetch(FetchDescriptor<TrackedApp>(sortBy: [SortDescriptor(\.addedAt)]))) ?? []
    }

    func app(appId: Int, country: String) -> TrackedApp? {
        apps().first { $0.appId == appId && $0.country == country }
    }

    // MARK: Navigation

    func path(for section: Section) -> [Route] { paths[section] ?? [] }

    /// Opens a route inside a section, switching to it.
    func open(_ route: Route, in section: Section? = nil) {
        let target = section ?? self.section
        if DS.isMac, sidebarApp != nil, target == self.section {
            appPath.append(route)
            return
        }
        if target != self.section || sidebarApp != nil {
            self.section = target
            sidebarApp = nil
        }
        paths[target, default: []].append(route)
    }

    /// Opens an app's screen in My apps (and, optionally, one of its extra pages on top).
    func openApp(_ app: TrackedApp, tab: AppTab? = nil) {
        let id = app.persistentModelID
        var extra: [Route] = []
        switch tab {
        case nil: break
        case .keywords?: extra = [.searches(id)]
        case let t?: extra = [.appTab(id, t)]
        }
        section = .apps
        if DS.isMac {
            sidebarApp = id
            appPath = extra
        } else {
            sidebarApp = nil
            paths[.apps] = [.app(id)] + extra
        }
    }

    /// Leaves an app's screen (after it stops being tracked).
    func closeApp() {
        sidebarApp = nil
        appPath = []
        paths[.apps] = []
    }

    func trackedApp(_ id: PersistentIdentifier) -> TrackedApp? { apps().first { $0.persistentModelID == id } }
    func trackedKeyword(_ id: PersistentIdentifier) -> TrackedKeyword? { allKeywords().first { $0.persistentModelID == id } }

    // MARK: Portfolio

    struct Mover: Identifiable {
        let keyword: TrackedKeyword
        let change: Int
        var id: PersistentIdentifier { keyword.persistentModelID }
    }

    func allKeywords() -> [TrackedKeyword] { apps().flatMap(\.keywords) }

    /// Biggest rank changes since the previous day's check, best first.
    func movers(limit: Int = 5) -> (up: [Mover], down: [Mover]) {
        let moves = allKeywords().compactMap { k in k.change.flatMap { $0 == 0 ? nil : Mover(keyword: k, change: $0) } }
        let up = moves.filter { $0.change > 0 }.sorted { $0.change > $1.change }.prefix(limit)
        let down = moves.filter { $0.change < 0 }.sorted { $0.change < $1.change }.prefix(limit)
        return (Array(up), Array(down))
    }

    var isRefreshingAny: Bool { !refreshing.isEmpty }

    func refreshAll() async {
        for app in apps() { await refresh(app) }
    }

    // MARK: Top-chart rank history

    /// Cached histories keyed by app, chart and range.
    var chartHistories: [String: ChartRankHistory] = [:]
    /// Current chart positions in every storefront, per app id (from the hourly recorder).
    var countryRanks: [Int: [String: CountryRanks]] = [:]
    /// Rank histories for any app, tracked or not, keyed by `overlayKey`.
    var overlayHistories: [String: ChartRankHistory] = [:]
    /// Keyword ranks and Google Trends from SerpApi / SearchApi, through the aso-keywords function.
    var keywordStatus: KeywordServerClient.Status?
    var serverChecks: [String: KeywordServerClient.Check] = [:]
    var trends: [String: KeywordServerClient.Trends] = [:]
    var visibility: [String: KeywordServerClient.Visibility] = [:]

    static func chartKey(_ app: TrackedApp, _ kind: ChartKind, _ range: ChartRange) -> String {
        "\(app.appId)-\(app.country)-\(kind.rawValue)-\(range.rawValue)"
    }

    var chartClient: ChartRankClient {
        ChartRankClient(endpoint: Config.chartsEndpoint, anonKey: Config.supabasePublishableKey)
    }

    /// Registers apps with the hourly chart sampler (it also takes a sample right away).
    func watchCharts(_ apps: [TrackedApp]) async {
        let watched = apps.compactMap { a in a.genreId.map { ChartRankClient.WatchedApp(appId: a.appId, country: a.country, genreId: $0) } }
        try? await chartClient.watch(watched)
    }

    /// On launch: fills in categories for apps tracked before chart ranks existed and
    /// keeps every app registered with the sampler.
    func syncCharts() async {
        let all = apps()
        for app in all where app.genreId == nil {
            if let fresh = try? await client.lookup(id: app.appId, country: app.country) { app.update(from: fresh) }
        }
        try? context.save()
        await watchCharts(all)
    }

    @discardableResult
    func loadChartHistory(_ app: TrackedApp, kind: ChartKind, range: ChartRange) async throws -> ChartRankHistory {
        activeLoads += 1
        defer { activeLoads -= 1 }
        let device = chartDevice
        let h = try await chartClient.history(appId: app.appId, country: app.country, chart: kind, device: device, range: range, genreId: app.genreId)
        chartHistories[Self.chartKey(app, kind, range) + "-\(device.rawValue)"] = h
        return h
    }

    func cachedChartHistory(_ app: TrackedApp, kind: ChartKind, range: ChartRange) -> ChartRankHistory? {
        chartHistories[Self.chartKey(app, kind, range) + "-\(chartDevice.rawValue)"]
    }

    /// Opens Top Charts on the given chart and category.
    func showChart(_ kind: ChartKind, categoryId: Int?, country: String) {
        chartKind = kind
        let found = categoryId.flatMap(AppCategory.find)
        if let found, found.isGameSubcategory {
            chartCategory = AppCategory.all.first { $0.id == AppCategory.gamesId }
            chartSubcategory = found
        } else {
            chartCategory = found
            chartSubcategory = nil
        }
        marketCountry = country == defaultCountry ? "" : country
        section = .charts
        sidebarApp = nil
        paths[.charts] = []
    }

    // MARK: Apps

    @discardableResult
    func addApp(_ storeApp: StoreApp, country: String, seedKeywords: Bool = true) -> TrackedApp {
        if let existing = app(appId: storeApp.id, country: country) { return existing }
        let tracked = TrackedApp(app: storeApp, country: country)
        context.insert(tracked)
        if seedKeywords {
            let ideas = KeywordIdeas.fromMetadata(name: storeApp.name, description: storeApp.description ?? "", limit: 8)
            addKeywords(ideas, to: tracked)
        }
        save()
        return tracked
    }

    func deleteApp(_ app: TrackedApp) {
        context.delete(app)
        save()
        scheduleBackup()
    }

    func addCompetitor(_ storeApp: StoreApp, to app: TrackedApp) {
        guard storeApp.id != app.appId, !app.competitors.contains(where: { $0.id == storeApp.id }) else { return }
        app.competitors.append(CompetitorRef(id: storeApp.id, name: storeApp.name, developer: storeApp.developer, iconURL: storeApp.iconURL?.absoluteString))
        save()
        scheduleBackup()
    }

    func removeCompetitor(_ id: Int, from app: TrackedApp) {
        app.competitors.removeAll { $0.id == id }
        for keyword in app.keywords {
            var positions = keyword.competitorPositions
            positions[id] = nil
            keyword.competitorPositions = positions
        }
        save()
        scheduleBackup()
    }

    // MARK: Keywords

    /// Normalises and adds keywords, skipping duplicates. Returns the number added.
    @discardableResult
    func addKeywords(_ terms: [String], to app: TrackedApp) -> Int {
        var existing = Set(app.keywords.map { TextNormalizer.normalize($0.term) })
        var added = 0
        for raw in terms {
            let term = TextNormalizer.normalize(raw)
            let words = term.split(separator: " ").count
            guard term.count >= 2, term.count <= 100, words <= 5, !existing.contains(term),
                  app.keywords.count < Config.maxKeywordsPerApp else { continue }
            let keyword = TrackedKeyword(term: term)
            keyword.app = app
            app.keywords.append(keyword)
            existing.insert(term)
            added += 1
        }
        save()
        if added > 0 { scheduleBackup() }
        return added
    }

    func deleteKeyword(_ keyword: TrackedKeyword) {
        context.delete(keyword)
        save()
        scheduleBackup()
    }

    /// Parses free text (commas or new lines) into keyword candidates.
    static func parseKeywordInput(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n;"))
            .map { TextNormalizer.normalize($0) }
            .filter { !$0.isEmpty }
    }

    // MARK: Refresh

    func isRefreshing(_ app: TrackedApp) -> Bool { refreshing[app.persistentModelID] != nil }

    /// Re-checks ranks for every keyword (one App Store search each), records
    /// competitor positions, and rescoring keywords older than a week.
    func refresh(_ app: TrackedApp, force: Bool = false) async {
        let id = app.persistentModelID
        guard refreshing[id] == nil else { return }
        let keywords = app.sortedKeywords
        activeLoads += 1
        defer { activeLoads -= 1 }
        refreshing[id] = RefreshProgress(done: 0, total: keywords.count, current: "Updating listing")
        defer { refreshing[id] = nil }
        lastError = nil

        if let fresh = try? await client.lookup(id: app.appId, country: app.country) {
            app.update(from: fresh)
        }
        Task { await watchCharts([app]) }

        var failures = 0
        for (index, keyword) in keywords.enumerated() {
            refreshing[id] = RefreshProgress(done: index, total: keywords.count, current: keyword.term)
            do {
                try await check(keyword, in: app, rescore: force || keyword.needsScore)
                failures = 0
            } catch {
                keyword.lastError = error.localizedDescription
                failures += 1
                lastError = error.localizedDescription
                if failures >= 3 { break } // likely rate-limited; stop and keep what we have
            }
            save()
        }
        app.lastRefreshed = Date()
        save()
        scheduleBackup()
    }

    func refresh(keyword: TrackedKeyword) async {
        guard let app = keyword.app else { return }
        activeLoads += 1
        defer { activeLoads -= 1 }
        do {
            try await check(keyword, in: app, rescore: true)
            lastError = nil
        } catch {
            keyword.lastError = error.localizedDescription
            lastError = error.localizedDescription
        }
        save()
        scheduleBackup()
    }

    private func check(_ keyword: TrackedKeyword, in app: TrackedApp, rescore: Bool) async throws {
        if hasKeywordKey, (try? await checkOnServer(keyword, in: app)) != nil {
            if rescore, let results = try? await client.search(keyword.term, country: app.country) {
                let reach = await client.suggestReach(keyword.term, country: app.country)
                apply(score: Scoring.score(KeywordStats(keyword: keyword.term, resultCount: results.count, top10: Array(results.prefix(10)), suggest: reach)), to: keyword)
            }
            return
        }
        let results = try await client.search(keyword.term, country: app.country)
        record(results: results, for: keyword, in: app)
        if rescore {
            let reach = await client.suggestReach(keyword.term, country: app.country)
            apply(score: Scoring.score(KeywordStats(keyword: keyword.term, resultCount: results.count, top10: Array(results.prefix(10)), suggest: reach)), to: keyword)
        }
    }

    /// Stores today's ranking (replacing an earlier check from the same day).
    func record(results: [StoreApp], for keyword: TrackedKeyword, in app: TrackedApp, at date: Date = Date()) {
        var positions: [Int: Int] = [:]
        for competitor in app.competitors {
            if let p = Scoring.position(of: competitor.id, in: results) { positions[competitor.id] = p }
        }
        record(position: Scoring.position(of: app.appId, in: results), competitors: positions,
               resultCount: results.count, for: keyword, at: date)
    }

    func record(position: Int?, competitors: [Int: Int], resultCount: Int, for keyword: TrackedKeyword, at date: Date = Date()) {
        let cal = Calendar.current
        for old in keyword.snapshots where cal.isDate(old.date, inSameDayAs: date) {
            context.delete(old)
        }
        keyword.snapshots.removeAll { cal.isDate($0.date, inSameDayAs: date) }
        let snap = RankSnapshot(date: date, position: position)
        snap.keyword = keyword
        keyword.snapshots.append(snap)
        keyword.competitorPositions = competitors
        keyword.resultCount = resultCount
        keyword.lastChecked = date
        keyword.lastError = nil
    }

    func apply(score: KeywordScore, to keyword: TrackedKeyword) {
        keyword.volume = score.volume
        keyword.difficulty = score.difficulty
        keyword.opportunity = score.opportunity
        keyword.resultCount = score.resultCount
        keyword.scoredAt = Date()
    }

    func rememberSearch(_ term: String) {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty else { return }
        recentSearches = Array(([t] + recentSearches.filter { $0 != t }).prefix(12))
    }

    // MARK: Persistence

    func save() {
        do { try context.save() } catch { lastError = "Couldn't save: \(error.localizedDescription)" }
    }

    func deleteAll() {
        for app in apps() { context.delete(app) }
        save()
    }

    // MARK: Backup

    func makeBackup() -> WorkspaceBackup {
        WorkspaceBackup(apps: apps().map(backupApp), compareViews: savedViews, pinnedApps: pinnedApps)
    }

    /// One app with its keywords and history, as the backup stores it.
    func backupApp(_ app: TrackedApp) -> WorkspaceBackup.App {
        WorkspaceBackup.App(
            appId: app.appId, country: app.country, name: app.name, developer: app.developer,
            iconURL: app.iconURLString, addedAt: app.addedAt, competitorIds: app.competitors.map(\.id),
            draftTitle: app.draftTitle, draftSubtitle: app.draftSubtitle, draftKeywords: app.draftKeywords,
            keywords: app.sortedKeywords.map { k in
                WorkspaceBackup.Keyword(
                    term: k.term, addedAt: k.addedAt, volume: k.volume, difficulty: k.difficulty,
                    opportunity: k.opportunity, resultCount: k.resultCount,
                    competitorPositions: Dictionary(uniqueKeysWithValues: k.competitorPositions.map { (String($0.key), $0.value) }),
                    snapshots: k.sortedSnapshots.map { .init(date: $0.date, position: $0.position) })
            })
    }

    /// Replaces local data with a backup. Competitor names are re-fetched lazily.
    func importBackup(_ backup: WorkspaceBackup) {
        deleteAll()
        if let views = backup.compareViews { savedViews = views }
        if let pins = backup.pinnedApps { pinnedApps = pins }
        for a in backup.apps { insert(a) }
        save()
    }

    /// Adds one backed-up app (and its keyword history) to the store.
    @discardableResult
    func insert(_ a: WorkspaceBackup.App) -> TrackedApp {
        let stub = StoreApp(id: a.appId, name: a.name, developer: a.developer, iconURL: a.iconURL.flatMap(URL.init(string:)))
        let app = TrackedApp(app: stub, country: a.country)
        app.addedAt = a.addedAt
        app.draftTitle = a.draftTitle
        app.draftSubtitle = a.draftSubtitle
        app.draftKeywords = a.draftKeywords
        app.competitors = a.competitorIds.map { CompetitorRef(id: $0, name: "App \($0)", developer: "", iconURL: nil) }
        context.insert(app)
        for k in a.keywords {
            let keyword = TrackedKeyword(term: k.term)
            keyword.addedAt = k.addedAt
            keyword.volume = k.volume
            keyword.difficulty = k.difficulty
            keyword.opportunity = k.opportunity
            keyword.resultCount = k.resultCount
            keyword.scoredAt = k.volume == nil ? nil : k.addedAt
            keyword.competitorPositions = Dictionary(uniqueKeysWithValues: k.competitorPositions.compactMap { key, v in Int(key).map { ($0, v) } })
            keyword.app = app
            app.keywords.append(keyword)
            for s in k.snapshots {
                let snap = RankSnapshot(date: s.date, position: s.position)
                snap.keyword = keyword
                keyword.snapshots.append(snap)
            }
            keyword.lastChecked = k.snapshots.last?.date
        }
        return app
    }

    /// Refreshes listing metadata and competitor names after a restore.
    func hydrateRestoredApps() async {
        for app in apps() {
            if let fresh = try? await client.lookup(id: app.appId, country: app.country) { app.update(from: fresh) }
            let ids = app.competitors.map(\.id)
            if let found = try? await client.lookup(ids: ids, country: app.country), !found.isEmpty {
                app.competitors = ids.map { id in
                    found.first { $0.id == id }.map { CompetitorRef(id: $0.id, name: $0.name, developer: $0.developer, iconURL: $0.iconURL?.absoluteString) }
                        ?? CompetitorRef(id: id, name: "App \(id)", developer: "", iconURL: nil)
                }
            }
        }
        save()
    }

    private var syncClient: CloudSyncClient {
        CloudSyncClient(endpoint: Config.syncEndpoint, anonKey: Config.supabasePublishableKey,
                        deviceId: identity.deviceId, deviceSecret: identity.secret)
    }

    @ObservationIgnored private var backupTask: Task<Void, Never>?

    /// Debounced automatic backup after changes.
    func scheduleBackup() {
        guard autoBackup else { return }
        backupTask?.cancel()
        backupTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.backupNow(silent: true)
        }
    }

    func backupNow(silent: Bool = false) async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await syncClient.backup(makeBackup())
            lastBackup = Date()
            syncStatus = "Backed up"
        } catch {
            if !silent { syncStatus = error.localizedDescription }
        }
    }

    /// Restores from the cloud. Returns false when there was nothing to restore.
    @discardableResult
    func restoreFromCloud(using code: String? = nil) async throws -> Bool {
        if let code {
            guard let parsed = DeviceIdentity.parse(recoveryCode: code) else {
                throw CloudSyncClient.SyncError.server("That recovery code isn't valid. It starts with ASO1-.")
            }
            let client = CloudSyncClient(endpoint: Config.syncEndpoint, anonKey: Config.supabasePublishableKey,
                                         deviceId: parsed.deviceId, deviceSecret: parsed.secret)
            guard let backup = try await client.restore() else { return false }
            identity = parsed
            DeviceIdentity.save(parsed)
            importBackup(backup)
        } else {
            guard let backup = try await syncClient.restore() else { return false }
            importBackup(backup)
        }
        syncStatus = "Restored"
        await hydrateRestoredApps()
        return true
    }
}
