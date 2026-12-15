import SwiftUI
import SwiftData
import ASOKit

struct ChartRow: View {
    let entry: ChartEntry
    var tracked = false
    var body: some View {
        HStack(spacing: 12) {
            Text("\(entry.rank)")
                .font(.subheadline.weight(.bold)).monospacedDigit()
                .foregroundStyle(entry.rank <= 3 ? DS.accent : DS.textSecondary)
                .frame(width: 32)
            AppIcon(url: entry.iconURL, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.body.weight(.semibold)).foregroundStyle(DS.text).lineLimit(1)
                Text([entry.developer, entry.genre].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(DS.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if tracked { Tag(text: "Tracked") }
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(DS.textTertiary)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 66)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Store listing preview with "Track" and "Add as competitor" actions.
struct StoreAppSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    let appId: Int
    let country: String
    var rank: Int?

    @State private var app: StoreApp?
    @State private var error: String?
    @State private var note: String?
    @State private var showRivalPicker = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let app {
                        HStack(alignment: .top, spacing: 14) {
                            AppIcon(url: app.iconURL, size: 76)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(app.name).font(.title3.weight(.bold)).foregroundStyle(DS.text)
                                Text(app.developer).font(.subheadline).foregroundStyle(DS.textSecondary)
                                if let r = app.rating, let c = app.ratingCount {
                                    HStack(spacing: 5) { StarRating(rating: r); Text("\(String(format: "%.1f", r)) · \(c.compact) ratings").font(.caption).foregroundStyle(DS.textTertiary) }
                                }
                                HStack(spacing: 6) {
                                    if let rank { Tag(text: "#\(rank) in chart") }
                                    if let g = app.genre { Tag(text: g) }
                                    if let p = app.formattedPrice { Tag(text: p) }
                                }
                            }
                        }
                        if !app.screenshotURLs.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(app.screenshotURLs, id: \.self) { url in
                                        AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { DS.cardRaised }
                                            .frame(height: 280)
                                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.border))
                                    }
                                }
                            }
                        }
                        if let d = app.description, !d.isEmpty {
                            Text(d).font(.subheadline).foregroundStyle(DS.textSecondary).lineLimit(10).card()
                        }
                        if let note { Label(note, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(DS.positive) }
                    } else if let error {
                        ErrorNote(message: error) { Task { await load() } }
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                    }
                }
                .padding(DS.gutter)
            }
            .canvasBackground()
            .safeAreaInset(edge: .bottom) {
                if let app {
                    HStack(spacing: 10) {
                        let isTracked = apps.contains { $0.appId == app.id && $0.country == country }
                        Button(isTracked ? "Tracked" : "Track App") {
                            let t = model.addApp(app, country: country)
                            note = "Now tracking \(app.name)"
                            Task { await model.refresh(t, force: true) }
                        }
                        .buttonStyle(.primary)
                        .disabled(isTracked)
                        Button("Add as competitor") {
                            if apps.count == 1 { addRival(to: apps[0], app) } else { showRivalPicker = true }
                        }
                        .buttonStyle(.secondaryTinted)
                        .disabled(apps.isEmpty)
                    }
                    .padding(.horizontal, DS.gutter).padding(.vertical, 10)
                    .background(.bar)
                }
            }
            .navigationTitle(rank.map { "Chart #\($0)" } ?? "App")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    if let url = app?.storeURL {
                        Button { openURL(url) } label: { Label("App Store", systemImage: "arrow.up.right.square") }
                    }
                }
            }
            .confirmationDialog("Competitor of…", isPresented: $showRivalPicker, titleVisibility: .visible) {
                ForEach(apps) { mine in
                    if let app { Button(mine.name) { addRival(to: mine, app) } }
                }
            }
        }
        .task { await load() }
        .sheetFrame(width: 620, height: 720)
    }

    private func addRival(to mine: TrackedApp, _ rival: StoreApp) {
        model.addCompetitor(rival, to: mine)
        note = "Added as a competitor of \(mine.name)"
    }

    private func load() async {
        model.activeLoads += 1
        defer { model.activeLoads -= 1 }
        do { app = try await model.client.lookup(id: appId, country: country); error = nil }
        catch where !error.isCancellation { self.error = error.localizedDescription }
        catch {}
    }
}
