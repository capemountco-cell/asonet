import SwiftUI
import ASOKit

extension SavedCompareView {
    /// "Top chart rank · Top Free · Overall · 🇺🇸 🇬🇧 · 30D" or "Search rank · “photo” · 🇺🇸".
    var summary: String {
        let flags = ([country] + extraCountries.filter { $0 != country }).map { Storefront.forCode($0).flag }.joined(separator: " ")
        if metric == "keyword" {
            return ["Search rank", term.map { "“\($0)”" }, flags].compactMap { $0 }.joined(separator: " · ")
        }
        let kind = chartKind.flatMap(ChartKind.init(rawValue:)).map { "Top \($0.title)" }
        let r = range.flatMap(ChartRange.init(rawValue:))?.title
        return ["Top chart rank", kind, (category ?? false) ? "Category" : "Overall", flags, r].compactMap { $0 }.joined(separator: " · ")
    }

    var savedLabel: String {
        let cal = Calendar.current
        if cal.isDateInToday(savedAt) { return "Saved today, \(savedAt.formatted(date: .omitted, time: .shortened))" }
        if cal.isDateInYesterday(savedAt) { return "Saved yesterday" }
        return "Saved \(savedAt.formatted(.dateTime.month(.abbreviated).day()))"
    }
}

/// Overlapping icons for a saved view's apps.
struct StackedIcons: View {
    let apps: [SavedCompareView.App]
    var size: CGFloat = 24
    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(apps.prefix(5).enumerated()), id: \.offset) { i, a in
                AppIcon(url: a.iconURL.flatMap(URL.init(string:)), size: size)
                    .overlay(RoundedRectangle(cornerRadius: size * 0.24).stroke(DS.card, lineWidth: 2))
                    .zIndex(Double(10 - i))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Name the current Compare screen and keep it for later.
struct SaveCompareViewSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let draft: SavedCompareView
    let existing: SavedCompareView?
    let onSaved: (SavedCompareView) -> Void

    @State private var label = ""
    @FocusState private var focused: Bool

    private var suggestions: [String] {
        let date = Date().formatted(.dateTime.month(.abbreviated).day())
        let auto = SavedCompareView.suggestedLabel(appNames: draft.apps.map(\.name), metric: draft.metric, term: draft.term)
        let place = Storefront.forCode(draft.country).name
        let what = draft.metric == "keyword" ? (draft.term.map { "“\($0)”" } ?? "Search rank")
            : (draft.chartKind.flatMap(ChartKind.init(rawValue:)).map { "Top \($0.title)" } ?? "Top charts")
        var seen = Set<String>()
        return [auto, "\(what) — \(place)", "\(date) check-in"].filter { seen.insert($0).inserted }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Label").font(.footnote.weight(.semibold)).foregroundStyle(DS.textSecondary)
                        TextField("e.g. Social video — Top Free US", text: $label)
                            .font(.body)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 50)
                            .background(DS.card, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(focused ? DS.accent : DS.border, lineWidth: focused ? 2 : 1))
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit { save(asNew: false) }
                            .accessibilityIdentifier("saveViewLabel")
                        FlowLayout(spacing: 6) {
                            ForEach(suggestions, id: \.self) { s in
                                Chip(title: s, isSelected: s == label) { label = s }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("What’s saved").font(.footnote.weight(.semibold)).foregroundStyle(DS.textSecondary)
                        VStack(spacing: 0) {
                            row("Apps") {
                                HStack(spacing: 8) {
                                    StackedIcons(apps: draft.apps)
                                    Text("\(draft.apps.count)").foregroundStyle(DS.textSecondary).monospacedDigit()
                                }
                            }
                            Divider()
                            row("Saved as") { Text(draft.summary).foregroundStyle(DS.textSecondary).multilineTextAlignment(.trailing) }
                        }
                        .background(DS.card, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(DS.border))
                        Text("Opening a saved view loads the latest ranks for these apps. Older ranks stay in each app’s history.")
                            .font(.footnote).foregroundStyle(DS.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(spacing: 10) {
                        Button(existing == nil ? "Save view" : "Save changes") { save(asNew: false) }
                            .buttonStyle(.primary(fullWidth: true))
                            .accessibilityIdentifier("saveViewConfirm")
                        if existing != nil {
                            Button("Save as a new view") { save(asNew: true) }
                                .buttonStyle(.secondaryTinted(fullWidth: true))
                        }
                    }
                }
                .padding(DS.gutter)
            }
            .canvasBackground()
            .navigationTitle(existing == nil ? "Save view" : "Update view")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(asNew: false) }.bold() }
            }
            .onAppear {
                label = draft.label
                focused = true
            }
        }
        .sheetFrame(width: 460, height: 560)
    }

    private func row<V: View>(_ title: String, @ViewBuilder value: () -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).font(.body).foregroundStyle(DS.text)
            Spacer(minLength: 8)
            value().font(.subheadline)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
    }

    private func save(asNew: Bool) {
        var view = draft
        if asNew { view.id = UUID().uuidString.lowercased() }
        view.label = SavedCompareView.cleanLabel(label, fallback: draft.label)
        view.savedAt = Date()
        model.saveView(view)
        onSaved(view)
    }
}

/// Every saved Compare screen: open, rename, duplicate or delete.
struct SavedViewsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var currentId: String?
    let onOpen: (SavedCompareView) -> Void

    @State private var query = ""
    @State private var renaming: SavedCompareView?
    @State private var newLabel = ""

    var body: some View {
        let views = SavedCompareView.filter(model.savedViews, query: query)
        NavigationStack {
            List {
                if model.savedViews.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "bookmark").font(.largeTitle).foregroundStyle(DS.textTertiary)
                        Text("No saved views yet").font(.headline).foregroundStyle(DS.text)
                        Text("Set up a comparison, then tap Save this view to keep it here with a label.")
                            .font(.subheadline).foregroundStyle(DS.textSecondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 40)
                    .listRowBackground(Color.clear)
                } else if views.isEmpty {
                    Text("No saved views match “\(query)”.").foregroundStyle(DS.textSecondary)
                }
                ForEach(views) { v in
                    Button { onOpen(v) } label: { row(v) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("savedView-\(v.label)")
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { model.deleteView(id: v.id) } label: { Label("Delete", systemImage: "trash") }
                            Button { startRename(v) } label: { Label("Rename", systemImage: "pencil") }.tint(.gray)
                        }
                        .contextMenu {
                            Button { onOpen(v) } label: { Label("Open", systemImage: "chart.line.uptrend.xyaxis") }
                            Button { startRename(v) } label: { Label("Rename", systemImage: "pencil") }
                            Button { model.duplicateView(id: v.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            Divider()
                            Button(role: .destructive) { model.deleteView(id: v.id) } label: { Label("Delete", systemImage: "trash") }
                        }
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, prompt: "Search labels and apps")
            .navigationTitle("Saved views")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .alert("Rename view", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Label", text: $newLabel)
                Button("Cancel", role: .cancel) { renaming = nil }
                Button("Save") {
                    if let r = renaming { model.renameView(id: r.id, to: newLabel) }
                    renaming = nil
                }
            }
        }
        .sheetFrame(width: 520, height: 620)
    }

    private func startRename(_ v: SavedCompareView) {
        newLabel = v.label
        renaming = v
    }

    private func row(_ v: SavedCompareView) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(v.label).font(.headline).foregroundStyle(DS.text).lineLimit(2)
                    if v.id == currentId {
                        Text("Open").font(.caption.weight(.bold)).foregroundStyle(DS.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(DS.accentSoft, in: Capsule())
                    }
                }
                HStack(spacing: 8) {
                    StackedIcons(apps: v.apps, size: 22)
                    Text("\(v.apps.count) app\(v.apps.count == 1 ? "" : "s")").font(.footnote).foregroundStyle(DS.textSecondary)
                }
                Text(v.summary).font(.footnote).foregroundStyle(DS.textSecondary).lineLimit(2)
                Text(v.savedLabel).font(.caption).foregroundStyle(DS.textTertiary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(DS.textTertiary)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
