import SwiftUI
import SwiftData
import ASOKit

struct AppsListView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    @State private var pendingDelete: TrackedApp?

    var body: some View {
        Group {
            if apps.isEmpty {
                ContentUnavailableView {
                    Label("No apps yet", systemImage: "app.badge")
                } description: {
                    Text("Track your app or a competitor to follow its keyword ranks.")
                } actions: {
                    Button("Track an app") { model.showAddApp = true }.buttonStyle(.primary(fullWidth: false))
                }
            } else {
                List {
                    Section {
                        ForEach(apps) { app in
                            Button { model.openApp(app) } label: { AppSummaryRow(app: app) }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button(role: .destructive) { pendingDelete = app } label: { Label("Stop tracking", systemImage: "trash") }
                                    Button { Task { await model.refresh(app) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                                        .tint(DS.accent)
                                }
                                .contextMenu {
                                    Button { Task { await model.refresh(app) } } label: { Label("Refresh ranks", systemImage: "arrow.clockwise") }
                                    Button { model.openApp(app, tab: .metadata) } label: { Label("Optimize metadata", systemImage: "text.cursor") }
                                    Button(role: .destructive) { pendingDelete = app } label: { Label("Stop tracking", systemImage: "trash") }
                                }
                        }
                    } footer: {
                        Text("Swipe an app to refresh or stop tracking it.")
                    }
                }
                .groupedList()
                .scrollContentBackground(.hidden)
            }
        }
        .canvasBackground()
        .navigationTitle("Apps")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.showAddApp = true } label: { Label("Track app", systemImage: "plus") }
            }
        }
        .confirmationDialog("Stop tracking \(pendingDelete?.name ?? "this app")?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Stop tracking", role: .destructive) {
                if let app = pendingDelete { model.deleteApp(app) }
                pendingDelete = nil
            }
        } message: {
            Text("Its keywords and rank history are deleted from this \(Platform.deviceName).")
        }
    }
}

// MARK: - App search

/// Search the App Store by name, or paste an App Store link / numeric id.
@MainActor
@Observable
final class AppSearchModel {
    var query = ""
    var results: [StoreApp] = []
    var isLoading = false
    var error: String?
    private var task: Task<Void, Never>?

    func search(country: String, client: AppStoreClient, debounce: Bool = true) {
        task?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { results = []; error = nil; isLoading = false; return }
        task = Task {
            if debounce { try? await Task.sleep(nanoseconds: 450_000_000) }
            guard !Task.isCancelled else { return }
            isLoading = true
            error = nil
            defer { isLoading = false }
            do {
                let found: [StoreApp]
                if let id = AppIDParser.parse(q) {
                    found = [try await client.lookup(id: id, country: country)]
                } else {
                    found = try await client.search(q, country: country, limit: 25)
                }
                guard !Task.isCancelled else { return }
                results = found
                if found.isEmpty { error = "No apps found for “\(q)”." }
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
                results = []
            }
        }
    }
}

/// Search field plus results; used by onboarding, "Track app" and "Add competitor".
struct AppSearchPanel: View {
    let country: String
    var actionTitle = "Track"
    var excludedIds: Set<Int> = []
    let onPick: (StoreApp) -> Void

    @Environment(AppModel.self) private var model
    @State private var search = AppSearchModel()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SearchField(placeholder: "App name or App Store link", text: $search.query, identifier: "appSearchField") {
                search.search(country: country, client: model.client, debounce: false)
            }
            .focused($focused)
            .onChange(of: search.query) { _, _ in search.search(country: country, client: model.client) }
            .onChange(of: country) { _, _ in search.search(country: country, client: model.client, debounce: false) }

            if search.isLoading {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Searching the \(Storefront.forCode(country).name) App Store…").font(.footnote).foregroundStyle(DS.textSecondary)
                }
                .frame(minHeight: DS.minTouch)
            }
            if let error = search.error {
                ErrorNote(message: error) { search.search(country: country, client: model.client, debounce: false) }
            }
            if !search.results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(search.results) { app in
                        let added = excludedIds.contains(app.id)
                        StoreAppRow(app: app, actionTitle: added ? "Added" : actionTitle, disabled: added) { onPick(app) }
                        if app.id != search.results.last?.id { Divider().padding(.leading, 64) }
                    }
                }
                .card(padding: 12)
            }
        }
        .onAppear { focused = true }
    }
}

struct StoreAppRow: View {
    let app: StoreApp
    var actionTitle = "Track"
    var disabled = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AppIcon(url: app.iconURL, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.body.weight(.semibold)).foregroundStyle(DS.text).lineLimit(2)
                Text(app.developer).font(.footnote).foregroundStyle(DS.textSecondary).lineLimit(1)
                if let rating = app.rating, let count = app.ratingCount {
                    HStack(spacing: 5) {
                        StarRating(rating: rating, size: 10)
                        Text(count.compact).font(.caption).foregroundStyle(DS.textTertiary)
                        if let genre = app.genre { Text("· \(genre)").font(.caption).foregroundStyle(DS.textTertiary).lineLimit(1) }
                    }
                }
            }
            Spacer(minLength: 8)
            Button(actionTitle, action: action)
                .buttonStyle(.primary(fullWidth: false))
                .controlSize(.small)
                .disabled(disabled)
                .accessibilityIdentifier("pick-\(app.id)")
        }
        .padding(.vertical, 8)
    }
}

struct AddAppSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query private var apps: [TrackedApp]
    @State private var country = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Search by name or paste an App Store link. We'll suggest starter keywords from the listing and check ranks right away.")
                        .font(.subheadline).foregroundStyle(DS.textSecondary)
                    HStack { Text("Store").font(.subheadline.weight(.medium)).foregroundStyle(DS.textSecondary); CountryPicker(country: $country); Spacer() }
                    AppSearchPanel(country: country.isEmpty ? model.defaultCountry : country,
                                   excludedIds: Set(apps.filter { $0.country == (country.isEmpty ? model.defaultCountry : country) }.map(\.appId))) { picked in
                        let c = country.isEmpty ? model.defaultCountry : country
                        let tracked = model.addApp(picked, country: c)
                        dismiss()
                        model.openApp(tracked)
                        Task { await model.refresh(tracked, force: true) }
                    }
                }
                .padding(DS.gutter)
            }
            .canvasBackground()
            .navigationTitle("Track an app")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear { if country.isEmpty { country = model.defaultCountry } }
        .sheetFrame()
    }
}
