import SwiftUI
import SwiftData
import ASOKit

/// Every search term tracked for one app, best first, with a field to add more.
struct SearchesView: View {
    @Environment(AppModel.self) private var model
    @Bindable var app: TrackedApp
    @State private var newTerm = ""
    @State private var note: String?
    @FocusState private var fieldFocused: Bool

    private var keywords: [TrackedKeyword] {
        app.keywords.sorted { ($0.currentPosition ?? 999, $0.term) < ($1.currentPosition ?? 999, $1.term) }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    MacPageTitle(title: "Searches")
                    Text("Where \(app.name) appears when people search these words in the \(app.storefront.name) App Store.")
                        .font(.body).foregroundStyle(DS.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Add a search to check").font(.body.weight(.semibold)).foregroundStyle(DS.text)
                    HStack(spacing: 10) {
                        TextField("For example: learn spanish", text: $newTerm)
                            .textFieldStyle(.plain)
                            .plainTextEntry()
                            .focused($fieldFocused)
                            .submitLabel(.done)
                            .onSubmit(add)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 48)
                            .background(DS.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DS.border))
                            .accessibilityLabel("Add a search to check")
                            .accessibilityIdentifier("addSearchField")
                        Button("Add", action: add)
                            .buttonStyle(.primary(fullWidth: false))
                            .disabled(newTerm.trimmingCharacters(in: .whitespaces).count < 2)
                            .accessibilityIdentifier("addSearchButton")
                    }
                    if let note { Text(note).font(.subheadline).foregroundStyle(DS.textSecondary) }
                }
                .padding(.vertical, 6)
            }

            Section {
                if keywords.isEmpty {
                    Text("No searches yet. Add one above.").font(.body).foregroundStyle(DS.textSecondary)
                        .frame(minHeight: 60)
                }
                ForEach(keywords) { k in
                    NavigationLink(value: AppModel.Route.keyword(k.persistentModelID)) { SearchLine(keyword: k) }
                        .accessibilityIdentifier("searchRow")
                        .contextMenu {
                            Button(role: .destructive) { model.deleteKeyword(k) } label: { Label("Stop checking", systemImage: "trash") }
                        }
                }
                .onDelete { offsets in
                    let list = keywords
                    for i in offsets { model.deleteKeyword(list[i]) }
                }
            } header: {
                if let summary = AppView.searchSummary(keywords) {
                    Text(summary).font(.subheadline.weight(.semibold)).foregroundStyle(DS.textSecondary).textCase(nil)
                }
            } footer: {
                Text(app.lastRefreshed.map { "Checked \($0.relative). Pull down to check again." } ?? "Pull down to check now.")
            }
        }
        .groupedList()
        .scrollContentBackground(.hidden)
        .canvasBackground()
        .navigationTitle(DS.isMac ? "" : "Searches")
        .largeTitle()
        .refreshable { await model.refresh(app) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await model.refresh(app) } } label: { Label("Check again", systemImage: "arrow.clockwise") }
                    .disabled(model.isRefreshing(app))
            }
        }
    }

    private func add() {
        let terms = AppModel.parseKeywordInput(newTerm)
        guard !terms.isEmpty else { return }
        let added = model.addKeywords(terms, to: app)
        if added == 0 {
            note = "Already checking that search."
            return
        }
        note = nil
        newTerm = ""
        let fresh = app.keywords.filter { $0.lastChecked == nil }
        Task { for k in fresh { await model.refresh(keyword: k) } }
    }
}
