import SwiftUI

@main
struct MossApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .modelContainer(app.container)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await app.sync.syncNow() }
            }
        }
    }
}
