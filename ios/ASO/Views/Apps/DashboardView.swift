import SwiftUI
import SwiftData
import ASOKit

struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    @State private var showAdd = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PageHeader(eyebrow: "Your apps", title: "Dashboard") {
                        HStack(spacing: 8) {
                            CircleIconButton(systemName: "plus", label: "Add app") { showAdd = true }
                            CircleIconButton(systemName: "gearshape", label: "Settings") { showSettings = true }
                        }
                    }

                    if let error = model.lastError {
                        ErrorBanner(message: error)
                    }

                    if apps.isEmpty {
                        EmptyStatePanel(systemImage: "square.stack.3d.up", title: "Track your first app",
                                        message: "See where it ranks for every keyword, every day — and what to fix next.",
                                        actionTitle: "Add an app") { showAdd = true }
                    } else {
                        summary
                        VStack(spacing: 12) {
                            ForEach(apps) { app in
                                NavigationLink(value: app) { AppCard(app: app) }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("appCard")
                                    .contextMenu {
                                        Button { Task { await model.refresh(app) } } label: { Label("Refresh ranks", systemImage: "arrow.clockwise") }
                                        Button(role: .destructive) { model.deleteApp(app) } label: { Label("Stop tracking", systemImage: "trash") }
                                    }
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.pagePadding)
                .padding(.bottom, 32)
            }
            .refreshable {
                for app in apps { await model.refresh(app) }
            }
            .asoBackground()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: TrackedApp.self) { AppDetailView(app: $0) }
            .sheet(isPresented: $showAdd) { AddAppSheet() }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private var summary: some View {
        let keywords = apps.flatMap(\.keywords)
        let top10 = keywords.filter { ($0.currentPosition ?? 999) <= 10 }.count
        let ranked = keywords.filter { $0.currentPosition != nil }.count
        let avgVis = apps.isEmpty ? 0 : apps.map(\.visibility).reduce(0, +) / Double(apps.count)
        return HStack(spacing: 12) {
            StatBlock(value: String(format: "%.0f", avgVis), label: "Avg. visibility", tint: .white)
            StatBlock(value: "\(top10)", label: "Top-10 keywords", tint: Theme.positive)
            StatBlock(value: "\(ranked)/\(keywords.count)", label: "Ranked in top 200")
        }
        .glassPanel()
    }
}

struct AppCard: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                AppIconView(url: app.iconURL, size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.name).font(.asoHeadline).foregroundStyle(.white).lineLimit(2)
                    HStack(spacing: 6) {
                        Text(app.storefront.flag)
                        Text(app.developer).lineLimit(1)
                    }
                    .font(.asoCaption).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.textTertiary)
            }
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%.1f", app.visibility)).font(.asoNumber).monospacedDigit().foregroundStyle(.white)
                    Eyebrow("Visibility")
                }
                Spacer()
                VisibilitySparkline(points: app.visibilityHistory(days: 14).map(\.value))
                    .frame(width: 110, height: 40)
            }
            HStack(spacing: 8) {
                Pill(text: "\(app.keywords.count) keywords")
                Pill(text: "\(app.topTenCount) in top 10", tint: Theme.positive)
                if !app.competitors.isEmpty { Pill(text: "\(app.competitors.count) rivals") }
            }
            if let progress = model.refreshing[app.persistentModelID] {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress.fraction).tint(.white)
                    Text("Checking “\(progress.current)” · \(progress.done)/\(progress.total)").font(.system(size: 12)).foregroundStyle(Theme.textTertiary).lineLimit(1)
                }
            } else if let last = app.lastRefreshed {
                Text("Updated \(last.formatted(.relative(presentation: .named)))").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
            }
        }
        .glassPanel()
        .contentShape(Rectangle())
    }
}

struct Pill: View {
    let text: String
    var tint: Color = .white
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint.opacity(0.9))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(tint.opacity(0.1), in: Capsule())
    }
}

/// Tiny line chart of recent visibility.
struct VisibilitySparkline: View {
    let points: [Double]
    var body: some View {
        GeometryReader { geo in
            if points.count >= 2, let maxV = points.max(), let minV = points.min() {
                let range = max(maxV - minV, 1)
                Path { path in
                    for (i, v) in points.enumerated() {
                        let x = geo.size.width * CGFloat(i) / CGFloat(points.count - 1)
                        let y = geo.size.height * (1 - CGFloat((v - minV) / range))
                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }
                .stroke(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            } else {
                Text("Trend after 2 checks").font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
        }
        .accessibilityHidden(true)
    }
}

struct AddAppSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var country: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SheetHeader(eyebrow: "Track an app", title: "Add app") { dismiss() }
                    CountryMenu(country: $country)
                    AppSearchView(country: country.isEmpty ? model.defaultCountry : country, actionTitle: "Track",
                                  excludedIds: Set(model.apps().filter { $0.country == (country.isEmpty ? model.defaultCountry : country) }.map(\.appId))) { app in
                        let tracked = model.addApp(app, country: country.isEmpty ? model.defaultCountry : country)
                        dismiss()
                        Task { await model.refresh(tracked) }
                    }
                }
                .padding(Theme.pagePadding)
            }
            .scrollDismissesKeyboard(.interactively)
            .asoBackground(aurora: false)
            .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear { if country.isEmpty { country = model.defaultCountry } }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }
}

/// Header used at the top of sheets: eyebrow + title + close chip.
struct SheetHeader: View {
    let eyebrow: String
    let title: String
    let onClose: () -> Void
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(eyebrow)
                Text(title).font(.asoTitle).tracking(-0.6).foregroundStyle(.white)
            }
            Spacer()
            CircleIconButton(systemName: "xmark", label: "Close", action: onClose)
        }
        .padding(.top, 8)
    }
}

/// Country selector rendered as a 50pt glass capsule menu.
struct CountryMenu: View {
    @Binding var country: String
    var body: some View {
        Menu {
            Picker("Country", selection: $country) {
                ForEach(Storefront.all) { s in Text("\(s.flag) \(s.name)").tag(s.code) }
            }
        } label: {
            HStack(spacing: 10) {
                Text(Storefront.forCode(country).flag).font(.system(size: 18))
                Text(Storefront.forCode(country).name).font(.asoBodyMedium).foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 50)
            .background(Color.white.opacity(0.04), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.hairline))
            .contentShape(Capsule())
        }
        .accessibilityLabel("Country: \(Storefront.forCode(country).name)")
    }
}
