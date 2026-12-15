import SwiftUI
import SwiftData
import ASOKit

/// Home: every tracked app with today's chart rank, rating, reach and keywords.
/// Swipe a card right to pin it to the top, left to delete it (with Undo).
struct MyAppsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]
    @State private var deleted: DeletedApp?
    @State private var toast: String?
    @State private var toastToken = 0

    var body: some View {
        let groups = Pins.order(apps, pins: model.pinnedApps) { model.pinKey($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    MacPageTitle(title: "My apps")
                    Text(subtitle).font(.body).foregroundStyle(DS.textSecondary)
                }
                if apps.isEmpty {
                    emptyState
                } else {
                    if !groups.pinned.isEmpty {
                        section("Pinned", groups.pinned)
                    }
                    section(groups.pinned.isEmpty ? nil : "All apps", groups.others)
                    Button { model.showAddApp = true } label: { Label("Track an app", systemImage: "plus") }
                        .buttonStyle(.secondaryTinted(fullWidth: true))
                        .accessibilityIdentifier("trackAnotherApp")
                    if !DS.isMac {
                        Text("Swipe a card right to pin it, left to delete it.")
                            .font(.footnote).foregroundStyle(DS.textTertiary)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .screenColumn(maxWidth: 1100)
            .animation(.spring(duration: 0.35), value: model.pinnedApps)
            .animation(.spring(duration: 0.35), value: apps.map(\.appId))
        }
        .canvasBackground()
        .overlay(alignment: .bottom) { undoToast }
        .animation(.spring(duration: 0.3), value: toast)
        .navigationTitle("My apps")
        .largeTitle()
        .refreshable {
            await model.loadCountryRanks(for: apps)
            await model.refreshAll()
        }
        .shellToolbar()
        .task(id: apps.map(\.appId)) {
            await model.loadCountryRanks(for: apps)
        }
    }

    @ViewBuilder
    private func section(_ title: String?, _ list: [TrackedApp]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if let title {
                    Text(title.uppercased()).tracking(0.3)
                        .font(.footnote.weight(.semibold)).foregroundStyle(DS.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                    ForEach(list) { app in
                        SwipeActionsCard(pinned: model.isPinned(app),
                                         onTap: { model.openApp(app) },
                                         onPin: { pin(app) },
                                         onDelete: { delete(app) }) {
                            AppSummaryCard(app: app, pinned: model.isPinned(app))
                        }
                        .accessibilityIdentifier("todayApp")
                        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96)),
                                                removal: .opacity.combined(with: .move(edge: .leading))))
                    }
                }
            }
        }
    }

    private func pin(_ app: TrackedApp) {
        let wasPinned = model.isPinned(app)
        model.togglePin(app)
        deleted = nil
        show(wasPinned ? "Unpinned \(app.name)" : "Pinned \(app.name)")
    }

    private func delete(_ app: TrackedApp) {
        let name = app.name
        deleted = model.deleteWithUndo(app)
        show("Removed \(name)")
    }

    private func show(_ text: String) {
        toast = text
        toastToken += 1
    }

    @ViewBuilder private var undoToast: some View {
        if let toast {
            HStack {
                Text(toast).font(.body).foregroundStyle(.white).lineLimit(1)
                Spacer()
                if deleted != nil {
                    Button("Undo") {
                        if let d = deleted { model.restore(d) }
                        deleted = nil
                        self.toast = nil
                    }
                    .font(.body.weight(.bold)).foregroundStyle(Color(light: 0x93C5FD, dark: 0x93C5FD))
                    .frame(minWidth: 64, minHeight: 44)
                    .accessibilityIdentifier("undoDelete")
                }
            }
            .padding(.leading, 16).padding(.trailing, 6)
            .frame(minHeight: 52)
            .frame(maxWidth: 520)
            .background(Color(light: 0x0F172A, dark: 0x1D222B), in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            .padding(.horizontal, 16).padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: toastToken) {
                try? await Task.sleep(nanoseconds: (deleted == nil ? 2 : 6) * 1_000_000_000)
                if !Task.isCancelled { self.toast = nil; deleted = nil }
            }
        }
    }

    private var subtitle: String {
        let n = apps.count
        let base = "\(n) app\(n == 1 ? "" : "s") · ranks recorded every hour in 174 countries"
        if let p = model.refreshing.values.first { return "Checking “\(p.current)” · \(p.done) of \(p.total)" }
        return n == 0 ? "Ranks recorded every hour in 174 countries" : base
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "app.badge")
                .font(.system(size: 34, weight: .semibold)).foregroundStyle(DS.accent)
                .accessibilityHidden(true)
            Text("Track your first app").font(.title2.weight(.bold)).foregroundStyle(DS.text)
            Text("Add any app from the App Store — yours or a competitor's. You'll see where it ranks in the charts in every country, and where it shows up when people search.")
                .font(.body).foregroundStyle(DS.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { model.showAddApp = true } label: { Label("Track an app", systemImage: "plus") }
                .buttonStyle(.primary(fullWidth: true))
                .accessibilityIdentifier("emptyTrackApp")
        }
        .card(padding: 20)
    }
}

/// A card you can swipe: right past the threshold pins (or unpins), left deletes.
/// Taps open it; on the Mac (and with VoiceOver) the same actions are in the context menu.
struct SwipeActionsCard<Content: View>: View {
    let pinned: Bool
    let onTap: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void
    @ViewBuilder var content: Content

    @State private var dx: CGFloat = 0
    @State private var horizontal: Bool?
    @State private var armed = false
    private let threshold: CGFloat = 96

    var body: some View {
        ZStack {
            if dx > 0 {
                actionBackground(color: Color(light: 0xB45309, dark: 0xB45309), alignment: .leading) {
                    Label(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash.fill" : "pin.fill")
                }
            } else if dx < 0 {
                actionBackground(color: Color(light: 0xB91C1C, dark: 0xB91C1C), alignment: .trailing) {
                    Label("Delete", systemImage: "trash.fill")
                }
            }
            content
                .offset(x: dx)
                .contentShape(Rectangle())
                .onTapGesture { if dx == 0 { onTap() } }
                .simultaneousGesture(drag)
        }
        .clipShape(RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
        .contextMenu {
            Button { onPin() } label: { Label(pinned ? "Unpin" : "Pin to top", systemImage: pinned ? "pin.slash" : "pin") }
            Button(role: .destructive) { onDelete() } label: { Label("Delete", systemImage: "trash") }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onTap() }
        .accessibilityAction(named: pinned ? "Unpin" : "Pin") { onPin() }
        .accessibilityAction(named: "Delete") { onDelete() }
    }

    private func actionBackground<L: View>(color: Color, alignment: Alignment, @ViewBuilder label: () -> L) -> some View {
        label()
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .scaleEffect(armed ? 1.12 : 1)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .background(color)
            .animation(.spring(duration: 0.2), value: armed)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { v in
                if horizontal == nil { horizontal = abs(v.translation.width) > abs(v.translation.height) * 1.2 }
                guard horizontal == true else { return }
                let w = v.translation.width
                // Follow the finger, then resist past 1.6× the threshold.
                let limit = threshold * 1.6
                dx = abs(w) <= limit ? w : (w > 0 ? 1 : -1) * (limit + (abs(w) - limit) * 0.25)
                let nowArmed = abs(dx) > threshold
                if nowArmed != armed {
                    armed = nowArmed
                    #if os(iOS)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    #endif
                }
            }
            .onEnded { _ in
                defer { horizontal = nil; armed = false }
                guard horizontal == true else { return }
                if dx > threshold {
                    withAnimation(.spring(duration: 0.3)) { dx = 0 }
                    onPin()
                } else if dx < -threshold {
                    withAnimation(.easeIn(duration: 0.2)) { dx = -700 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onDelete() }
                } else {
                    withAnimation(.spring(duration: 0.3)) { dx = 0 }
                }
            }
    }
}

/// One tracked app on the home screen.
struct AppSummaryCard: View {
    @Environment(AppModel.self) private var model
    let app: TrackedApp
    var pinned = false

    var body: some View {
        let head = model.headline(app.appId, country: app.country)
        let reach = model.chartingCountries(app.appId)
        let top10 = app.keywords.filter { ($0.currentPosition ?? 999) <= 10 }.count
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                AppIcon(url: app.iconURL, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(app.name).font(.headline).foregroundStyle(DS.text).lineLimit(1)
                        if pinned {
                            Image(systemName: "pin.fill").font(.caption.weight(.bold))
                                .foregroundStyle(Color(light: 0xB45309, dark: 0xFBBF24))
                                .accessibilityLabel("Pinned")
                        }
                    }
                    HStack(spacing: 6) {
                        Text(app.categoryName).lineLimit(1)
                        Text("\(app.storefront.flag) \(app.country.uppercased())")
                            .font(.caption.weight(.bold)).foregroundStyle(DS.textSecondary)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(DS.neutralSoft, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .font(.subheadline).foregroundStyle(DS.textSecondary)
                }
                Spacer(minLength: 4)
                if model.isRefreshing(app) { ProgressView().controlSize(.small) }
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(DS.textTertiary)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 6) {
                StatTile(label: head.map { "Top \($0.kind.title)" } ?? "Chart rank",
                         value: head.map { "#\($0.rank)" } ?? (model.countryRanks[app.appId] == nil ? "…" : "–"),
                         unit: head == nil ? "not ranked" : app.country.uppercased())
                StatTile(label: "Rating", value: app.rating.map { String(format: "%.1f", $0) } ?? "–",
                         unit: app.ratingCount.map { "\(Self.compact($0)) ratings" }, star: app.rating != nil)
                StatTile(label: "Charting", value: reach.map { "\($0)" } ?? "…", unit: "countries")
                StatTile(label: "Top 10", value: app.keywords.isEmpty ? "–" : "\(top10)",
                         suffix: app.keywords.isEmpty ? nil : "/\(app.keywords.count)", unit: "searches")
            }
        }
        .card(padding: 14)
    }

    static func compact(_ n: Int) -> String {
        n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1_000_000)
            : n >= 1_000 ? String(format: "%.0fK", Double(n) / 1_000) : "\(n)"
    }
}

/// A small tinted tile: label, big number, unit.
struct StatTile: View {
    let label: String
    let value: String
    var suffix: String?
    var unit: String?
    var star = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Small enough that "Top Grossing" fits on one line in a quarter-width tile.
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(DS.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.7).allowsTightening(true)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(DS.text)
                if let suffix { Text(suffix).font(.footnote.weight(.semibold)).foregroundStyle(DS.textTertiary) }
                if star { Image(systemName: "star.fill").font(.caption2).foregroundStyle(DS.gold) }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            if let unit { Text(unit).font(.system(size: 10)).foregroundStyle(DS.textSecondary).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Label over a big number, used in rows of four.
struct MiniStat: View {
    let label: String
    let value: String
    var unit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(DS.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.7).allowsTightening(true)
            Text(value).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(DS.text).lineLimit(1).minimumScaleFactor(0.7)
            if let unit { Text(unit).font(.caption2).foregroundStyle(DS.textTertiary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Settings and "track an app" buttons on every main screen.
struct ShellToolbarModifier: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.showAddApp = true } label: { Label("Track an app", systemImage: "plus") }
                    .accessibilityIdentifier("toolbarAddApp")
            }
            #if os(iOS)
            ToolbarItem(placement: .topBarLeading) {
                Button { model.showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                    .accessibilityIdentifier("openSettings")
            }
            #endif
        }
    }
}

extension View {
    func shellToolbar() -> some View { modifier(ShellToolbarModifier()) }
}
