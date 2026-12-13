import SwiftUI

struct RootView: View {
    var body: some View {
        if AppSettings.shared.hasOnboarded {
            MainTabs()
                .transition(.opacity)
        } else {
            OnboardingView()
                .transition(.opacity)
        }
    }
}

private struct MainTabs: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        TabView(selection: $app.selectedTab) {
            DiscoverView()
                .tabItem { Label("Discover", systemImage: "leaf") }
                .tag(AppModel.Tab.discover)
            ExploreView()
                .tabItem { Label("Explore", systemImage: "magnifyingglass") }
                .tag(AppModel.Tab.explore)
            JournalView()
                .tabItem { Label("Journal", systemImage: "book") }
                .tag(AppModel.Tab.journal)
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person") }
                .tag(AppModel.Tab.profile)
        }
        .tint(Color.mossInk)
        // The design is light outside a walk; its colours don't adapt to dark mode.
        .preferredColorScheme(.light)
        .fullScreenCover(item: $app.activeWalk) { session in
            WalkFlowView(session: session)
                .environment(app)
                .modelContainer(app.container)
        }
        .alert(
            "Location is off",
            isPresented: Binding(get: { app.locationDeniedTrail != nil }, set: { if !$0 { app.locationDeniedTrail = nil } }),
            presenting: app.locationDeniedTrail
        ) { trail in
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Simulate walk") { app.startSimulatedWalk(trail) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("MOSS uses your location to guide you along the trail, even without signal. Turn it on in Settings.")
        }
        .alert("Location is off", isPresented: $app.isLocationDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Turn on location for MOSS in Settings to find trails near you, or type a place instead.")
        }
        .task {
            app.sync.start()
            await app.sync.syncNow()
        }
    }
}
