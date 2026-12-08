import SwiftUI
import SwiftData
import ASOKit

struct Tag: View {
    let text: String
    var body: some View {
        Text(text).font(.caption.weight(.medium)).foregroundStyle(DS.textSecondary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(DS.cardRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.border))
    }
}

// MARK: - Keywords table

struct KeywordsTable: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp
    @Binding var showAdd: Bool
    @State private var sort: KeywordSort = .rank
    @State private var filter: KeywordFilter = .all

    private var filterPicker: some View {
        Picker("Show", selection: $filter) {
            ForEach(KeywordFilter.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    var body: some View {
        let rows = KeywordSort.apply(sort, to: filter.apply(app.keywords))
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    filterPicker.frame(width: 380)
                    Spacer(minLength: 0)
                    SortMenu(sort: $sort)
                }
                VStack(alignment: .leading, spacing: 8) {
                    filterPicker
                    SortMenu(sort: $sort)
                }
            }
            if app.keywords.isEmpty {
                ContentUnavailableView {
                    Label("No keywords", systemImage: "list.number")
                } description: {
                    Text("Add the search terms you want this app to rank for.")
                } actions: {
                    Button("Add keywords") { showAdd = true }.buttonStyle(.primary(fullWidth: false))
                }
                .card()
            } else {
                VStack(spacing: 0) {
                    KeywordTableHeader(showApp: false)
                    ForEach(rows) { k in
                        Button { model.open(.keyword(k.persistentModelID)) } label: { KeywordTableRow(keyword: k, showApp: false) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button { Task { await model.refresh(keyword: k) } } label: { Label("Check now", systemImage: "arrow.clockwise") }
                                Button { Platform.copy(k.term) } label: { Label("Copy", systemImage: "doc.on.doc") }
                                Button(role: .destructive) { model.deleteKeyword(k) } label: { Label("Remove", systemImage: "trash") }
                            }
                        if k.persistentModelID != rows.last?.persistentModelID { Divider() }
                    }
                    if rows.isEmpty {
                        Text("No keywords match this filter.").font(.subheadline).foregroundStyle(DS.textSecondary).frame(maxWidth: .infinity, minHeight: 60)
                    }
                }
                .card(padding: 0)
                Button { showAdd = true } label: { Label("Add keywords", systemImage: "plus") }
                    .buttonStyle(.secondaryTinted)
                Text("Long-press a keyword to check it now or remove it. Ranks are positions in App Store search results (top 200).")
                    .font(.caption).foregroundStyle(DS.textTertiary)
            }
        }
    }
}

enum KeywordFilter: String, CaseIterable, Identifiable {
    case all, top10, movers, unranked
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "All"
        case .top10: return "Top 10"
        case .movers: return "Movers"
        case .unranked: return "Unranked"
        }
    }
    func apply(_ keywords: [TrackedKeyword]) -> [TrackedKeyword] {
        switch self {
        case .all: return keywords
        case .top10: return keywords.filter { ($0.currentPosition ?? 999) <= 10 }
        case .movers: return keywords.filter { ($0.change ?? 0) != 0 }
        case .unranked: return keywords.filter { $0.lastChecked != nil && $0.currentPosition == nil }
        }
    }
}

enum KeywordSort: String, CaseIterable, Identifiable {
    case rank, change, volume, difficulty, opportunity, name
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    static func apply(_ sort: KeywordSort, to keywords: [TrackedKeyword]) -> [TrackedKeyword] {
        switch sort {
        case .rank: return keywords.sorted { ($0.currentPosition ?? 999, $0.term) < ($1.currentPosition ?? 999, $1.term) }
        case .change: return keywords.sorted { ($0.change ?? 0) > ($1.change ?? 0) }
        case .volume: return keywords.sorted { ($0.volume ?? -1) > ($1.volume ?? -1) }
        case .difficulty: return keywords.sorted { ($0.difficulty ?? 999) < ($1.difficulty ?? 999) }
        case .opportunity: return keywords.sorted { ($0.opportunity ?? -1) > ($1.opportunity ?? -1) }
        case .name: return keywords.sorted { $0.term < $1.term }
        }
    }
}

struct SortMenu: View {
    @Binding var sort: KeywordSort
    var body: some View {
        FilterPill(title: sort.title, systemImage: "arrow.up.arrow.down") {
            Picker("Sort by", selection: $sort) {
                ForEach(KeywordSort.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        }
        .accessibilityLabel("Sort by \(sort.title)")
    }
}

struct KeywordTableHeader: View {
    var showApp: Bool
    var body: some View {
        HStack(spacing: 8) {
            Text("Keyword").frame(maxWidth: .infinity, alignment: .leading)
            Text("Rank").frame(width: 50, alignment: .trailing)
            Text(DS.isMac ? "Change" : "+/–").frame(width: 46, alignment: .trailing)
            Text("Vol").frame(width: 30, alignment: .trailing)
            Text("Diff").frame(width: 30, alignment: .trailing)
            if DS.isMac {
                Text("Opp").frame(width: 44, alignment: .trailing)
                Text("Best").frame(width: 50, alignment: .trailing)
                Text("Apps").frame(width: 60, alignment: .trailing)
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(DS.textTertiary)
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(DS.cardRaised)
        .accessibilityHidden(true)
    }
}

struct KeywordTableRow: View {
    let keyword: TrackedKeyword
    var showApp: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                if showApp { AppIcon(url: keyword.app?.iconURL, size: 24) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(keyword.term).font(.body.weight(.medium)).foregroundStyle(DS.text).lineLimit(2)
                    if let error = keyword.lastError {
                        Text(error).font(.caption2).foregroundStyle(DS.warning).lineLimit(1)
                    } else if showApp, let name = keyword.app?.name {
                        Text(name).font(.caption).foregroundStyle(DS.textTertiary).lineLimit(1)
                    } else if keyword.lastChecked == nil {
                        Text("Not checked yet").font(.caption).foregroundStyle(DS.textTertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RankBadge(position: keyword.currentPosition).frame(width: 50, alignment: .trailing)
            Group {
                if let c = keyword.change { DeltaBadge(delta: c) } else { Text("—").foregroundStyle(DS.textTertiary) }
            }
            .frame(width: 46, alignment: .trailing)
            ScoreCell(value: keyword.volume).frame(width: 30, alignment: .trailing)
            ScoreCell(value: keyword.difficulty, inverted: true).frame(width: 30, alignment: .trailing)
            if DS.isMac {
                ScoreCell(value: keyword.opportunity).frame(width: 44, alignment: .trailing)
                Text(keyword.bestPosition.map { "#\($0)" } ?? "—").font(.subheadline).monospacedDigit().foregroundStyle(DS.textSecondary).frame(width: 50, alignment: .trailing)
                Text(keyword.resultCount.map { $0 >= 200 ? "200+" : "\($0)" } ?? "—").font(.subheadline).monospacedDigit().foregroundStyle(DS.textSecondary).frame(width: 60, alignment: .trailing)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(keyword.term), \(keyword.currentPosition.map { "rank \($0)" } ?? "not ranked"), volume \(keyword.volume.map(String.init) ?? "unknown"), difficulty \(keyword.difficulty.map(String.init) ?? "unknown")")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Add keywords

struct AddKeywordsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let app: TrackedApp
    @State private var text = ""
    @State private var picked: Set<String> = []
    @State private var autocomplete: [String] = []
    @State private var result: String?

    private var existing: Set<String> { Set(app.keywords.map { TextNormalizer.normalize($0.term) }) }

    private var ideas: [String] {
        KeywordIdeas.fromMetadata(name: app.name, description: app.appDescription, limit: 20)
            .filter { !existing.contains(TextNormalizer.normalize($0)) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Keywords").font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
                        TextField("photo editor, collage maker…", text: $text, axis: .vertical)
                            .lineLimit(3...6)
                            .textFieldStyle(.plain)
                            .plainTextEntry()
                            .padding(12)
                            .frame(minHeight: 88, alignment: .topLeading)
                            .background(DS.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.border))
                            .accessibilityIdentifier("keywordInput")
                        Text("Separate with commas or new lines. Up to \(Config.maxKeywordsPerApp) per app; \(app.keywords.count) tracked.")
                            .font(.caption).foregroundStyle(DS.textTertiary)
                    }
                    suggestionGroup("From your listing", ideas)
                    suggestionGroup("Popular App Store searches", autocomplete.filter { !existing.contains($0) })
                    if let result { Label(result, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(DS.positive) }
                }
                .padding(DS.gutter)
            }
            .canvasBackground()
            .navigationTitle("Add keywords")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(candidates.count)") { add() }.disabled(candidates.isEmpty).bold()
                }
            }
            .task {
                let seed = app.name.components(separatedBy: CharacterSet(charactersIn: ":-–—|(")).first ?? app.name
                let words = TextNormalizer.contentTokens(seed).prefix(2)
                var found: [String] = []
                for w in words {
                    found += (try? await model.client.hints(w, country: app.country)) ?? []
                }
                autocomplete = Array(NSOrderedSet(array: found).compactMap { $0 as? String }.prefix(16))
            }
        }
        .sheetFrame()
    }

    private var candidates: [String] {
        Array(NSOrderedSet(array: AppModel.parseKeywordInput(text) + picked.sorted()).compactMap { $0 as? String })
            .filter { !existing.contains($0) }
    }

    @ViewBuilder private func suggestionGroup(_ title: String, _ items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
                FlowLayout(spacing: 8) {
                    ForEach(items, id: \.self) { term in
                        Chip(title: term, systemImage: picked.contains(term) ? "checkmark" : "plus", isSelected: picked.contains(term)) {
                            if picked.contains(term) { picked.remove(term) } else { picked.insert(term) }
                        }
                    }
                }
            }
        }
    }

    private func add() {
        let added = model.addKeywords(candidates, to: app)
        result = "Added \(added) keyword\(added == 1 ? "" : "s")"
        dismiss()
        if added > 0 { Task { await model.refresh(app) } }
    }
}
