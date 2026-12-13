import SwiftUI

/// "View all": every trail in the catalog, closest first.
struct TrailListView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(sortedTrails) { trail in
                    NavigationLink(value: trail) {
                        TrailRow(trail: trail)
                    }
                    .buttonStyle(PressableCardStyle())
                }
            }
            .padding(20)
        }
        .background(Color.mossPaper)
        .navigationTitle("All walks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private var sortedTrails: [Trail] {
        let rest = app.trails.nearby(from: app.location.lastLocation)
        guard let featured = app.trails.featured else { return rest }
        return [featured] + rest
    }
}
