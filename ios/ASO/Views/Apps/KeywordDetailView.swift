import SwiftUI
import Charts
import ASOKit

struct KeywordDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let keyword: TrackedKeyword
    @State private var analysis: KeywordAnalysis?
    @State private var loading = false
    @State private var error: String?
    @State private var checking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(keyword.app.map { "\($0.storefront.flag) \($0.name)" } ?? "Keyword")
                    Text(keyword.term).font(.asoTitle).tracking(-0.6).foregroundStyle(.white)
                }
                .padding(.top, 8)

                rankPanel
                scoresPanel
                if let app = keyword.app, !app.competitors.isEmpty { competitorPanel(app) }
                serpPanel

                Button(role: .destructive) {
                    model.deleteKeyword(keyword)
                    dismiss()
                } label: { Label("Stop tracking keyword", systemImage: "trash") }
                    .buttonStyle(.pill(.ghost, size: .medium))
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 40)
        }
        .asoBackground()
        .navigationTitle(keyword.term)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var rankPanel: some View {
        let snapshots = keyword.sortedSnapshots
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow("Current rank")
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(keyword.currentPosition.map { "#\($0)" } ?? "Not in top 200")
                            .font(.system(size: keyword.currentPosition == nil ? 26 : 44, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        ChangeIndicator(change: keyword.change)
                    }
                }
                Spacer()
                Button {
                    checking = true
                    Task { await model.refresh(keyword: keyword); checking = false }
                } label: {
                    if checking { ProgressView().tint(.black) } else { Label("Check", systemImage: "arrow.clockwise") }
                }
                .buttonStyle(.pill(.primary, size: .small, fullWidth: false))
                .disabled(checking)
            }
            if snapshots.filter({ $0.position != nil }).count >= 2 {
                Chart(snapshots.filter { $0.position != nil }, id: \.date) { s in
                    LineMark(x: .value("Date", s.date), y: .value("Rank", s.position ?? 200))
                        .foregroundStyle(Theme.accent3)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Date", s.date), y: .value("Rank", s.position ?? 200))
                        .foregroundStyle(.white)
                        .symbolSize(24)
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel { if let v = value.as(Int.self) { Text("#\(v)").foregroundStyle(Theme.textTertiary) } }
                    }
                }
                .chartXAxis { AxisMarks { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Theme.textTertiary) } }
                .frame(height: 170)
            } else {
                Text(keyword.lastChecked == nil ? "Not checked yet. Tap Check to search the App Store now." : "Rank history appears after two checks on different days.")
                    .font(.asoCaption).foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 12) {
                StatBlock(value: keyword.bestPosition.map { "#\($0)" } ?? "—", label: "Best rank")
                StatBlock(value: "\(keyword.snapshots.count)", label: "Checks")
                StatBlock(value: keyword.lastChecked?.formatted(.relative(presentation: .named)) ?? "Never", label: "Last check")
            }
            if let err = keyword.lastError { ErrorBanner(message: err) }
        }
        .glassPanel()
    }

    private var scoresPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Eyebrow("Keyword scores")
            ScoreMeter(title: "Volume", value: keyword.volume)
            ScoreMeter(title: "Difficulty", value: keyword.difficulty, inverted: true)
            ScoreMeter(title: "Opportunity", value: keyword.opportunity)
            Text(explanation).font(.asoCaption).foregroundStyle(Theme.textSecondary).lineSpacing(2)
            if let scored = keyword.scoredAt {
                Text("Scored \(scored.formatted(.relative(presentation: .named))) · \(keyword.resultCount ?? 0) apps compete").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
            }
        }
        .glassPanel()
    }

    private var explanation: String {
        guard let v = keyword.volume, let d = keyword.difficulty, let o = keyword.opportunity else {
            return "Scores are calculated on the first check: volume from how early Apple's autocomplete suggests the term, difficulty from the strength of the top-10 apps."
        }
        let vol = v >= 50 ? "a popular search" : v >= 25 ? "a moderate search" : "a niche search"
        let diff = d >= 60 ? "dominated by strong, well-reviewed apps" : d >= 35 ? "moderately competitive" : "open to newer apps"
        let verdict = o >= 50 ? "A strong target — put it in your title or subtitle." : o >= 25 ? "Worth covering in your keyword field." : "Low payoff right now; keep it only if it's highly relevant."
        return "This is \(vol), \(diff). \(verdict)"
    }

    private func competitorPanel(_ app: TrackedApp) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("Competitors for this keyword")
            ForEach(app.competitors) { c in
                HStack(spacing: 12) {
                    AppIconView(url: c.iconURL.flatMap(URL.init(string:)), size: 36)
                    Text(c.name).font(.asoBody).foregroundStyle(.white).lineLimit(1)
                    Spacer()
                    RankBadge(position: keyword.competitorPositions[c.id])
                }
                .frame(minHeight: 48)
            }
        }
        .glassPanel()
    }

    private var serpPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Eyebrow("Top results now")
                Spacer()
                if loading { ProgressView().tint(.white) }
            }
            if let analysis {
                ForEach(Array(analysis.topResults.prefix(10).enumerated()), id: \.element.id) { index, app in
                    SerpRow(rank: index + 1, app: app, keyword: keyword.term, highlight: app.id == keyword.app?.appId)
                }
            } else if let error {
                ErrorBanner(message: error) { Task { await loadSERP() } }
            } else {
                Button { Task { await loadSERP() } } label: { Label("Load top 10 apps", systemImage: "list.number") }
                    .buttonStyle(.pill(.secondary, size: .medium))
                    .disabled(loading)
            }
        }
        .glassPanel()
    }

    private func loadSERP() async {
        guard let app = keyword.app else { return }
        loading = true
        defer { loading = false }
        do {
            let a = try await model.client.analyze(keyword.term, country: app.country)
            analysis = a
            model.apply(score: a.score, to: keyword)
            model.save()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// One search result row with rank, icon, ratings and a title-match tag.
struct SerpRow: View {
    let rank: Int
    let app: StoreApp
    let keyword: String
    var highlight = false
    var body: some View {
        HStack(spacing: 12) {
            Text("\(rank)").font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Theme.textTertiary).frame(width: 24)
            AppIconView(url: app.iconURL, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.asoBodyMedium).foregroundStyle(highlight ? Theme.positive : .white).lineLimit(1)
                HStack(spacing: 6) {
                    if let c = app.ratingCount {
                        Text("\(c.formatted(.number.notation(.compactName))) ratings").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                    }
                    if Scoring.titleTargets(app.name, keyword: keyword) {
                        Text("TITLE MATCH").font(.system(size: 9, weight: .bold)).kerning(0.8)
                            .foregroundStyle(Theme.accent).padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Theme.accent.opacity(0.15), in: Capsule())
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}
