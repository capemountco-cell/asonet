import SwiftUI
import ASOKit

/// Top-chart rank over time for any number of apps in one or more countries.
struct ChartOverlayPanel: View {
    @Environment(AppModel.self) private var model
    let apps: [OverlayApp]
    let countries: [String]
    var title = "Top chart rank"
    /// Chart to open on (for example the one the app ranks best in).
    var initialKind: ChartKind?
    var onRemove: ((OverlayApp) -> Void)?

    @State private var kind: ChartKind = .topFree
    @State private var userPickedKind = false
    @State private var category = false
    @State private var loading = false
    @State private var error: String?

    private var range: ChartRange { model.rankRange }
    private var loadKey: String {
        "\(apps.map(\.id))-\(countries)-\(kind.rawValue)-\(range.rawValue)"
    }

    /// One line per app and country.
    var series: [OverlaySeries] {
        var out: [OverlaySeries] = []
        for app in apps {
            for c in countries {
                guard let h = model.cachedOverlay(app.id, country: c, kind: kind, range: range) else { continue }
                let pts = h.series(category: category).map { ChartPoint(date: $0.t, value: $0.value(for: range)) }
                let name = countries.count > 1 ? "\(app.name) \(Storefront.forCode(c).flag)" : app.name
                out.append(OverlaySeries(id: "\(app.id)-\(c)", name: name, iconURL: app.iconURL, points: pts))
            }
        }
        return out
    }

    var body: some View {
        @Bindable var model = model
        let lines = series
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Heading(title, subtitle: subtitle(lines))
                if loading { ProgressView().controlSize(.small) }
            }
            if lines.allSatisfy({ $0.points.isEmpty }) {
                Text(loading ? "Loading ranks…" : emptyText)
                    .font(.subheadline).foregroundStyle(DS.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .multilineTextAlignment(.center)
            } else {
                OverlayChart(series: lines)
            }
            if !lines.isEmpty {
                OverlayLegend(series: lines, onRemove: removeHandler)
            }
            HStack(spacing: 8) {
                FilterPill(title: "Top \(kind.title)", systemImage: "list.number") {
                    ForEach(ChartKind.allCases) { k in
                        Button("Top \(k.title)") { kind = k; userPickedKind = true }
                    }
                }
                Segments(options: [(false, "Overall"), (true, "Category")], selection: $category)
            }
            Segments(options: ChartRange.allCases.map { ($0, $0.title) }, selection: $model.rankRange)
            if let error { ErrorNote(message: error) }
        }
        .card(padding: 16)
        .onAppear {
            if !userPickedKind, let initialKind { kind = initialKind }
        }
        .onChange(of: initialKind) { _, newKind in
            // The best chart is known once country ranks load; follow it until the user picks one.
            if !userPickedKind, let newKind { kind = newKind }
        }
        .task(id: loadKey) { await load() }
    }

    private var removeHandler: ((OverlaySeries) -> Void)? {
        guard let onRemove else { return nil }
        let apps = self.apps
        return { line in
            if let app = apps.first(where: { line.id.hasPrefix("\($0.id)-") }) { onRemove(app) }
        }
    }

    private var emptyText: String {
        category ? "None of these apps are in the top 100 of their category for this period."
                 : "None of these apps are in the overall top 100 for this period. Try Category."
    }

    private func subtitle(_ lines: [OverlaySeries]) -> String {
        let n = lines.count
        return "\(n) line\(n == 1 ? "" : "s") · \(range.periodLabel)"
    }

    private func load() async {
        guard !apps.isEmpty else { return }
        loading = true
        error = nil
        defer { loading = false }
        for app in apps {
            for c in countries where model.cachedOverlay(app.id, country: c, kind: kind, range: range) == nil {
                if Task.isCancelled { return }
                do { try await model.loadOverlay(app.id, country: c, kind: kind, range: range, genreId: app.genreId) }
                catch where !error.isCancellation { self.error = error.localizedDescription }
                catch {}
            }
        }
    }
}

/// Where each app ranks when people search a term, over time, with Google Trends interest below.
struct KeywordOverlayPanel: View {
    @Environment(AppModel.self) private var model
    let apps: [OverlayApp]
    let term: String
    let country: String

    @State private var days = 30
    @State private var histories: [Int: [KeywordServerClient.HistoryPoint]] = [:]
    @State private var loading = false
    @State private var message: String?

    private var series: [OverlaySeries] {
        apps.map { app in
            let pts = (histories[app.id] ?? []).compactMap { p in p.position.map { ChartPoint(date: p.at, value: Double($0)) } }
            return OverlaySeries(id: "\(app.id)", name: app.name, iconURL: app.iconURL, points: pts)
        }
    }

    var body: some View {
        let lines = series
        let trends = model.cachedTrends(term, country: country)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Heading("Search rank for “\(term)”", subtitle: "\(Storefront.forCode(country).flag) \(Storefront.forCode(country).name) · last \(days) days")
                if loading { ProgressView().controlSize(.small) }
            }
            Segments(options: [(7, "7D"), (30, "30D"), (90, "90D")], selection: $days)
            if let message {
                Text(message).font(.subheadline).foregroundStyle(DS.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if lines.allSatisfy({ $0.points.isEmpty }) {
                Text(loading ? "Checking…" : "None of these apps are in the top 200 for this search yet.")
                    .font(.subheadline).foregroundStyle(DS.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                OverlayChart(series: lines)
                OverlayLegend(series: lines)
            }
            if let trends, trends.points.count > 1 {
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text("Google Trends interest").font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
                    Spacer()
                    if let i = trends.interest { Text("\(Int(i.rounded()))/100 now").font(.subheadline).foregroundStyle(DS.textSecondary).monospacedDigit() }
                }
                TrendsChart(points: trends.points)
            }
        }
        .card(padding: 16)
        .task(id: "\(apps.map(\.id))-\(term)-\(country)-\(days)") { await load() }
    }

    private func load() async {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2, !apps.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            // A check records today's positions for these apps (cached for 12 hours on the server).
            try await model.checkOnServer(t, country: country, appIds: apps.map(\.id))
            var found: [Int: [KeywordServerClient.HistoryPoint]] = [:]
            for app in apps {
                found[app.id] = try await model.keywordHistory(t, country: country, appId: app.id, days: days)
            }
            histories = found
            message = nil
            if model.cachedTrends(t, country: country) == nil { _ = try? await model.loadTrends(t, country: country) }
        } catch where error.isCancellation {
        } catch {
            message = AppModel.keywordMessage(error)
        }
    }
}
