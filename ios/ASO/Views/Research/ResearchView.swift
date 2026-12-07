import SwiftUI
import SwiftData
import ASOKit

struct ResearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var hints: [String] = []
    @State private var hintTask: Task<Void, Never>?
    @State private var path: [String] = []
    @State private var country = ""
    @FocusState private var focused: Bool

    private var activeCountry: String { country.isEmpty ? model.defaultCountry : country }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PageHeader(eyebrow: "Keyword research", title: "Find what people search", subtitle: "Volume, difficulty and the apps you're up against — for any search term.")
                    GlassField(placeholder: "Try “habit tracker”", text: $query, systemImage: "magnifyingglass", submitLabel: .search, identifier: "researchField") { open(query) }
                        .focused($focused)
                        .onChange(of: query) { _, newValue in loadHints(newValue) }
                    CountryMenu(country: $country)

                    if !hints.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Eyebrow("App Store suggestions")
                                .padding(.bottom, 6)
                            ForEach(Array(hints.enumerated()), id: \.offset) { index, hint in
                                Button { open(hint) } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "magnifyingglass").foregroundStyle(Theme.textTertiary)
                                        Text(hint).font(.system(size: 17)).foregroundStyle(.white)
                                        Spacer()
                                        Text("#\(index + 1)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                                    }
                                    .frame(minHeight: 52)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if index < hints.count - 1 { Divider().overlay(Theme.hairline) }
                            }
                        }
                        .glassPanel(padding: 16)
                    }

                    if query.isEmpty && !model.recentSearches.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Eyebrow("Recent")
                                Spacer()
                                Button("Clear") { model.recentSearches = [] }
                                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textSecondary).frame(minHeight: 44)
                            }
                            FlowLayout(spacing: 8) {
                                ForEach(model.recentSearches, id: \.self) { term in
                                    Chip(title: term, systemImage: "clock.arrow.circlepath", isSelected: false) { open(term) }
                                }
                            }
                        }
                    }

                    if query.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Eyebrow("How to read the scores")
                            legend("Volume", "How often people search it, from how early Apple's autocomplete offers it.")
                            legend("Difficulty", "How strong the top-10 apps are (ratings) and how many target it in their title.")
                            legend("Opportunity", "High volume and low difficulty — the keywords worth chasing first.")
                        }
                        .glassPanel()
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .asoBackground()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { term in
                KeywordAnalysisView(term: term, country: activeCountry) { open($0) }
            }
        }
    }

    private func legend(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.asoBodyMedium).foregroundStyle(.white)
            Text(text).font(.asoCaption).foregroundStyle(Theme.textSecondary)
        }
    }

    private func open(_ term: String) {
        let t = TextNormalizer.normalize(term)
        guard !t.isEmpty else { return }
        focused = false
        model.rememberSearch(t)
        path.append(t)
    }

    private func loadHints(_ text: String) {
        hintTask?.cancel()
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { hints = []; return }
        let c = activeCountry
        hintTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let result = (try? await model.client.hints(t, country: c)) ?? []
            guard !Task.isCancelled else { return }
            hints = result
        }
    }
}

struct KeywordAnalysisView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    let term: String
    let country: String
    let onOpen: (String) -> Void

    @State private var analysis: KeywordAnalysis?
    @State private var error: String?
    @State private var showPicker = false
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow("\(Storefront.forCode(country).flag) \(Storefront.forCode(country).name)")
                        Text(term).font(.asoTitle).tracking(-0.6).foregroundStyle(.white)
                    }
                    .padding(.top, 8)

                    if let analysis {
                        scores(analysis)
                        if !analysis.relatedSearches.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Eyebrow("Related searches")
                                FlowLayout(spacing: 8) {
                                    ForEach(analysis.relatedSearches, id: \.self) { s in
                                        Chip(title: s, isSelected: false) { onOpen(s) }
                                    }
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Eyebrow("Top results")
                            ForEach(Array(analysis.topResults.prefix(25).enumerated()), id: \.element.id) { index, app in
                                SerpRow(rank: index + 1, app: app, keyword: term, highlight: apps.contains { $0.appId == app.id })
                                if index < min(analysis.topResults.count, 25) - 1 { Divider().overlay(Theme.hairline) }
                            }
                        }
                        .glassPanel()
                    } else if let error {
                        ErrorBanner(message: error) { Task { await load() } }
                    } else {
                        VStack(spacing: 14) {
                            ProgressView().tint(.white)
                            Text("Searching the App Store and probing autocomplete…").font(.asoCaption).foregroundStyle(Theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 24)
            }
            BottomBar {
                if let toast {
                    Text(toast).font(.asoCaption).foregroundStyle(Theme.positive).transition(.opacity)
                }
                Button { trackTapped() } label: { Label("Track this keyword", systemImage: "plus") }
                    .buttonStyle(.pill)
                    .disabled(apps.isEmpty && analysis == nil)
            }
        }
        .asoBackground()
        .navigationTitle(term)
        .navigationBarTitleDisplayMode(.inline)
        .task { if analysis == nil { await load() } }
        .confirmationDialog("Track “\(term)” for…", isPresented: $showPicker, titleVisibility: .visible) {
            ForEach(apps) { app in
                Button("\(app.storefront.flag) \(app.name)") { track(for: app) }
            }
        }
    }

    private func scores(_ a: KeywordAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                bigScore("Volume", a.score.volume, inverted: false)
                bigScore("Difficulty", a.score.difficulty, inverted: true)
                bigScore("Opportunity", a.score.opportunity, inverted: false)
            }
            Divider().overlay(Theme.hairline)
            HStack(spacing: 12) {
                StatBlock(value: "\(a.score.resultCount)\(a.score.resultCount >= 200 ? "+" : "")", label: "Competing apps")
                StatBlock(value: reachText(a.suggest), label: "Autocomplete")
                StatBlock(value: "\(a.topResults.prefix(10).filter { Scoring.titleTargets($0.name, keyword: term) }.count)/10", label: "Titles target it")
            }
        }
        .glassPanel()
    }

    private func bigScore(_ title: String, _ value: Int, inverted: Bool) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 7)
                Circle().trim(from: 0, to: CGFloat(value) / 100)
                    .stroke(Theme.scoreColor(value, inverted: inverted), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(value)").font(.system(size: 24, weight: .semibold, design: .rounded)).foregroundStyle(.white)
            }
            .frame(width: 78, height: 78)
            Eyebrow(title)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(value) out of 100")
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
        let matching = apps
        if matching.isEmpty {
            model.selectedTab = .apps
            return
        }
        if matching.count == 1 { track(for: matching[0]) } else { showPicker = true }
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
