import SwiftUI
import SwiftData
import ASOKit

/// Home screen: how each tracked app is doing today, in plain sentences.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    MacPageTitle(title: "Today")
                    HStack(alignment: .center) {
                        Text("\(Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) · \(Storefront.forCode(model.defaultCountry).name)")
                            .font(.body).foregroundStyle(DS.textSecondary)
                        Spacer()
                        if !apps.isEmpty { refreshButton }
                    }
                }
                if let p = refreshSummary {
                    Label(p, systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline).foregroundStyle(DS.textSecondary)
                }
                if apps.isEmpty {
                    emptyState
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Heading("Your apps")
                        ForEach(apps) { app in
                            Button { model.openApp(app) } label: { TodayAppCard(app: app) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("todayApp")
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Heading("Worth knowing")
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(Array(insights.enumerated()), id: \.offset) { _, item in
                                InsightRow(tone: item.0, text: item.1)
                            }
                        }
                        .card(padding: 18)
                    }
                    Button { model.showAddApp = true } label: { Label("Track another app", systemImage: "plus") }
                        .buttonStyle(.primary(fullWidth: true))
                        .accessibilityIdentifier("trackAnotherApp")
                }
            }
            .screenColumn()
        }
        .canvasBackground()
        .navigationTitle("Today")
        .largeTitle()
        .refreshable { await model.refreshAll() }
    }

    private var refreshButton: some View {
        Button { Task { await model.refreshAll() } } label: {
            Image(systemName: "arrow.clockwise")
                .font(.body.weight(.semibold))
                .foregroundStyle(DS.accent)
                .frame(width: 44, height: 44)
                .background(DS.card, in: Circle())
                .overlay(Circle().strokeBorder(DS.border))
        }
        .buttonStyle(.plain)
        .disabled(model.isRefreshingAny)
        .accessibilityLabel("Check everything again")
        .accessibilityIdentifier("refreshAll")
    }

    private var refreshSummary: String? {
        guard let p = model.refreshing.values.first else { return nil }
        return "Checking “\(p.current)” · \(p.done) of \(p.total)"
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "app.badge")
                .font(.system(size: 34, weight: .semibold)).foregroundStyle(DS.accent)
                .accessibilityHidden(true)
            Text("Track your first app").font(.title2.weight(.bold)).foregroundStyle(DS.text)
            Text("Add any app from the App Store — yours or a competitor's. Each morning you'll see where it ranks in the charts and which searches it shows up for.")
                .font(.body).foregroundStyle(DS.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { model.showAddApp = true } label: { Label("Track an app", systemImage: "plus") }
                .buttonStyle(.primary(fullWidth: true))
                .accessibilityIdentifier("emptyTrackApp")
        }
        .card(padding: 20)
    }

    /// Up to four plain-sentence notes: chart moves, search moves, wins.
    private var insights: [(InsightRow.Tone, String)] {
        var out: [(InsightRow.Tone, String)] = []
        for app in apps {
            guard let h = model.cachedChartHistory(app, kind: app.defaultChartKind, range: .h24) else { continue }
            if let d = h.windowChange(category: true), d != 0, h.current(category: true) != nil {
                out.append((d > 0 ? .up : .down, "\(app.name) \(d > 0 ? "moved up" : "dropped") \(abs(d)) place\(abs(d) == 1 ? "" : "s") in \(app.categoryName) in the last 24 hours."))
            } else if let r = h.current(category: true), r <= 10 {
                out.append((.up, r == 1 ? "\(app.name) holds the top spot in \(app.categoryName)." : "\(app.name) is in the top 10 of \(app.categoryName), at #\(r)."))
            }
        }
        let moves = model.movers(limit: 2)
        for m in moves.up {
            out.append((.up, "\(m.keyword.app?.name ?? "Your app") moved up \(m.change) place\(m.change == 1 ? "" : "s") when people search “\(m.keyword.term)”."))
        }
        for m in moves.down {
            out.append((.down, "\(m.keyword.app?.name ?? "Your app") dropped \(abs(m.change)) place\(abs(m.change) == 1 ? "" : "s") when people search “\(m.keyword.term)”."))
        }
        if let best = model.allKeywords().filter({ $0.currentPosition == 1 }).first, let name = best.app?.name {
            out.append((.info, "\(name) is the first result when people search “\(best.term)”."))
        }
        if out.isEmpty {
            out.append((.info, "Nothing has changed yet. Ranks are checked every hour for charts, and each time you open the app for searches."))
        }
        return Array(out.prefix(4))
    }
}

/// One app on Today: icon, name, chart position in words and today's change.
struct TodayAppCard: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp

    private var kind: ChartKind { app.defaultChartKind }
    private var history: ChartRankHistory? { model.cachedChartHistory(app, kind: kind, range: .h24) }

    var body: some View {
        HStack(spacing: 14) {
            AppIcon(url: app.iconURL, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name).font(.body.weight(.bold)).foregroundStyle(DS.text).lineLimit(2)
                Text(positionLine).font(.subheadline).foregroundStyle(DS.text)
                HStack(spacing: 6) {
                    Text("Top \(kind.title) ·").font(.subheadline).foregroundStyle(DS.textSecondary)
                    let delta = history?.windowChange(category: history?.current(category: true) != nil)
                    if RankWords.change(delta) != nil {
                        ChangeLabel(delta: delta)
                        Text("today").font(.subheadline).foregroundStyle(DS.textSecondary)
                    } else {
                        Text(history == nil ? "checking…" : "no change today").font(.subheadline).foregroundStyle(DS.textSecondary)
                    }
                }
                if model.isRefreshing(app) {
                    ProgressView().controlSize(.small)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.body.weight(.bold)).foregroundStyle(DS.textTertiary)
                .accessibilityHidden(true)
        }
        .card(padding: 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(app.name)")
        .task(id: app.appId) {
            if history == nil { try? await model.loadChartHistory(app, kind: kind, range: .h24) }
        }
    }

    private var positionLine: String {
        guard let h = history else { return "\(app.categoryName) · \(app.storefront.name)" }
        switch (h.current(category: true), h.current(category: false)) {
        case let (c?, a?): return "#\(c) in \(app.categoryName) · #\(a) overall"
        case let (c?, nil): return "#\(c) in \(app.categoryName)"
        case let (nil, a?): return "#\(a) overall"
        default: return "Not in the top 100 of \(app.categoryName) yet"
        }
    }
}
