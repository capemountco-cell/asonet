import SwiftUI
import Charts
import ASOKit

struct AppDetailView: View {
    enum Section: String, CaseIterable, Identifiable {
        case keywords = "Keywords", competitors = "Competitors", reviews = "Reviews", listing = "Listing"
        var id: String { rawValue }
    }
    enum SortKey: String, CaseIterable, Identifiable {
        case rank = "Rank", change = "Change", volume = "Volume", difficulty = "Difficulty", opportunity = "Opportunity", added = "Newest"
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let app: TrackedApp

    @State private var section: Section = .keywords
    @State private var sort: SortKey = .rank
    @State private var showAddKeywords = false
    @State private var showAddCompetitor = false
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                actions
                if let progress = model.refreshing[app.persistentModelID] {
                    RefreshProgressPanel(progress: progress)
                }
                visibilityPanel
                ChipRow(items: Section.allCases, title: { $0.rawValue }, selection: section) { section = $0 }
                switch section {
                case .keywords: keywordsSection
                case .competitors: CompetitorsSection(app: app, showAdd: $showAddCompetitor)
                case .reviews: ReviewsSection(app: app)
                case .listing: ListingSection(app: app)
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 40)
        }
        .refreshable { await model.refresh(app) }
        .asoBackground()
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { Task { await model.refresh(app, force: true) } } label: { Label("Refresh ranks & rescore", systemImage: "arrow.clockwise") }
                    if let url = app.storeURL { Button { openURL(url) } label: { Label("Open in App Store", systemImage: "arrow.up.right.square") } }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Stop tracking", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 20)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("More")
            }
        }
        .sheet(isPresented: $showAddKeywords) { AddKeywordsSheet(app: app) }
        .sheet(isPresented: $showAddCompetitor) {
            CompetitorPickerSheet(app: app)
        }
        .confirmationDialog("Stop tracking \(app.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete app and its rank history", role: .destructive) {
                model.deleteApp(app)
                dismiss()
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            AppIconView(url: app.iconURL, size: 84)
            VStack(alignment: .leading, spacing: 6) {
                Text(app.name).font(.asoTitle2).foregroundStyle(.white).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                Text(app.developer).font(.asoCaption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                HStack(spacing: 8) {
                    if let r = app.rating {
                        StarRating(rating: r, size: 11)
                        Text(String(format: "%.1f", r)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    }
                    if let c = app.ratingCount {
                        Text("(\(c.formatted(.number.notation(.compactName))))").font(.system(size: 13)).foregroundStyle(Theme.textTertiary)
                    }
                }
                HStack(spacing: 6) {
                    Pill(text: "\(app.storefront.flag) \(app.country.uppercased())")
                    if let g = app.genre { Pill(text: g) }
                }
            }
        }
        .padding(.top, 8)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button {
                Task { await model.refresh(app) }
            } label: {
                Label(model.isRefreshing(app) ? "Refreshing…" : "Refresh ranks", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.pill(.primary, size: .medium))
            .disabled(model.isRefreshing(app) || app.keywords.isEmpty)

            Button { showAddKeywords = true } label: { Label("Keywords", systemImage: "plus") }
                .buttonStyle(.pill(.secondary, size: .medium))
        }
    }

    private var visibilityPanel: some View {
        let history = app.visibilityHistory(days: 30)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow("Visibility score")
                    Text(String(format: "%.1f", app.visibility)).font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Text("\(app.topTenCount) top-10").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.positive)
                    Text("\(app.rankedCount) of \(app.keywords.count) ranked").font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                }
            }
            if history.count >= 2 {
                Chart(history, id: \.date) { point in
                    AreaMark(x: .value("Day", point.date), y: .value("Visibility", point.value))
                        .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Day", point.date), y: .value("Visibility", point.value))
                        .foregroundStyle(Theme.accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: 0...max(10, (history.map(\.value).max() ?? 10) * 1.15))
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 7)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Theme.textTertiary) } }
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel().foregroundStyle(Theme.textTertiary)
                    }
                }
                .frame(height: 150)
            } else {
                Text("Traffic-weighted share of top positions across your keywords (0–100). The trend chart appears after checks on two different days.")
                    .font(.asoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
        .glassPanel()
    }

    // MARK: Keywords

    private var sortedKeywords: [TrackedKeyword] {
        let k = app.keywords
        switch sort {
        case .rank: return k.sorted { ($0.currentPosition ?? 999, $0.term) < ($1.currentPosition ?? 999, $1.term) }
        case .change: return k.sorted { ($0.change ?? 0) > ($1.change ?? 0) }
        case .volume: return k.sorted { ($0.volume ?? -1) > ($1.volume ?? -1) }
        case .difficulty: return k.sorted { ($0.difficulty ?? 999) < ($1.difficulty ?? 999) }
        case .opportunity: return k.sorted { ($0.opportunity ?? -1) > ($1.opportunity ?? -1) }
        case .added: return k.sorted { $0.addedAt > $1.addedAt }
        }
    }

    @ViewBuilder private var keywordsSection: some View {
        if app.keywords.isEmpty {
            EmptyStatePanel(systemImage: "text.magnifyingglass", title: "No keywords yet",
                            message: "Add the searches you want to rank for. We'll check your position daily.",
                            actionTitle: "Add keywords") { showAddKeywords = true }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Eyebrow("Sort by")
                    Spacer()
                    Menu {
                        Picker("Sort", selection: $sort) { ForEach(SortKey.allCases) { Text($0.rawValue).tag($0) } }
                    } label: {
                        HStack(spacing: 6) {
                            Text(sort.rawValue).font(.system(size: 15, weight: .semibold))
                            Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Theme.surfaceRaised, in: Capsule())
                    }
                }
                HStack {
                    Text("Keyword").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Vol").frame(width: 36)
                    Text("Diff").frame(width: 36)
                    Text("Rank").frame(width: 76, alignment: .trailing)
                }
                .font(.system(size: 11, weight: .semibold)).kerning(1.2).textCase(.uppercase)
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 16)
                LazyVStack(spacing: 8) {
                    ForEach(sortedKeywords) { keyword in
                        NavigationLink {
                            KeywordDetailView(keyword: keyword)
                        } label: {
                            KeywordRow(keyword: keyword)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("keywordRow")
                        .contextMenu {
                            Button { Task { await model.refresh(keyword: keyword) } } label: { Label("Check now", systemImage: "arrow.clockwise") }
                            Button { UIPasteboard.general.string = keyword.term } label: { Label("Copy", systemImage: "doc.on.doc") }
                            Button(role: .destructive) { model.deleteKeyword(keyword) } label: { Label("Remove", systemImage: "trash") }
                        }
                    }
                }
                Text("Long-press a keyword to check it now or remove it.").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

struct KeywordRow: View {
    let keyword: TrackedKeyword
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(keyword.term).font(.asoBodyMedium).foregroundStyle(.white).lineLimit(2)
                if keyword.lastError != nil {
                    Label("Check failed — retry later", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11)).foregroundStyle(Theme.warning)
                } else if keyword.lastChecked == nil {
                    Text("Not checked yet").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                } else if let best = keyword.bestPosition {
                    Text("Best #\(best)").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ScoreDot(value: keyword.volume)
            ScoreDot(value: keyword.difficulty, inverted: true)
            HStack(spacing: 6) {
                ChangeIndicator(change: keyword.change)
                RankBadge(position: keyword.currentPosition)
            }
            .frame(width: 96, alignment: .trailing)
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .frame(minHeight: 64)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous).strokeBorder(Theme.hairline))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Compact numeric score with colour cue.
struct ScoreDot: View {
    let value: Int?
    var inverted = false
    var body: some View {
        Text(value.map(String.init) ?? "–")
            .font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(value.map { Theme.scoreColor($0, inverted: inverted) } ?? Theme.textTertiary)
            .frame(width: 36)
    }
}

struct RefreshProgressPanel: View {
    let progress: AppModel.RefreshProgress
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow("Checking rankings")
                Spacer()
                Text("\(progress.done)/\(progress.total)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
            }
            ProgressView(value: progress.fraction).tint(.white)
            Text("“\(progress.current)” — Apple allows about 20 searches a minute, so this takes a moment.")
                .font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
        }
        .glassPanel(padding: 16)
    }
}

// MARK: - Add keywords

struct AddKeywordsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let app: TrackedApp
    @State private var text = ""
    @State private var suggestions: [String] = []
    @State private var loadingSuggestions = false
    @State private var picked: Set<String> = []

    private var candidates: [String] { AppModel.parseKeywordInput(text) + picked.sorted() }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        SheetHeader(eyebrow: app.name, title: "Add keywords") { dismiss() }
                        VStack(alignment: .leading, spacing: 10) {
                            Eyebrow("Type or paste")
                            TextField("", text: $text, prompt: Text("photo editor, collage maker, …").foregroundStyle(Theme.textTertiary), axis: .vertical)
                                .lineLimit(3...8)
                                .font(.system(size: 17))
                                .foregroundStyle(.white)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(16)
                                .frame(minHeight: 110, alignment: .topLeading)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.hairline))
                            Text("Separate with commas or new lines. Up to 5 words each.").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Eyebrow("Suggestions")
                                if loadingSuggestions { ProgressView().tint(.white).scaleEffect(0.8) }
                            }
                            if suggestions.isEmpty && !loadingSuggestions {
                                Text("No suggestions right now.").font(.asoCaption).foregroundStyle(Theme.textSecondary)
                            }
                            FlowLayout(spacing: 8) {
                                ForEach(suggestions, id: \.self) { s in
                                    Chip(title: s, systemImage: picked.contains(s) ? "checkmark" : "plus", isSelected: picked.contains(s)) {
                                        if picked.contains(s) { picked.remove(s) } else { picked.insert(s) }
                                    }
                                }
                            }
                        }
                        .glassPanel()
                    }
                    .padding(Theme.pagePadding)
                }
                .scrollDismissesKeyboard(.interactively)
                BottomBar {
                    Button(candidates.isEmpty ? "Add keywords" : "Add \(Set(candidates).count) keyword\(Set(candidates).count == 1 ? "" : "s")") {
                        model.addKeywords(candidates, to: app)
                        dismiss()
                        Task { await model.refresh(app) }
                    }
                    .buttonStyle(.pill)
                    .disabled(candidates.isEmpty)
                }
            }
            .asoBackground(aurora: false)
            .toolbar(.hidden, for: .navigationBar)
        }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .task { await loadSuggestions() }
    }

    private func loadSuggestions() async {
        loadingSuggestions = true
        defer { loadingSuggestions = false }
        let existing = Set(app.keywords.map(\.term))
        var out = KeywordIdeas.fromMetadata(name: app.name, description: app.appDescription, limit: 16)
        // Autocomplete for the leading words of the app name and its genre.
        let seeds = Array(TextNormalizer.contentTokens(app.name).prefix(2)) + [app.genre?.lowercased()].compactMap { $0 }
        for seed in seeds {
            if let hints = try? await model.client.hints(seed, country: app.country) { out.append(contentsOf: hints.prefix(6)) }
        }
        var seen = Set<String>()
        suggestions = out.map { TextNormalizer.normalize($0) }
            .filter { !$0.isEmpty && !existing.contains($0) && seen.insert($0).inserted }
            .prefix(30).map { $0 }
    }
}
