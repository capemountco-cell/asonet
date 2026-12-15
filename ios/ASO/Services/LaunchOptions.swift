import Foundation
import ASOKit

/// Command-line launch options. They let CI (and power users) open a specific
/// screen and start tracking real apps without tapping through onboarding:
///
///     ASO -seedApps 570060128 -seedKeywords "learn spanish,language learning" -screen app
///
/// Everything still goes through the real App Store client and store.
struct LaunchOptions: Equatable {
    var screen: String?
    var seedApps: [Int] = []
    var seedKeywords: [String] = []
    var seedCompetitors = 0
    var research: String?
    var chartKind: String?
    var chartCategory: Int?
    var chartRange: String?
    var chartDevice: String?
    var country: String?
    var appearance: String?
    var darkTheme: String?

    var isEmpty: Bool { self == LaunchOptions() }

    static let current = parse(ProcessInfo.processInfo.arguments)

    static func parse(_ args: [String]) -> LaunchOptions {
        var o = LaunchOptions()
        func value(_ key: String) -> String? {
            guard let i = args.firstIndex(of: "-\(key)"), i + 1 < args.count else { return nil }
            let v = args[i + 1]
            return v.hasPrefix("-") ? nil : v
        }
        o.screen = value("screen")
        o.seedApps = value("seedApps")?.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? []
        o.seedKeywords = value("seedKeywords").map { raw in
            raw.components(separatedBy: CharacterSet(charactersIn: ",\n;"))
                .map { TextNormalizer.normalize($0) }
                .filter { !$0.isEmpty }
        } ?? []
        o.seedCompetitors = value("seedCompetitors").flatMap(Int.init) ?? 0
        o.research = value("research")
        o.chartKind = value("chartKind")
        o.chartCategory = value("chartCategory").flatMap(Int.init)
        o.chartRange = value("chartRange")
        o.chartDevice = value("chartDevice")
        o.country = value("country")
        o.appearance = value("appearance")
        o.darkTheme = value("darkTheme")
        return o
    }

    /// Written once seeding has finished, so scripts know the data is ready.
    static var seedMarkerURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("aso-seed-done")
    }
}

extension AppModel {
    func apply(launch o: LaunchOptions) async {
        guard !o.isEmpty else { return }
        if let c = o.country { defaultCountry = Storefront.forCode(c).code }
        if let a = o.appearance.flatMap(AppearanceMode.init(rawValue:)) { appearance = a }
        if let t = o.darkTheme.flatMap(DarkTheme.init(rawValue:)) { darkTheme = t }
        if let kind = o.chartKind, let k = ChartKind.allCases.first(where: { $0.title.lowercased() == kind.lowercased() || $0.rawValue == kind }) {
            chartKind = k
        }
        if let cat = o.chartCategory, let found = AppCategory.find(cat) {
            if found.isGameSubcategory {
                chartCategory = AppCategory.all.first { $0.id == AppCategory.gamesId }
                chartSubcategory = found
            } else {
                chartCategory = found
            }
        }
        if let d = o.chartDevice.flatMap(ChartDevice.init(rawValue:)) { chartDevice = d }
        if let r = o.chartRange.flatMap({ ChartRange(rawValue: $0.lowercased()) }) { rankRange = r }

        if !o.seedApps.isEmpty {
            hasOnboarded = true
            let country = defaultCountry
            for id in o.seedApps where app(appId: id, country: country) == nil {
                if let found = try? await client.lookup(id: id, country: country) {
                    addApp(found, country: country)
                }
            }
            if let first = apps().first {
                if !o.seedKeywords.isEmpty { addKeywords(o.seedKeywords, to: first) }
                if o.seedCompetitors > 0, first.competitors.isEmpty,
                   let term = (o.seedKeywords.first ?? first.sortedKeywords.first?.term),
                   let results = try? await client.search(term, country: country, limit: 15) {
                    for rival in results.filter({ $0.id != first.appId }).prefix(o.seedCompetitors) {
                        addCompetitor(rival, to: first)
                    }
                }
            }
            for app in apps() where app.lastRefreshed == nil {
                await refresh(app, force: true)
            }
            let marker = LaunchOptions.seedMarkerURL
            try? FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data("done".utf8).write(to: marker)
        }
        route(to: o)
    }

    /// Two labelled views built from the tracked apps, for the screenshot tour.
    private func seedSampleViews() {
        guard savedViews.isEmpty, let first = apps().first else { return }
        let mine = apps().map { SavedCompareView.App(id: $0.appId, name: $0.name, iconURL: $0.iconURLString, genreId: $0.genreId) }
        let rivals = first.competitors.map { SavedCompareView.App(id: $0.id, name: $0.name, iconURL: $0.iconURL, genreId: first.genreId) }
        let all = Array((mine + rivals).prefix(6))
        saveView(SavedCompareView(label: "\(first.name) vs rivals — Top Free", savedAt: Date().addingTimeInterval(-3 * 86_400), metric: "chart",
                                  country: first.country, chartKind: "topFree", category: true, range: "30d", apps: all))
        if let term = first.sortedKeywords.first?.term {
            saveView(SavedCompareView(label: "Search: \(term)", savedAt: Date().addingTimeInterval(-86_400), metric: "keyword",
                                      country: first.country, term: term, apps: Array(all.prefix(4))))
        }
        saveView(SavedCompareView(label: "Weekly check-in", metric: "chart", country: first.country,
                                  extraCountries: first.country == "gb" ? ["us"] : ["gb"], chartKind: "topGrossing", category: false,
                                  range: "7d", apps: Array(all.prefix(3))))
    }

    private func route(to o: LaunchOptions) {
        guard let screen = o.screen else { return }
        let first = apps().first
        switch screen {
        case "today", "overview", "apps": section = .apps
        case "apps-pinned":
            if let last = apps().last { pinnedApps = [pinKey(last)] }
            section = .apps
        case "compare": section = .compare
        case "compare-saved", "compare-save", "compare-reset":
            seedSampleViews()
            section = .compare
            compareAction = String(screen.dropFirst("compare-".count))
        case "compare-keyword":
            section = .compare
            compareMetric = "keyword"
        case "keywords": section = .keywords
        case "explore", "charts": section = .charts
        case "charts-end": section = .charts; scrollChartsToEnd = true
        case "store-sheet", "store-viewer":
            section = .charts
            previewStoreAppId = first?.appId ?? 284882215
            openScreenshotViewer = screen == "store-viewer"
        case "settings": showSettings = true
        case "countries":
            section = .apps
            paths[.apps] = [.countries]
        case "add-app": showAddApp = true
        case "research", "research-result":
            section = .charts
            paths[.charts] = [.research(o.research ?? "habit tracker")]
        case "keyword":
            let best = allKeywords().filter { $0.currentPosition != nil }.min { ($0.currentPosition ?? 999) < ($1.currentPosition ?? 999) }
            if let k = best ?? allKeywords().first, let app = k.app {
                openApp(app, tab: .keywords)
                open(.keyword(k.persistentModelID))
            }
        case "searches":
            if let first { openApp(first, tab: .keywords) }
        default:
            if screen.hasPrefix("app"), let first {
                let tabName = screen.split(separator: "-").dropFirst().first.map(String.init)
                openApp(first, tab: tabName.flatMap(AppModel.AppTab.init(rawValue:)))
            }
        }
    }
}
