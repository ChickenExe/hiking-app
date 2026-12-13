import SwiftData
import SwiftUI

/// Ideas for the next walk: today's pick, saved trails, collections, and
/// discoveries still to find.
struct DiscoverView: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<WalkRecord> { $0.isCompleted == true }) private var walks: [WalkRecord]
    @State private var path = NavigationPath()

    var body: some View {
        let catalog = DiscoverCatalog(
            trails: app.trails.trails,
            walkedTrailIDs: Set(walks.map(\.trailID)),
            reachedWaypointIDs: Set(walks.flatMap(\.reachedWaypointIDs)),
            day: .now
        )
        let saved = app.trails.trails.filter { AppSettings.shared.isSaved($0.id) }

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    ScreenHeader(eyebrow: "Discover", title: "Where to today?")
                        .padding(.horizontal, 20)

                    if let pick = catalog.todaysPick {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(title: "Today's pick", subtitle: nil)
                            FeaturedTrailCard(
                                trail: pick,
                                onOpen: { path.append(pick) },
                                onStart: { Task { await app.startWalk(pick) } }
                            )
                        }
                        .padding(.horizontal, 20)
                    }

                    if !saved.isEmpty {
                        TrailShelf(title: "Saved", subtitle: nil, trails: saved)
                    }

                    ForEach(catalog.collections) { collection in
                        TrailShelf(title: collection.title, subtitle: collection.subtitle, trails: collection.trails)
                    }

                    if !catalog.unfound.isEmpty {
                        UnfoundShelf(items: catalog.unfound)
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 28)
                .readableWidth()
            }
            .scrollIndicators(.hidden)
            .background(Color.mossPaper)
            .refreshable { await app.sync.syncNow() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Trail.self) { TrailDetailView(trail: $0) }
        }
    }
}

private struct SectionTitle: View {
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.mossInk)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Color.mossMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct TrailShelf: View {
    let title: String
    let subtitle: String?
    let trails: [Trail]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: title, subtitle: subtitle)
                .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(trails) { trail in
                        NavigationLink(value: trail) { TrailCard(trail: trail) }
                            .buttonStyle(PressableCardStyle())
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct TrailCard: View {
    let trail: Trail

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TrailArtwork(trail: trail)
                .frame(height: 124)
            VStack(alignment: .leading, spacing: 4) {
                Text(trail.name)
                    .font(.headline)
                    .foregroundStyle(Color.mossInk)
                Text(trail.metaLine)
                    .font(.footnote)
                    .foregroundStyle(Color.mossMuted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(14)
        }
        .frame(width: 232, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .mossCard()
        .accessibilityElement(children: .combine)
    }
}

private struct UnfoundShelf: View {
    let items: [DiscoverCatalog.Unfound]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Still to find", subtitle: "Discoveries waiting along the trails")
                .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(items) { item in
                        NavigationLink(value: item.trail) {
                            VStack(spacing: 8) {
                                WaypointArtwork(waypoint: item.waypoint)
                                    .frame(width: 76, height: 76)
                                    .clipShape(Circle())
                                VStack(spacing: 2) {
                                    Text(item.waypoint.title)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(Color.mossInk)
                                    Text(item.trail.name)
                                        .font(.caption2)
                                        .foregroundStyle(Color.mossMuted)
                                }
                                .multilineTextAlignment(.center)
                            }
                            .frame(width: 96)
                        }
                        .buttonStyle(PressableCardStyle())
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }
}
