import SwiftUI
import SwiftData
import ASOKit

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.hasOnboarded {
                #if os(macOS)
                MacShell()
                #else
                PhoneShell()
                #endif
            } else {
                OnboardingView()
            }
        }
        .animation(.easeInOut(duration: 0.3), value: model.hasOnboarded)
        .task {
            await model.apply(launch: LaunchOptions.current)
            await model.loadKeywordStatus()
            await model.syncCharts()
        }
    }
}

/// The navigation stack for one section, with every pushable destination.
struct SectionStack: View {
    @Environment(AppModel.self) private var model
    let section: AppModel.Section

    var body: some View {
        NavigationStack(path: Binding(get: { model.path(for: section) }, set: { model.paths[section] = $0 })) {
            SectionRoot(section: section)
                .loadingBar()
                .navigationDestination(for: AppModel.Route.self) { RouteView(route: $0).loadingBar() }
        }
    }
}

struct SectionRoot: View {
    let section: AppModel.Section
    var body: some View {
        switch section {
        case .apps: MyAppsView()
        case .compare: CompareView()
        case .keywords: KeywordsHomeView()
        case .charts: ExploreView()
        }
    }
}

struct RouteView: View {
    @Environment(AppModel.self) private var model
    let route: AppModel.Route
    var body: some View {
        switch route {
        case let .app(id):
            if let app = model.trackedApp(id) { AppView(app: app) } else { MissingItemView() }
        case let .searches(id):
            if let app = model.trackedApp(id) { SearchesView(app: app) } else { MissingItemView() }
        case let .appTab(id, tab):
            if let app = model.trackedApp(id) {
                if tab == .keywords { SearchesView(app: app) } else { AppToolView(app: app, tab: tab) }
            } else { MissingItemView() }
        case let .keyword(id):
            if let keyword = model.trackedKeyword(id) { KeywordDetailView(keyword: keyword) } else { MissingItemView() }
        case let .research(term):
            KeywordAnalysisView(term: term)
        case .countries:
            @Bindable var model = model
            CountryList(country: $model.defaultCountry)
        }
    }
}

struct MissingItemView: View {
    var body: some View {
        ContentUnavailableView("No longer tracked", systemImage: "trash", description: Text("This item was removed."))
    }
}

/// Shared sheets and alerts for the main shell.
struct ShellModifiers: ViewModifier {
    @Environment(AppModel.self) private var model
    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .sheet(isPresented: $model.showAddApp) { AddAppSheet() }
            .sheet(isPresented: $model.showSettings) { SettingsView() }
    }
}

#if os(iOS)
struct PhoneShell: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.section) {
            ForEach(AppModel.Section.allCases) { section in
                SectionStack(section: section)
                    .tabItem { Label(section.title, systemImage: section.systemImage) }
                    .tag(section)
            }
        }
        .modifier(ShellModifiers())
    }
}
#endif

#if os(macOS)
struct MacShell: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TrackedApp.addedAt) private var apps: [TrackedApp]

    enum SidebarItem: Hashable {
        case section(AppModel.Section)
        case app(PersistentIdentifier)
    }

    private var selection: Binding<SidebarItem?> {
        Binding(
            get: { model.sidebarApp.map(SidebarItem.app) ?? .section(model.section) },
            set: { item in
                switch item {
                case let .app(id)?:
                    if model.sidebarApp != id { model.appPath = [] }
                    model.section = .apps; model.sidebarApp = id
                case let .section(s)?:
                    if model.sidebarApp != nil || model.section != s { model.paths[s] = [] }
                    model.section = s; model.sidebarApp = nil
                case nil: break
                }
            })
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                Section {
                    ForEach(AppModel.Section.allCases) { section in
                        Label(section.title, systemImage: section.systemImage).tag(SidebarItem.section(section))
                    }
                }
                Section("Your apps") {
                    ForEach(apps) { app in
                        HStack(spacing: 8) {
                            AppIcon(url: app.iconURL, size: 24)
                            Text(app.name).lineLimit(1)
                            Spacer()
                            if model.isRefreshing(app) { ProgressView().controlSize(.mini) }
                        }
                        .tag(SidebarItem.app(app.persistentModelID))
                        .contextMenu {
                            Button("Check Again") { Task { await model.refresh(app) } }
                            Button("Stop Tracking", role: .destructive) { if model.sidebarApp == app.persistentModelID { model.closeApp() }; model.deleteApp(app) }
                        }
                    }
                    Button { model.showAddApp = true } label: { Label("Track an app…", systemImage: "plus") }
                        .buttonStyle(.plain).foregroundStyle(DS.accent)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    BrandMark(size: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("ASO").font(.headline)
                        Text(Storefront.forCode(model.defaultCountry).flag + " " + Storefront.forCode(model.defaultCountry).name)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.showSettings = true } label: { Image(systemName: "gearshape") }
                        .buttonStyle(.borderless)
                        .help("Settings")
                }
                .padding(12)
            }
        } detail: {
            Group {
                if let id = model.sidebarApp, let app = apps.first(where: { $0.persistentModelID == id }) {
                    NavigationStack(path: Binding(get: { model.appPath }, set: { model.appPath = $0 })) {
                        AppView(app: app)
                            .loadingBar()
                            .navigationDestination(for: AppModel.Route.self) { RouteView(route: $0).loadingBar() }
                    }
                    .id(id)
                } else {
                    SectionStack(section: model.section).id(model.section)
                }
            }
            .canvasBackground()
        }
        .modifier(ShellModifiers())
    }
}
#endif
