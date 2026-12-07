import SwiftUI
import SwiftData
import ASOKit

/// Keyword explorer: autocomplete-driven search with scores for any term.
struct ResearchView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    @State private var query = ""
    @State private var hints: [String] = []
    @State private var hintTask: Task<Void, Never>?

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    SearchField(placeholder: "Search any keyword, e.g. habit tracker", text: $query, identifier: "researchField") { open(query) }
                        .onChange(of: query) { _, v in loadHints(v) }
                    HStack(spacing: 8) {
                        CountryPicker(country: Binding(get: { model.activeMarketCountry }, set: { model.marketCountry = $0 }))
                        Spacer()
                    }
                }

                if !hints.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        SectionTitle("App Store suggestions", subtitle: "In the order Apple's autocomplete shows them").padding(.bottom, 8)
                        ForEach(Array(hints.enumerated()), id: \.offset) { index, hint in
                            Button { open(hint) } label: {
                                HStack(spacing: 12) {
                                    Text("\(index + 1)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(DS.textTertiary).frame(width: 20)
                                    Text(hint).font(.body).foregroundStyle(DS.text)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(DS.textTertiary)
                                }
                                .frame(minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if index < hints.count - 1 { Divider() }
                        }
                    }
                    .card()
                }

                if query.isEmpty {
                    if !model.recentSearches.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle("Recent searches") {
                                Button("Clear") { model.recentSearches = [] }.font(.subheadline).frame(minHeight: DS.minTouch)
                            }
                            FlowLayout(spacing: 8) {
                                ForEach(model.recentSearches, id: \.self) { term in
                                    Chip(title: term, systemImage: "clock.arrow.circlepath") { open(term) }
                                }
                            }
                        }
                        .card()
                    }
                    let tracked = apps.flatMap(\.keywords).sorted { ($0.opportunity ?? 0) > ($1.opportunity ?? 0) }.prefix(12).map(\.term)
                    if !tracked.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle("From your keywords", subtitle: "Dig into related searches")
                            FlowLayout(spacing: 8) {
                                ForEach(Array(Set(tracked)).sorted(), id: \.self) { term in
                                    Chip(title: term) { open(term) }
                                }
                            }
                        }
                        .card()
                    }
                    guide
                }
            }
            .padding(DS.gutter)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .canvasBackground()
        .navigationTitle("Research")
        .onChange(of: model.marketCountry) { _, _ in loadHints(query) }
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("How scores work")
            legend("chart.bar.fill", DS.accent, "Volume", "How often people search it, estimated from how early Apple's autocomplete suggests it.")
            legend("shield.lefthalf.filled", DS.warning, "Difficulty", "How strong the top 10 apps are (ratings) and how many target the term in their title.")
            legend("sparkles", DS.positive, "Opportunity", "High volume with low difficulty. Chase these first.")
        }
        .card()
    }

    private func legend(_ icon: String, _ color: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
                Text(text).font(.footnote).foregroundStyle(DS.textSecondary)
            }
        }
    }

    private func open(_ term: String) {
        let t = TextNormalizer.normalize(term)
        guard !t.isEmpty else { return }
        model.rememberSearch(t)
        model.open(.research(t), in: .research)
    }

    private func loadHints(_ text: String) {
        hintTask?.cancel()
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { hints = []; return }
        let c = model.activeMarketCountry
        hintTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let result = (try? await model.client.hints(t, country: c)) ?? []
            guard !Task.isCancelled else { return }
            hints = result
        }
    }
}

/// Full analysis of one keyword: scores, related searches and top results.
struct KeywordAnalysisView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    let term: String

    @State private var analysis: KeywordAnalysis?
    @State private var error: String?
    @State private var showPicker = false
    @State private var toast: String?
    @State private var country = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(Storefront.forCode(country).flag) \(Storefront.forCode(country).name) App Store").font(.footnote).foregroundStyle(DS.textSecondary)
                    Text(term).font(.title.weight(.bold)).foregroundStyle(DS.text)
                }
                if let analysis {
                    scores(analysis)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 16, alignment: .top)], spacing: 16) {
                        topResults(analysis)
                        if !analysis.relatedSearches.isEmpty { related(analysis) }
                    }
                } else if let error {
                    ErrorNote(message: error) { Task { await load() } }
                } else {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Searching the App Store and probing autocomplete…").font(.footnote).foregroundStyle(DS.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                }
            }
            .padding(DS.gutter)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                if let toast { Text(toast).font(.footnote.weight(.medium)).foregroundStyle(DS.positive) }
                Button { trackTapped() } label: { Label(apps.isEmpty ? "Track an app first" : "Track this keyword", systemImage: "plus") }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("trackKeyword")
            }
            .padding(.horizontal, DS.gutter)
            .padding(.vertical, 10)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        .canvasBackground()
        .navigationTitle(term)
        .inlineTitle()
        .task(id: term) {
            if country.isEmpty { country = model.activeMarketCountry }
            if analysis == nil { await load() }
        }
        .confirmationDialog("Track “\(term)” for…", isPresented: $showPicker, titleVisibility: .visible) {
            ForEach(apps) { app in
                Button("\(app.storefront.flag) \(app.name)") { track(for: app) }
            }
        }
    }

    private func scores(_ a: KeywordAnalysis) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                ScoreRing(label: "Volume", value: a.score.volume)
                ScoreRing(label: "Difficulty", value: a.score.difficulty, inverted: true)
                ScoreRing(label: "Opportunity", value: a.score.opportunity)
            }
            Divider()
            HStack(spacing: 8) {
                fact("\(a.score.resultCount)\(a.score.resultCount >= 200 ? "+" : "")", "Competing apps")
                fact(reachText(a.suggest), "Autocomplete")
                fact("\(a.topResults.prefix(10).filter { Scoring.titleTargets($0.name, keyword: term) }.count)/10", "Titles target it")
            }
        }
        .card(padding: 20)
    }

    private func fact(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.dsMetric).monospacedDigit().foregroundStyle(DS.text).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(DS.textSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private func topResults(_ a: KeywordAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Top results", subtitle: "Who you're up against")
            ForEach(Array(a.topResults.prefix(20).enumerated()), id: \.element.id) { index, app in
                SerpRow(rank: index + 1, app: app, keyword: term, highlight: apps.contains { $0.appId == app.id })
                if index < min(a.topResults.count, 20) - 1 { Divider() }
            }
        }
        .card()
    }

    private func related(_ a: KeywordAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Related searches", subtitle: "Tap to analyse")
            FlowLayout(spacing: 8) {
                ForEach(a.relatedSearches, id: \.self) { s in
                    Chip(title: s) { model.open(.research(s), in: .research) }
                }
            }
        }
        .card()
    }

    private func reachText(_ r: SuggestReach) -> String {
        switch r {
        case let .hit(len, _): return "\(len) char\(len == 1 ? "" : "s")"
        case .listed: return "Full term"
        case .absent: return "Never"
        case .unavailable: return "n/a"
        }
    }

    private func load() async {
        error = nil
        do { analysis = try await model.client.analyze(term, country: country) } catch { self.error = error.localizedDescription }
    }

    private func trackTapped() {
        if apps.isEmpty { model.showAddApp = true; return }
        if apps.count == 1 { track(for: apps[0]) } else { showPicker = true }
    }

    private func track(for app: TrackedApp) {
        let added = model.addKeywords([term], to: app)
        if added > 0, let a = analysis, app.country == country, let kw = app.keywords.first(where: { $0.term == TextNormalizer.normalize(term) }) {
            model.apply(score: a.score, to: kw)
            model.save()
            Task { await model.refresh(keyword: kw) }
        }
        withAnimation { toast = added > 0 ? "Tracking for \(app.name)" : "Already tracked for \(app.name)" }
    }
}
