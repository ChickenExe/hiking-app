import SwiftUI

/// "View all": every trail, closest first, with search and filters.
struct TrailListView: View {
    private enum Filter: Hashable, Identifiable {
        case all, saved, difficulty(Difficulty)

        static let options: [Filter] = [.all, .saved] + Difficulty.allCases.map(Filter.difficulty)

        var id: Self { self }

        var label: String {
            switch self {
            case .all: "All"
            case .saved: "Saved"
            case .difficulty(let difficulty): difficulty.label
            }
        }
    }

    @Environment(AppModel.self) private var app
    @State private var search = ""
    @State private var filter: Filter = .all

    var body: some View {
        let trails = visibleTrails

        ScrollView {
            VStack(spacing: 16) {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Filter.options) { option in
                            FilterChip(title: option.label, isSelected: filter == option) { filter = option }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)

                if trails.isEmpty {
                    EmptyStateView(
                        title: "No walks found",
                        systemImage: "magnifyingglass",
                        message: filter == .saved && search.isEmpty
                            ? "Tap the heart on a trail to save it for later."
                            : "Try a different search or filter."
                    )
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(trails) { trail in
                            NavigationLink(value: trail) { TrailRow(trail: trail, walker: app.location.lastLocation) }
                                .buttonStyle(PressableCardStyle())
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
            .padding(.vertical, 12)
            .readableWidth()
        }
        .background(Color.mossPaper)
        .searchable(text: $search, prompt: "Trail, region or discovery")
        .navigationTitle("All walks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private var visibleTrails: [Trail] {
        app.trails.nearest(to: app.location.lastLocation).filter { trail in
            let matchesFilter = switch filter {
            case .all: true
            case .saved: AppSettings.shared.isSaved(trail.id)
            case .difficulty(let difficulty): trail.difficulty == difficulty
            }
            return matchesFilter && trail.matches(search)
        }
    }
}
