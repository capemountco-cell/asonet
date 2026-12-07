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

    enum Tab: Hashable { case apps, research, optimize, charts }

    let context: ModelContext
    let client: AppStoreClient

    var selectedTab: Tab = .apps
    /// App picked for the Optimize tab (by persistent id).
    var optimizeAppID: PersistentIdentifier?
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
    private(set) var identity: DeviceIdentity

    private enum Keys {
        static let country = "aso.country", onboarded = "aso.onboarded", autoBackup = "aso.autoBackup"
        static let lastBackup = "aso.lastBackup", recent = "aso.recentSearches"
    }

    init(context: ModelContext, client: AppStoreClient = .shared, defaults: UserDefaults = .standard, identity: DeviceIdentity? = nil) {
        self.context = context
        self.client = client
        defaultCountry = defaults.string(forKey: Keys.country) ?? (Locale.current.region?.identifier.lowercased()).map { Storefront.forCode($0).code } ?? "us"
        hasOnboarded = defaults.bool(forKey: Keys.onboarded)
        autoBackup = defaults.object(forKey: Keys.autoBackup) as? Bool ?? true
        lastBackup = defaults.object(forKey: Keys.lastBackup) as? Date
        recentSearches = defaults.stringArray(forKey: Keys.recent) ?? []
        self.identity = identity ?? DeviceIdentity.loadOrCreate()
    }

    // MARK: Queries

    func apps() -> [TrackedApp] {
        (try? context.fetch(FetchDescriptor<TrackedApp>(sortBy: [SortDescriptor(\.addedAt)]))) ?? []
    }

    func app(appId: Int, country: String) -> TrackedApp? {
        apps().first { $0.appId == appId && $0.country == country }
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
        refreshing[id] = RefreshProgress(done: 0, total: keywords.count, current: "Updating listing")
        defer { refreshing[id] = nil }
        lastError = nil

        if let fresh = try? await client.lookup(id: app.appId, country: app.country) {
            app.update(from: fresh)
        }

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
        let results = try await client.search(keyword.term, country: app.country)
        record(results: results, for: keyword, in: app)
        if rescore {
            let reach = await client.suggestReach(keyword.term, country: app.country)
            apply(score: Scoring.score(KeywordStats(keyword: keyword.term, resultCount: results.count, top10: Array(results.prefix(10)), suggest: reach)), to: keyword)
        }
    }

    /// Stores today's ranking (replacing an earlier check from the same day).
    func record(results: [StoreApp], for keyword: TrackedKeyword, in app: TrackedApp, at date: Date = Date()) {
        let position = Scoring.position(of: app.appId, in: results)
        let cal = Calendar.current
        for old in keyword.snapshots where cal.isDate(old.date, inSameDayAs: date) {
            context.delete(old)
        }
        keyword.snapshots.removeAll { cal.isDate($0.date, inSameDayAs: date) }
        let snap = RankSnapshot(date: date, position: position)
        snap.keyword = keyword
        keyword.snapshots.append(snap)
        var positions: [Int: Int] = [:]
        for competitor in app.competitors {
            if let p = Scoring.position(of: competitor.id, in: results) { positions[competitor.id] = p }
        }
        keyword.competitorPositions = positions
        keyword.resultCount = results.count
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
        WorkspaceBackup(apps: apps().map { app in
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
        })
    }

    /// Replaces local data with a backup. Competitor names are re-fetched lazily.
    func importBackup(_ backup: WorkspaceBackup) {
        deleteAll()
        for a in backup.apps {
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
        }
        save()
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
