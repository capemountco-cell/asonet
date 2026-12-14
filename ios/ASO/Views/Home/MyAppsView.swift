import SwiftUI
import SwiftData
import ASOKit

/// Home: every tracked app with today's chart rank, rating, reach and keywords.
struct MyAppsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    MacPageTitle(title: "My apps")
                    Text(subtitle).font(.body).foregroundStyle(DS.textSecondary)
                }
                if apps.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                        ForEach(apps) { app in
                            Button { model.openApp(app) } label: { AppSummaryCard(app: app) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("todayApp")
                        }
                    }
                    Button { model.showAddApp = true } label: { Label("Track an app", systemImage: "plus") }
                        .buttonStyle(.secondaryTinted(fullWidth: true))
                        .accessibilityIdentifier("trackAnotherApp")
                }
            }
            .screenColumn(maxWidth: 1100)
        }
        .canvasBackground()
        .navigationTitle("My apps")
        .largeTitle()
        .refreshable {
            await model.loadCountryRanks(for: apps)
            await model.refreshAll()
        }
        .shellToolbar()
        .task(id: apps.map(\.appId)) {
            await model.loadCountryRanks(for: apps)
        }
    }

    private var subtitle: String {
        let n = apps.count
        let base = "\(n) app\(n == 1 ? "" : "s") · ranks recorded every hour in 174 countries"
        if let p = model.refreshing.values.first { return "Checking “\(p.current)” · \(p.done) of \(p.total)" }
        return n == 0 ? "Ranks recorded every hour in 174 countries" : base
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "app.badge")
                .font(.system(size: 34, weight: .semibold)).foregroundStyle(DS.accent)
                .accessibilityHidden(true)
            Text("Track your first app").font(.title2.weight(.bold)).foregroundStyle(DS.text)
            Text("Add any app from the App Store — yours or a competitor's. You'll see where it ranks in the charts in every country, and where it shows up when people search.")
                .font(.body).foregroundStyle(DS.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { model.showAddApp = true } label: { Label("Track an app", systemImage: "plus") }
                .buttonStyle(.primary(fullWidth: true))
                .accessibilityIdentifier("emptyTrackApp")
        }
        .card(padding: 20)
    }
}

/// One tracked app on the home screen.
struct AppSummaryCard: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp

    var body: some View {
        let head = model.headline(app.appId, country: app.country)
        let reach = model.chartingCountries(app.appId)
        let top10 = app.keywords.filter { ($0.currentPosition ?? 999) <= 10 }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AppIcon(url: app.iconURL, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.body.weight(.bold)).foregroundStyle(DS.text).lineLimit(1)
                    Text("\(app.categoryName) · \(app.storefront.flag) \(app.storefront.name)")
                        .font(.subheadline).foregroundStyle(DS.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if model.isRefreshing(app) { ProgressView().controlSize(.small) }
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(DS.textTertiary)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                MiniStat(label: head.map { "Top \($0.kind.title)" } ?? "Chart rank",
                         value: head.map { "#\($0.rank)" } ?? (model.countryRanks[app.appId] == nil ? "…" : "–"))
                MiniStat(label: "Rating", value: app.rating.map { String(format: "%.1f★", $0) } ?? "–")
                MiniStat(label: "Charting in", value: reach.map { "\($0)" } ?? "…", unit: "countries")
                MiniStat(label: "Top 10 searches", value: app.keywords.isEmpty ? "–" : "\(top10)", unit: "of \(app.keywords.count)")
            }
        }
        .card(padding: 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(app.name)")
    }
}

/// Label over a big number, used in rows of four.
struct MiniStat: View {
    let label: String
    let value: String
    var unit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(DS.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(DS.text).lineLimit(1).minimumScaleFactor(0.7)
            if let unit { Text(unit).font(.caption2).foregroundStyle(DS.textTertiary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Settings and "track an app" buttons on every main screen.
struct ShellToolbarModifier: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.showAddApp = true } label: { Label("Track an app", systemImage: "plus") }
                    .accessibilityIdentifier("toolbarAddApp")
            }
            #if os(iOS)
            ToolbarItem(placement: .topBarLeading) {
                Button { model.showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    .accessibilityIdentifier("openSettings")
            }
            #endif
        }
    }
}

extension View {
    func shellToolbar() -> some View { modifier(ShellToolbarModifier()) }
}
