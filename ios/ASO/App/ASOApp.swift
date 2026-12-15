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
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .id(model.darkTheme)
                .preferredColorScheme(model.appearance.scheme)
                .environment(model)
                .modelContainer(container)
                #if os(macOS)
                .frame(minWidth: 980, minHeight: 640)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Track App…") { model.showAddApp = true }
                    .keyboardShortcut("n")
            }
            CommandMenu("Ranks") {
                Button("Refresh All Apps") { Task { await model.refreshAll() } }
                    .keyboardShortcut("r")
                    .disabled(model.isRefreshingAny)
            }
            CommandGroup(after: .sidebar) {
                ForEach(Array(AppModel.Section.allCases.enumerated()), id: \.element) { index, section in
                    Button(section.title) { model.section = section; model.sidebarApp = nil }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
            }
        }
        #endif

        #if os(macOS)
        Settings {
            SettingsView(embedded: true)
                .id(model.darkTheme)
                .preferredColorScheme(model.appearance.scheme)
                .environment(model)
                .modelContainer(container)
                .frame(width: 560, height: 680)
        }
        #endif
    }
}
