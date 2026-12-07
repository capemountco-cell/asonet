import SwiftUI
import SwiftData

@main
struct ASOApp: App {
    let container: ModelContainer
    @State private var model: AppModel

    init() {
        let schema = Schema(ASOSchema.models)
        let container: ModelContainer
        // UI tests launch with -uiTestingReset to start from a clean first run.
        let uiTesting = ProcessInfo.processInfo.arguments.contains("-uiTestingReset")
        if uiTesting, let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
        }
        do {
            container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: uiTesting))
        } catch {
            // A broken store should never brick the app: fall back to memory.
            container = try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        }
        self.container = container
        _model = State(initialValue: AppModel(context: container.mainContext))
        Appearance.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .modelContainer(container)
                .preferredColorScheme(.dark)
                .tint(.white)
        }
    }
}

/// UIKit appearance so native bars match the black glass design.
enum Appearance {
    static func configure() {
        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        tab.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        tab.backgroundColor = UIColor.black.withAlphaComponent(0.7)
        let item = UITabBarItemAppearance()
        item.normal.iconColor = UIColor.white.withAlphaComponent(0.45)
        item.normal.titleTextAttributes = [.foregroundColor: UIColor.white.withAlphaComponent(0.45), .font: UIFont.systemFont(ofSize: 11, weight: .medium)]
        item.selected.iconColor = .white
        item.selected.titleTextAttributes = [.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 11, weight: .semibold)]
        tab.stackedLayoutAppearance = item
        tab.inlineLayoutAppearance = item
        tab.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterialDark)
        nav.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        nav.titleTextAttributes = [.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 17, weight: .semibold)]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        edge.titleTextAttributes = nav.titleTextAttributes
        UINavigationBar.appearance().scrollEdgeAppearance = edge
    }
}
