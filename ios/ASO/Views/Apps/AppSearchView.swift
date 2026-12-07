import SwiftUI
import ASOKit

/// Search the App Store by name, or paste an App Store link / numeric id.
@MainActor
@Observable
final class AppSearchModel {
    var query = ""
    var results: [StoreApp] = []
    var isLoading = false
    var error: String?
    private var task: Task<Void, Never>?

    func search(country: String, client: AppStoreClient) {
        task?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { results = []; error = nil; isLoading = false; return }
        task = Task {
            try? await Task.sleep(nanoseconds: 450_000_000)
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

struct AppSearchView: View {
    let country: String
    var actionTitle: String = "Add"
    var excludedIds: Set<Int> = []
    let onPick: (StoreApp) -> Void

    @Environment(AppModel.self) private var model
    @State private var search = AppSearchModel()
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GlassField(placeholder: "App name or App Store link", text: $search.query, systemImage: "magnifyingglass", submitLabel: .search) {
                search.search(country: country, client: model.client)
            }
            .focused($focused)
            .onChange(of: search.query) { _, _ in search.search(country: country, client: model.client) }

            if search.isLoading {
                HStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("Searching the \(Storefront.forCode(country).name) App Store…").font(.asoCaption).foregroundStyle(Theme.textSecondary)
                }
                .frame(minHeight: 44)
            }
            if let error = search.error {
                ErrorBanner(message: error) { search.search(country: country, client: model.client) }
            }
            LazyVStack(spacing: 10) {
                ForEach(search.results) { app in
                    AppResultRow(app: app, actionTitle: excludedIds.contains(app.id) ? "Added" : actionTitle, disabled: excludedIds.contains(app.id)) {
                        onPick(app)
                    }
                }
            }
        }
        .onAppear { focused = true }
    }
}

struct AppResultRow: View {
    let app: StoreApp
    var actionTitle: String = "Add"
    var disabled = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            AppIconView(url: app.iconURL, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.asoBodyMedium).foregroundStyle(.white).lineLimit(2)
                Text(app.developer).font(.asoCaption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                if let rating = app.rating, let count = app.ratingCount {
                    HStack(spacing: 6) {
                        StarRating(rating: rating, size: 10)
                        Text(count.formatted(.number.notation(.compactName))).font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                    }
                }
            }
            Spacer(minLength: 8)
            Button(actionTitle, action: action)
                .buttonStyle(.pill(disabled ? .secondary : .primary, size: .small, fullWidth: false))
                .disabled(disabled)
        }
        .glassPanel(padding: 14, radius: Theme.rowRadius)
        .accessibilityElement(children: .combine)
    }
}
