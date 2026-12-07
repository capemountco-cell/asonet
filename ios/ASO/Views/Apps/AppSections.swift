import SwiftUI
import SwiftData
import ASOKit

// MARK: - Competitors

struct CompetitorsSection: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp
    @Binding var showAdd: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if app.competitors.isEmpty {
                EmptyStatePanel(systemImage: "person.2", title: "Watch your rivals",
                                message: "Add competing apps to see where they rank for your keywords and which keywords they win that you don't.",
                                actionTitle: "Add competitor") { showAdd = true }
            } else {
                Button { showAdd = true } label: { Label("Add competitor", systemImage: "plus") }
                    .buttonStyle(.pill(.secondary, size: .medium))
                ForEach(app.competitors) { competitor in
                    CompetitorCard(app: app, competitor: competitor)
                }
                Text("Competitor positions update when you refresh ranks.").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

struct CompetitorCard: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp
    let competitor: CompetitorRef
    @State private var expanded = false

    struct Row: Identifiable {
        let keyword: TrackedKeyword
        let mine: Int?
        let theirs: Int?
        var id: PersistentIdentifier { keyword.persistentModelID }
    }

    private var rows: [Row] {
        app.keywords.map { Row(keyword: $0, mine: $0.currentPosition, theirs: $0.competitorPositions[competitor.id]) }
            .sorted { ($0.theirs ?? 999) < ($1.theirs ?? 999) }
    }

    var body: some View {
        let all = rows
        let wins = all.filter { ($0.mine ?? 999) < ($0.theirs ?? 999) }.count
        let gaps = all.filter { ($0.theirs ?? 999) <= 20 && ($0.mine ?? 999) > 50 }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AppIconView(url: competitor.iconURL.flatMap(URL.init(string:)), size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(competitor.name).font(.asoBodyMedium).foregroundStyle(.white).lineLimit(2)
                    Text(competitor.developer).font(.asoCaption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                Spacer()
                Menu {
                    Button(role: .destructive) { model.removeCompetitor(competitor.id, from: app) } label: { Label("Remove competitor", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.textSecondary).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Competitor options")
            }
            HStack(spacing: 12) {
                StatBlock(value: "\(wins)/\(all.count)", label: "You rank higher", tint: Theme.positive)
                StatBlock(value: "\(all.filter { ($0.theirs ?? 999) <= 10 }.count)", label: "Their top-10")
                StatBlock(value: "\(gaps.count)", label: "Keyword gaps", tint: gaps.isEmpty ? .white : Theme.warning)
            }
            if !gaps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow("They rank, you don't")
                    FlowLayout(spacing: 6) {
                        ForEach(gaps) { gap in
                            Pill(text: "\(gap.keyword.term) · #\(gap.theirs ?? 0)", tint: Theme.warning)
                        }
                    }
                }
            }
            Button(expanded ? "Hide keyword table" : "Compare every keyword") { withAnimation { expanded.toggle() } }
                .buttonStyle(.pill(.ghost, size: .small))
            if expanded {
                VStack(spacing: 0) {
                    HStack {
                        Text("Keyword").frame(maxWidth: .infinity, alignment: .leading)
                        Text("You").frame(width: 56)
                        Text("Them").frame(width: 56)
                    }
                    .font(.system(size: 11, weight: .semibold)).kerning(1.2).textCase(.uppercase).foregroundStyle(Theme.textTertiary)
                    .frame(minHeight: 32)
                    ForEach(all) { row in
                        HStack {
                            Text(row.keyword.term).font(.asoBody).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                            Text(row.mine.map { "#\($0)" } ?? "—").frame(width: 56).foregroundStyle((row.mine ?? 999) <= (row.theirs ?? 999) ? Theme.positive : .white)
                            Text(row.theirs.map { "#\($0)" } ?? "—").frame(width: 56).foregroundStyle(Theme.textSecondary)
                        }
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .frame(minHeight: 44)
                        Divider().overlay(Theme.hairline)
                    }
                }
            }
        }
        .glassPanel()
    }
}

struct CompetitorPickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let app: TrackedApp
    @State private var suggestions: [StoreApp] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SheetHeader(eyebrow: app.name, title: "Add competitor") { dismiss() }
                    AppSearchView(country: app.country, actionTitle: "Add", excludedIds: Set(app.competitors.map(\.id) + [app.appId])) { picked in
                        model.addCompetitor(picked, to: app)
                        dismiss()
                    }
                    if !suggestions.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Eyebrow("Ranking for your top keyword")
                            ForEach(suggestions) { s in
                                AppResultRow(app: s, actionTitle: "Add") {
                                    model.addCompetitor(s, to: app)
                                    dismiss()
                                }
                            }
                        }
                    }
                }
                .padding(Theme.pagePadding)
            }
            .scrollDismissesKeyboard(.interactively)
            .asoBackground(aurora: false)
            .toolbar(.hidden, for: .navigationBar)
        }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .task {
            // Suggest the apps that outrank you for your highest-volume keyword.
            guard let top = app.keywords.max(by: { ($0.volume ?? 0) < ($1.volume ?? 0) }),
                  let results = try? await model.client.search(top.term, country: app.country, limit: 8) else { return }
            let excluded = Set(app.competitors.map(\.id) + [app.appId])
            suggestions = results.filter { !excluded.contains($0.id) }.prefix(5).map { $0 }
        }
    }
}

// MARK: - Reviews

struct ReviewsSection: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp
    @State private var reviews: [AppReview] = []
    @State private var loading = false
    @State private var error: String?
    @State private var filter: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if loading && reviews.isEmpty {
                ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 120)
            } else if let error, reviews.isEmpty {
                ErrorBanner(message: error) { Task { await load() } }
            } else if reviews.isEmpty {
                EmptyStatePanel(systemImage: "text.bubble", title: "No recent reviews", message: "Nobody has reviewed this app in the \(app.storefront.name) store recently.")
            } else {
                summary
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Chip(title: "All", isSelected: filter == nil) { filter = nil }
                        ForEach((1...5).reversed(), id: \.self) { star in
                            Chip(title: "\(star)★", isSelected: filter == star) { filter = star }
                        }
                    }
                }
                ForEach(reviews.filter { filter == nil || $0.rating == filter }) { review in
                    ReviewCard(review: review)
                }
            }
        }
        .task { if reviews.isEmpty { await load() } }
    }

    private var summary: some View {
        let avg = Double(reviews.map(\.rating).reduce(0, +)) / Double(max(reviews.count, 1))
        return HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: "%.1f", avg)).font(.system(size: 44, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                StarRating(rating: avg, size: 12)
                Text("Last \(reviews.count) reviews").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
            }
            VStack(spacing: 6) {
                ForEach((1...5).reversed(), id: \.self) { star in
                    let count = reviews.filter { $0.rating == star }.count
                    HStack(spacing: 8) {
                        Text("\(star)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textSecondary).frame(width: 12)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.08))
                                Capsule().fill(star >= 4 ? Theme.positive : star == 3 ? Theme.warning : Theme.negative)
                                    .frame(width: geo.size.width * CGFloat(count) / CGFloat(max(reviews.count, 1)))
                            }
                        }
                        .frame(height: 6)
                    }
                }
            }
        }
        .glassPanel()
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            reviews = try await model.client.reviews(appId: app.appId, country: app.country)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ReviewCard: View {
    let review: AppReview
    @State private var expanded = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                StarRating(rating: Double(review.rating), size: 11)
                Spacer()
                if let date = review.date {
                    Text(date.formatted(date: .abbreviated, time: .omitted)).font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                }
            }
            Text(review.title).font(.asoBodyMedium).foregroundStyle(.white)
            Text(review.body).font(.asoBody).foregroundStyle(Theme.textSecondary).lineLimit(expanded ? nil : 4)
            HStack {
                Text("\(review.author)\(review.version.map { " · v\($0)" } ?? "")").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                Spacer()
                if review.body.count > 180 {
                    Button(expanded ? "Less" : "More") { withAnimation { expanded.toggle() } }
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .glassPanel(padding: 16, radius: Theme.rowRadius)
    }
}

// MARK: - Listing

struct ListingSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let app: TrackedApp
    @State private var showFullDescription = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                model.optimizeAppID = app.persistentModelID
                model.selectedTab = .optimize
            } label: { Label("Optimize this listing", systemImage: "wand.and.stars") }
                .buttonStyle(.pill(.primary, size: .medium))

            if !app.screenshotURLStrings.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(app.screenshotURLStrings, id: \.self) { s in
                            AsyncImage(url: URL(string: s)) { image in
                                image.resizable().scaledToFit()
                            } placeholder: { Theme.surfaceRaised }
                            .frame(height: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.hairline))
                        }
                    }
                }
                .accessibilityLabel("Screenshots")
            }

            VStack(alignment: .leading, spacing: 12) {
                fact("Version", app.version)
                fact("Updated", app.currentVersionDate?.formatted(date: .abbreviated, time: .omitted))
                fact("Price", app.formattedPrice)
                fact("Category", app.genre)
                fact("App ID", String(app.appId))
            }
            .glassPanel()

            if let notes = app.releaseNotes, !notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow("What's new")
                    Text(notes).font(.asoBody).foregroundStyle(Theme.textSecondary)
                }
                .glassPanel()
            }

            if !app.appDescription.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow("Description · \(app.appDescription.count) chars")
                    Text(app.appDescription).font(.asoBody).foregroundStyle(Theme.textSecondary).lineLimit(showFullDescription ? nil : 8)
                    Button(showFullDescription ? "Show less" : "Show more") { withAnimation { showFullDescription.toggle() } }
                        .buttonStyle(.pill(.ghost, size: .small, fullWidth: false))
                }
                .glassPanel()
            }

            if let url = app.storeURL {
                Button { openURL(url) } label: { Label("Open in App Store", systemImage: "arrow.up.right.square") }
                    .buttonStyle(.pill(.secondary, size: .medium))
            }
        }
    }

    @ViewBuilder private func fact(_ label: String, _ value: String?) -> some View {
        if let value {
            HStack {
                Text(label).font(.asoBody).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(value).font(.asoBodyMedium).foregroundStyle(.white).multilineTextAlignment(.trailing)
            }
            .frame(minHeight: 28)
        }
    }
}
