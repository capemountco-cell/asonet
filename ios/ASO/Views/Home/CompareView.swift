import SwiftUI
import SwiftData
import ASOKit

/// Put any apps on one chart: top-chart rank in one or more countries, or where
/// each shows up for a search, with Google Trends interest underneath.
struct CompareView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var tracked: [TrackedApp]

    enum Metric: String, Hashable { case chart, keyword }

    @State private var apps: [OverlayApp] = []
    @State private var seeded = false
    @State private var metric: Metric = .chart
    @State private var country = ""
    @State private var extraCountries: [String] = []
    @State private var term = ""
    @State private var submittedTerm = ""
    @State private var adding = false
    @State private var addingCountry = false
    @State private var newCountry = ""
    // Reset + undo
    @State private var undoApps: [OverlayApp]?
    @State private var undoToken = 0
    @State private var undoSeconds: UInt64 = 6
    // Saved views
    @State private var chartKind: ChartKind?
    @State private var chartCategory = false
    @State private var loadedView: SavedCompareView?
    @State private var restoreKind: ChartKind?
    @State private var restoreCategory: Bool?
    @State private var panelToken = 0
    @State private var saving = false
    @State private var browsing = false

    private var activeCountry: String { country.isEmpty ? model.defaultCountry : country }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    MacPageTitle(title: "Compare")
                    Text("Overlay as many apps as you like on one chart.").font(.body).foregroundStyle(DS.textSecondary)
                }
                Segments(options: [(Metric.chart, "Top chart rank"), (.keyword, "Search rank")], selection: $metric)
                appsCard
                HStack(spacing: 8) {
                    CountryPicker(country: $country)
                    if metric == .chart {
                        Button { addingCountry = true } label: { Label("Add a country", systemImage: "plus") }
                            .buttonStyle(.secondaryTinted(fullWidth: false))
                    }
                    Spacer(minLength: 0)
                }
                if metric == .chart, !extraCountries.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(extraCountries, id: \.self) { code in
                            let s = Storefront.forCode(code)
                            Chip(title: "\(s.flag) \(s.name)", systemImage: "xmark") { extraCountries.removeAll { $0 == code } }
                        }
                    }
                }
                if apps.isEmpty {
                    Text("Add apps above to compare them.").font(.body).foregroundStyle(DS.textSecondary)
                        .card(padding: 18)
                } else if metric == .chart {
                    ChartOverlayPanel(apps: apps, countries: [activeCountry] + extraCountries.filter { $0 != activeCountry },
                                      initialKind: apps.first.flatMap { model.headline($0.id, country: activeCountry)?.kind },
                                      onRemove: { removed in apps.removeAll { $0.id == removed.id } },
                                      savedKind: restoreKind, savedCategory: restoreCategory,
                                      onSettingsChange: { k, c in chartKind = k; chartCategory = c })
                        .id(panelToken)
                } else {
                    keywordInput
                    if submittedTerm.count >= 2 {
                        KeywordOverlayPanel(apps: apps, term: submittedTerm, country: activeCountry)
                    }
                }
            }
            .screenColumn(maxWidth: 1000)
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .overlay(alignment: .bottom) { undoToast }
        .animation(.spring(duration: 0.3), value: undoApps == nil)
        .canvasBackground()
        .navigationTitle("Compare")
        .largeTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { browsing = true } label: {
                    Label("Saved views", systemImage: model.savedViews.isEmpty ? "bookmark" : "bookmark.fill")
                }
                .accessibilityIdentifier("savedViews")
                .accessibilityValue("\(model.savedViews.count)")
            }
        }
        .shellToolbar()
        .onAppear {
            if !applyPending() { seed() }
            runAction()
        }
        .onChange(of: model.compareAction) { _, _ in runAction() }
        .onChange(of: model.pendingCompareView) { _, _ in _ = applyPending() }
        .sheet(isPresented: $saving) {
            SaveCompareViewSheet(draft: draft(), existing: loadedView) { saved in
                loadedView = saved
                saving = false
            }
        }
        .sheet(isPresented: $browsing) {
            SavedViewsSheet(currentId: loadedView?.id) { view in
                browsing = false
                load(view)
            }
        }
        .sheet(isPresented: $adding) { addSheet }
        .sheet(isPresented: $addingCountry) {
            NavigationStack {
                CountryList(country: $newCountry)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { addingCountry = false } } }
            }
            .sheetFrame(width: 420, height: 620)
        }
        .onChange(of: newCountry) { _, c in
            guard !c.isEmpty, c != activeCountry, !extraCountries.contains(c) else { return }
            extraCountries.append(c)
            newCountry = ""
        }
    }

    /// Starts with your apps and the first one's competitors.
    private func seed() {
        guard !seeded else { return }
        seeded = true
        if country.isEmpty { country = tracked.first?.country ?? model.defaultCountry }
        if model.compareMetric == "keyword" { metric = .keyword }
        var list = tracked.map { OverlayApp($0) }
        if let first = tracked.first {
            list += first.competitors.map { OverlayApp($0, genreId: first.genreId) }
            if submittedTerm.isEmpty, let k = first.sortedKeywords.first?.term { term = k; submittedTerm = k }
        }
        var seen = Set<Int>()
        apps = list.filter { seen.insert($0.id).inserted }.prefix(8).map { $0 }
    }

    private var appsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(title: "Apps", subtitle: apps.isEmpty ? "None yet" : "\(apps.count) on the chart") {
                if !apps.isEmpty {
                    Button(role: .destructive, action: resetApps) {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(DS.negativeSoft, in: Capsule())
                            .foregroundStyle(DS.negativeInk)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("compareReset")
                    .accessibilityHint("Removes every app from the chart")
                }
            }
            if let loadedView {
                Label(loadedView.label, systemImage: "bookmark.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(DS.accent).lineLimit(1)
            }
            FlowLayout(spacing: 8) {
                ForEach(Array(apps.enumerated()), id: \.element.id) { i, app in
                    HStack(spacing: 6) {
                        Circle().fill(SeriesPalette.color(i)).frame(width: 8, height: 8)
                        AppIcon(url: app.iconURL, size: 22)
                        Text(app.name).font(.subheadline.weight(.medium)).foregroundStyle(DS.text).lineLimit(1)
                        Button { apps.removeAll { $0.id == app.id } } label: {
                            Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(DS.textTertiary)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(app.name)")
                    }
                    .padding(.leading, 10).padding(.trailing, 2)
                    .frame(minHeight: 38)
                    .background(DS.cardRaised, in: Capsule())
                }
                Button { adding = true } label: { Label("Add app", systemImage: "plus") }
                    .buttonStyle(.secondaryTinted(fullWidth: false))
                    .accessibilityIdentifier("compareAddApp")
                if apps.isEmpty, !model.savedViews.isEmpty {
                    Button { browsing = true } label: { Label("Open a saved view", systemImage: "bookmark") }
                        .buttonStyle(.secondaryTinted(fullWidth: false))
                }
            }
        }
        .card(padding: 16)
    }

    private var keywordInput: some View {
        let suggestions = Array(Set(tracked.flatMap { $0.keywords.map(\.term) })).sorted().prefix(12)
        return VStack(alignment: .leading, spacing: 8) {
            SearchField(placeholder: "A search people type, e.g. photo editor", text: $term, identifier: "compareTerm") {
                submittedTerm = TextNormalizer.normalize(term)
            }
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(suggestions), id: \.self) { s in
                            Chip(title: s, isSelected: s == submittedTerm) { term = s; submittedTerm = s }
                        }
                    }
                }
            }
        }
    }

    // MARK: Reset

    /// One tap clears every app; Undo brings them back for a few seconds.
    private func resetApps() {
        guard !apps.isEmpty else { return }
        undoApps = apps
        undoToken += 1
        apps = []
        loadedView = nil
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }

    @ViewBuilder private var undoToast: some View {
        if let undoApps {
            HStack {
                Text("Cleared \(undoApps.count) app\(undoApps.count == 1 ? "" : "s")")
                    .font(.body).foregroundStyle(.white)
                Spacer()
                Button("Undo") {
                    apps = undoApps
                    self.undoApps = nil
                }
                .font(.body.weight(.bold)).foregroundStyle(Color(light: 0x93C5FD, dark: 0x93C5FD))
                .frame(minWidth: 64, minHeight: 44)
                .accessibilityIdentifier("compareUndo")
            }
            .padding(.leading, 16).padding(.trailing, 6)
            .frame(maxWidth: 520)
            .background(Color(light: 0x0F172A, dark: 0x1D222B), in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            .padding(.horizontal, 16).padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: undoToken) {
                try? await Task.sleep(nanoseconds: undoSeconds * 1_000_000_000)
                if !Task.isCancelled { self.undoApps = nil }
            }
        }
    }

    // MARK: Saved views

    @ViewBuilder private var bottomBar: some View {
        if !apps.isEmpty, undoApps == nil {
            Button { saving = true } label: {
                Label(loadedView == nil ? "Save this view" : "Save changes", systemImage: "bookmark")
            }
            .buttonStyle(.primary(fullWidth: true))
            .frame(maxWidth: 520)
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
            .accessibilityIdentifier("compareSave")
        }
    }

    /// The screen as it is now, ready to save.
    private func draft() -> SavedCompareView {
        let m = metric == .chart ? "chart" : "keyword"
        let t = submittedTerm.isEmpty ? nil : submittedTerm
        return SavedCompareView(
            id: loadedView?.id ?? UUID().uuidString.lowercased(),
            label: loadedView?.label ?? SavedCompareView.suggestedLabel(appNames: apps.map(\.name), metric: m, term: t),
            metric: m, country: activeCountry, extraCountries: extraCountries, term: t,
            chartKind: (chartKind ?? .topFree).rawValue, category: chartCategory, range: model.rankRange.rawValue,
            apps: apps.map { .init(id: $0.id, name: $0.name, iconURL: $0.iconURL?.absoluteString, genreId: $0.genreId) })
    }

    /// Launch-option actions (screenshot tour).
    private func runAction() {
        guard let action = model.compareAction else { return }
        model.compareAction = nil
        switch action {
        case "saved": browsing = true
        case "save": saving = true
        case "reset":
            undoSeconds = 120 // keep the toast up for the screenshot
            resetApps()
        default: break
        }
    }

    private func applyPending() -> Bool {
        guard let view = model.pendingCompareView else { return false }
        model.pendingCompareView = nil
        seeded = true
        load(view)
        return true
    }

    private func load(_ view: SavedCompareView) {
        apps = view.apps.map { OverlayApp(id: $0.id, name: $0.name, iconURL: $0.iconURL.flatMap(URL.init(string:)), genreId: $0.genreId) }
        metric = view.metric == "keyword" ? .keyword : .chart
        country = view.country
        extraCountries = view.extraCountries
        if let t = view.term { term = t; submittedTerm = t }
        restoreKind = view.chartKind.flatMap(ChartKind.init(rawValue:))
        restoreCategory = view.category
        if let r = view.range.flatMap(ChartRange.init(rawValue:)) { model.rankRange = r }
        undoApps = nil
        loadedView = view
        panelToken += 1
    }

    private var addSheet: some View {
        NavigationStack {
            ScrollView {
                AppSearchPanel(country: activeCountry, actionTitle: "Add", excludedIds: Set(apps.map(\.id))) { picked in
                    if !apps.contains(where: { $0.id == picked.id }) { apps.append(OverlayApp(picked)) }
                    adding = false
                }
                .padding(DS.gutter)
            }
            .canvasBackground()
            .navigationTitle("Add an app")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { adding = false } } }
        }
        .sheetFrame()
    }
}
