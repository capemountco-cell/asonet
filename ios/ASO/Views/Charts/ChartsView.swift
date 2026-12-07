import SwiftUI
import SwiftData
import ASOKit

struct ChartsView: View {
    @Environment(AppModel.self) private var model
    @State private var kind: ChartKind = .topFree
    @State private var country = ""
    @State private var entries: [ChartEntry] = []
    @State private var loading = false
    @State private var error: String?
    /// nil = all categories (the overall chart).
    @State private var category: AppCategory?
    @State private var preview: ChartEntry?

    private var activeCountry: String { country.isEmpty ? model.defaultCountry : country }
    private var categoryOptions: [AppCategory?] { [nil] + AppCategory.all.map { Optional($0) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PageHeader(eyebrow: "Market", title: "Top charts", subtitle: "See who's winning right now, and spot competitors to watch.")
                    ChipRow(items: ChartKind.allCases, title: { $0.title }, selection: kind) { kind = $0 }
                    CountryMenu(country: $country)
                    ChipRow(items: categoryOptions, title: { $0?.name ?? "All categories" }, selection: category) { category = $0 }
                    if loading {
                        ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 200)
                    } else if let error, entries.isEmpty {
                        ErrorBanner(message: error) { Task { await load() } }
                    } else {
                        Eyebrow("Top \(kind.title) · \(category?.name ?? "All categories") · \(Storefront.forCode(activeCountry).name)")
                        LazyVStack(spacing: 0) {
                            ForEach(entries) { entry in
                                Button { preview = entry } label: { ChartRow(entry: entry) }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("chartRow")
                                Divider().overlay(Theme.hairline)
                            }
                        }
                        .glassPanel(padding: 12)
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 32)
            }
            .refreshable { await load() }
            .asoBackground()
            .toolbar(.hidden, for: .navigationBar)
            .task(id: "\(kind.rawValue)-\(activeCountry)-\(category?.id ?? 0)") { await load() }
            .sheet(item: $preview) { entry in StoreAppSheet(appId: entry.id, country: activeCountry) }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            entries = try await model.client.topChart(kind, country: activeCountry, limit: 100, categoryId: category?.id)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ChartRow: View {
    let entry: ChartEntry
    var body: some View {
        HStack(spacing: 12) {
            Text("\(entry.rank)").font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(entry.rank <= 3 ? .white : Theme.textTertiary).frame(width: 30)
            AppIconView(url: entry.iconURL, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name).font(.asoBodyMedium).foregroundStyle(.white).lineLimit(1)
                Text([entry.developer, entry.genre].compactMap { $0 }.joined(separator: " · ")).font(.asoCaption).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textTertiary)
        }
        .frame(minHeight: 68)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Number \(entry.rank), \(entry.name) by \(entry.developer)")
    }
}

/// Details for any App Store app with "track" and "add as competitor" actions.
struct StoreAppSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    let appId: Int
    let country: String
    @State private var app: StoreApp?
    @State private var error: String?
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Eyebrow("App details")
                        Spacer()
                        CircleIconButton(systemName: "xmark", label: "Close") { dismiss() }
                    }
                    .padding(.top, 8)
                    if let app {
                        HStack(alignment: .top, spacing: 16) {
                            AppIconView(url: app.iconURL, size: 84)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(app.name).font(.asoTitle2).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                                Text(app.developer).font(.asoCaption).foregroundStyle(Theme.textSecondary)
                                if let r = app.rating, let c = app.ratingCount {
                                    HStack(spacing: 6) {
                                        StarRating(rating: r, size: 11)
                                        Text("\(String(format: "%.1f", r)) · \(c.formatted(.number.notation(.compactName))) ratings").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                                    }
                                }
                            }
                        }
                        if !app.screenshotURLs.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(app.screenshotURLs, id: \.self) { url in
                                        AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { Theme.surfaceRaised }
                                            .frame(height: 260)
                                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    }
                                }
                            }
                        }
                        if let d = app.description {
                            Text(d).font(.asoBody).foregroundStyle(Theme.textSecondary).lineLimit(10).glassPanel()
                        }
                        if let url = app.storeURL {
                            Button { openURL(url) } label: { Label("Open in App Store", systemImage: "arrow.up.right.square") }
                                .buttonStyle(.pill(.ghost, size: .medium))
                        }
                    } else if let error {
                        ErrorBanner(message: error) { Task { await load() } }
                    } else {
                        ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding(Theme.pagePadding)
            }
            if let app {
                BottomBar {
                    if let message { Text(message).font(.asoCaption).foregroundStyle(Theme.positive) }
                    HStack(spacing: 10) {
                        Button("Track as my app") {
                            let tracked = model.addApp(app, country: country)
                            message = "Tracking \(app.name)"
                            Task { await model.refresh(tracked) }
                        }
                        .buttonStyle(.pill(.primary, size: .medium))
                        .disabled(model.app(appId: app.id, country: country) != nil)
                        if !apps.isEmpty {
                            Menu {
                                ForEach(apps.filter { $0.appId != app.id }) { mine in
                                    Button("Competitor of \(mine.name)") {
                                        model.addCompetitor(app, to: mine)
                                        message = "Added as a competitor of \(mine.name)"
                                    }
                                }
                            } label: {
                                Text("Add as rival")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(Theme.surfaceRaised, in: Capsule())
                                    .overlay(Capsule().strokeBorder(Theme.hairline))
                            }
                        }
                    }
                }
            }
        }
        .asoBackground(aurora: false)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .task { await load() }
    }

    private func load() async {
        error = nil
        do { app = try await model.client.lookup(id: appId, country: country) } catch { self.error = error.localizedDescription }
    }
}
