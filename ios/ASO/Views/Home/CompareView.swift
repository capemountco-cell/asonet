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
                                      initialKind: apps.first.flatMap { model.headline($0.id, country: activeCountry)?.kind }) { removed in
                        apps.removeAll { $0.id == removed.id }
                    }
                } else {
                    keywordInput
                    if submittedTerm.count >= 2 {
                        KeywordOverlayPanel(apps: apps, term: submittedTerm, country: activeCountry)
                    }
                }
            }
            .screenColumn(maxWidth: 1000)
        }
        .canvasBackground()
        .navigationTitle("Compare")
        .largeTitle()
        .shellToolbar()
        .onAppear(perform: seed)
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
            Heading("Apps", subtitle: "\(apps.count) on the chart")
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
