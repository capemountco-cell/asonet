import SwiftUI
import SwiftData
import ASOKit

// MARK: - Competitors

struct CompetitorsSection: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp
    @Binding var showAdd: Bool

    struct Row: Identifiable {
        let keyword: TrackedKeyword
        let mine: Int?
        let theirs: [Int: Int]
        var id: PersistentIdentifier { keyword.persistentModelID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if app.competitors.isEmpty {
                ContentUnavailableView {
                    Label("Watch your rivals", systemImage: "person.2")
                } description: {
                    Text("Add competing apps to see where they rank for your keywords, and which keywords they win that you don't.")
                } actions: {
                    Button("Add competitor") { showAdd = true }.buttonStyle(.primary(fullWidth: false))
                }
                .card()
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(app.competitors) { c in CompetitorCard(app: app, competitor: c) }
                }
                comparisonTable
                Button { showAdd = true } label: { Label("Add competitor", systemImage: "plus") }
                    .buttonStyle(.secondaryTinted)
                Text("Competitor positions update when you refresh ranks.").font(.caption).foregroundStyle(DS.textTertiary)
            }
        }
    }

    /// Keyword × app matrix.
    private var comparisonTable: some View {
        let rows = app.keywords.map { Row(keyword: $0, mine: $0.currentPosition, theirs: $0.competitorPositions) }
            .sorted { ($0.mine ?? 999) < ($1.mine ?? 999) }
        let rivals = Array(app.competitors.prefix(DS.isMac ? 6 : 3))
        return VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Rank comparison", subtitle: "Green where you beat every competitor shown").padding(DS.gutter)
            HStack(spacing: 6) {
                Text("Keyword").frame(maxWidth: .infinity, alignment: .leading)
                AppIcon(url: app.iconURL, size: 22).frame(width: 52)
                ForEach(rivals) { r in AppIcon(url: r.iconURL.flatMap(URL.init(string:)), size: 22).frame(width: 52) }
            }
            .font(.caption.weight(.semibold)).foregroundStyle(DS.textTertiary)
            .padding(.horizontal, 14).frame(minHeight: 36).background(DS.cardRaised)
            ForEach(rows) { row in
                let best = rivals.compactMap { row.theirs[$0.id] }.min() ?? 999
                HStack(spacing: 6) {
                    Text(row.keyword.term).font(.subheadline).foregroundStyle(DS.text).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Text(row.mine.map { "#\($0)" } ?? "—").font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(row.mine != nil && (row.mine ?? 999) < best ? DS.positive : DS.text).frame(width: 52)
                    ForEach(rivals) { r in
                        Text(row.theirs[r.id].map { "#\($0)" } ?? "—").font(.subheadline).monospacedDigit().foregroundStyle(DS.textSecondary).frame(width: 52)
                    }
                }
                .padding(.horizontal, 14).frame(minHeight: 44)
                Divider()
            }
        }
        .background(DS.card, in: RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.radius, style: .continuous).strokeBorder(DS.border))
    }
}

struct CompetitorCard: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp
    let competitor: CompetitorRef

    var body: some View {
        let pairs = app.keywords.map { (mine: $0.currentPosition ?? 999, theirs: $0.competitorPositions[competitor.id] ?? 999, term: $0.term) }
        let wins = pairs.filter { $0.mine < $0.theirs }.count
        let theirTop = pairs.filter { $0.theirs <= 10 }.count
        let gaps = pairs.filter { $0.theirs <= 20 && $0.mine > 50 }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                AppIcon(url: competitor.iconURL.flatMap(URL.init(string:)), size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(competitor.name).font(.subheadline.weight(.semibold)).foregroundStyle(DS.text).lineLimit(2)
                    Text(competitor.developer).font(.caption).foregroundStyle(DS.textSecondary).lineLimit(1)
                }
                Spacer()
                Menu {
                    Button(role: .destructive) { model.removeCompetitor(competitor.id, from: app) } label: { Label("Remove competitor", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(DS.textSecondary).frame(width: DS.minTouch, height: DS.minTouch)
                }
                .menuStyle(.button).buttonStyle(.plain)
                .accessibilityLabel("Competitor options")
            }
            HStack(spacing: 0) {
                mini("\(wins)/\(pairs.count)", "You lead", DS.positive)
                mini("\(theirTop)", "Their top 10", DS.text)
                mini("\(gaps.count)", "Gaps", gaps.isEmpty ? DS.text : DS.warning)
            }
            if !gaps.isEmpty {
                Text("They rank, you don't: " + gaps.prefix(4).map { "\($0.term) (#\($0.theirs))" }.joined(separator: ", "))
                    .font(.caption).foregroundStyle(DS.textSecondary)
            }
        }
        .card(padding: 14)
    }

    private func mini(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.dsMetric).monospacedDigit().foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(DS.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                VStack(alignment: .leading, spacing: 18) {
                    AppSearchPanel(country: app.country, actionTitle: "Add", excludedIds: Set(app.competitors.map(\.id) + [app.appId])) { picked in
                        model.addCompetitor(picked, to: app)
                        dismiss()
                    }
                    if !suggestions.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionTitle("Suggested", subtitle: "Ranking for your highest-volume keyword")
                            ForEach(suggestions) { s in
                                StoreAppRow(app: s, actionTitle: "Add") {
                                    model.addCompetitor(s, to: app)
                                    dismiss()
                                }
                                if s.id != suggestions.last?.id { Divider() }
                            }
                        }
                        .card()
                    }
                }
                .padding(DS.gutter)
            }
            .canvasBackground()
            .navigationTitle("Add competitor")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .sheetFrame()
        .task {
            guard let top = app.keywords.max(by: { ($0.volume ?? 0) < ($1.volume ?? 0) }),
                  let results = try? await model.client.search(top.term, country: app.country, limit: 10) else { return }
            let excluded = Set(app.competitors.map(\.id) + [app.appId])
            suggestions = Array(results.filter { !excluded.contains($0.id) }.prefix(5))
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
    @State private var filter: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if loading && reviews.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 140)
            } else if let error, reviews.isEmpty {
                ErrorNote(message: error) { Task { await load() } }
            } else if reviews.isEmpty {
                ContentUnavailableView("No recent reviews", systemImage: "text.bubble", description: Text("Nobody has reviewed this app in the \(app.storefront.name) store recently."))
                    .card()
            } else {
                summary
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Chip(title: "All \(reviews.count)", isSelected: filter == nil) { filter = nil }
                        ForEach((1...5).reversed(), id: \.self) { star in
                            Chip(title: "\(star)★ \(reviews.filter { $0.rating == star }.count)", isSelected: filter == star) { filter = star }
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(reviews.filter { filter == nil || $0.rating == filter }) { ReviewCard(review: $0) }
                }
            }
        }
        .task { if reviews.isEmpty { await load() } }
    }

    private var summary: some View {
        let avg = Double(reviews.map(\.rating).reduce(0, +)) / Double(max(reviews.count, 1))
        return HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: "%.1f", avg)).font(.system(size: 44, weight: .bold, design: .rounded)).foregroundStyle(DS.text)
                StarRating(rating: avg, size: 12)
                Text("Last \(reviews.count) reviews").font(.caption).foregroundStyle(DS.textTertiary)
            }
            VStack(spacing: 6) {
                ForEach((1...5).reversed(), id: \.self) { star in
                    let count = reviews.filter { $0.rating == star }.count
                    HStack(spacing: 8) {
                        Text("\(star)").font(.caption.weight(.semibold)).foregroundStyle(DS.textSecondary).frame(width: 12)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(DS.border)
                                Capsule().fill(star >= 4 ? DS.positive : star == 3 ? DS.warning : DS.negative)
                                    .frame(width: geo.size.width * CGFloat(count) / CGFloat(max(reviews.count, 1)))
                            }
                        }
                        .frame(height: 6)
                        Text("\(count)").font(.caption).monospacedDigit().foregroundStyle(DS.textTertiary).frame(width: 26, alignment: .trailing)
                    }
                }
            }
        }
        .card()
    }

    private func load() async {
        model.activeLoads += 1
        defer { model.activeLoads -= 1 }
        loading = true
        defer { loading = false }
        do {
            reviews = try await model.client.reviews(appId: app.appId, country: app.country)
            error = nil
        } catch where error.isCancellation {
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
                    Text(date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(DS.textTertiary)
                }
            }
            Text(review.title).font(.subheadline.weight(.semibold)).foregroundStyle(DS.text)
            Text(review.body).font(.subheadline).foregroundStyle(DS.textSecondary).lineLimit(expanded ? nil : 4)
            HStack {
                Text("\(review.author)\(review.version.map { " · v\($0)" } ?? "")").font(.caption).foregroundStyle(DS.textTertiary)
                Spacer()
                if review.body.count > 180 {
                    Button(expanded ? "Less" : "More") { withAnimation { expanded.toggle() } }
                        .font(.footnote.weight(.semibold)).frame(minWidth: DS.minTouch, minHeight: DS.minTouch)
                }
            }
        }
        .card(padding: 14)
    }
}

// MARK: - Listing

struct ListingSection: View {
    @Environment(\.openURL) private var openURL
    let app: TrackedApp
    @State private var showFullDescription = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !app.screenshotURLStrings.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(app.screenshotURLStrings, id: \.self) { s in
                            AsyncImage(url: URL(string: s)) { $0.resizable().scaledToFit() } placeholder: { DS.cardRaised }
                                .frame(height: 300)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.border))
                        }
                    }
                }
                .accessibilityLabel("Screenshots")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 16, alignment: .top)], spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionTitle("Details").padding(.bottom, 8)
                    fact("Version", app.version)
                    fact("Updated", app.currentVersionDate?.formatted(date: .abbreviated, time: .omitted))
                    fact("Price", app.formattedPrice)
                    fact("Category", app.genre)
                    fact("Ratings", app.ratingCount.map { "\($0.formatted()) · \(String(format: "%.2f", app.rating ?? 0))★" })
                    fact("App ID", String(app.appId))
                }
                .card()
                if let notes = app.releaseNotes, !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle("What's new")
                        Text(notes).font(.subheadline).foregroundStyle(DS.textSecondary).lineLimit(10)
                    }
                    .card()
                }
            }
            if !app.appDescription.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle("Description", subtitle: "\(app.appDescription.count) of \(MetadataLimits.description) characters")
                    Text(app.appDescription).font(.subheadline).foregroundStyle(DS.textSecondary).lineLimit(showFullDescription ? nil : 8)
                        .textSelection(.enabled)
                    Button(showFullDescription ? "Show less" : "Show more") { withAnimation { showFullDescription.toggle() } }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: DS.minTouch)
                }
                .card()
            }
            if let url = app.storeURL {
                Button { openURL(url) } label: { Label("Open in App Store", systemImage: "arrow.up.right.square") }
                    .buttonStyle(.secondaryTinted)
            }
        }
    }

    @ViewBuilder private func fact(_ label: String, _ value: String?) -> some View {
        if let value {
            HStack {
                Text(label).font(.subheadline).foregroundStyle(DS.textSecondary)
                Spacer()
                Text(value).font(.subheadline.weight(.medium)).foregroundStyle(DS.text).multilineTextAlignment(.trailing)
            }
            .frame(minHeight: 36)
            Divider()
        }
    }
}
