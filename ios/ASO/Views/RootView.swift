import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.hasOnboarded {
                MainTabView()
                    .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: model.hasOnboarded)
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            DashboardView()
                .tabItem { Label("Apps", systemImage: "square.stack.3d.up.fill") }
                .tag(AppModel.Tab.apps)
            ResearchView()
                .tabItem { Label("Research", systemImage: "magnifyingglass") }
                .tag(AppModel.Tab.research)
            OptimizeView()
                .tabItem { Label("Optimize", systemImage: "wand.and.stars") }
                .tag(AppModel.Tab.optimize)
            ChartsView()
                .tabItem { Label("Charts", systemImage: "chart.bar.fill") }
                .tag(AppModel.Tab.charts)
        }
    }
}
