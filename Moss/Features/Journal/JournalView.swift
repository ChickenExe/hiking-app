import SwiftData
import SwiftUI

/// Finished walks by month, and the collection of discoveries found so far.
struct JournalView: View {
    private enum Section: String, CaseIterable, Identifiable {
        case walks = "Walks"
        case discoveries = "Discoveries"
        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<WalkRecord> { $0.isCompleted == true }, sort: \WalkRecord.startedAt, order: .reverse)
    private var walks: [WalkRecord]
    @State private var section: Section = .walks

    var body: some View {
        @Bindable var app = app

        NavigationStack(path: $app.journalPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ScreenHeader(eyebrow: "Journal", title: "Your walks so far")
                    HStack(spacing: 8) {
                        ForEach(Section.allCases) { item in
                            FilterChip(title: item.rawValue, isSelected: section == item) { section = item }
                        }
                    }
                    switch section {
                    case .walks:
                        JournalWalks(walks: walks)
                    case .discoveries:
                        JournalDiscoveries(trails: app.trails.trails, reachedWaypointIDs: Set(walks.flatMap(\.reachedWaypointIDs)))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 28)
                .readableWidth()
            }
            .scrollIndicators(.hidden)
            .background(Color.mossPaper)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { WalkDetailLoader(walkID: $0) }
            .navigationDestination(for: Trail.self) { TrailDetailView(trail: $0) }
        }
    }
}

private struct JournalWalks: View {
    let walks: [WalkRecord]

    var body: some View {
        if walks.isEmpty {
            EmptyStateView(
                title: "No walks yet",
                systemImage: "book",
                message: "Finish a walk and it will be kept here with your photos and discoveries."
            )
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(WalkMonth.group(walks)) { month in
                    JournalMonth(month: month)
                }
            }
        }
    }
}

private struct JournalMonth: View {
    let month: WalkMonth

    var body: some View {
        let totals = WalkTotals(month.walks)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(month.id, format: .dateTime.month(.wide).year())
                    .font(.headline)
                    .foregroundStyle(Color.mossInk)
                Spacer()
                Text("\(Format.distance(totals.distanceMeters)) · \(Format.duration(totals.durationSeconds))")
                    .font(.footnote)
                    .foregroundStyle(Color.mossMuted)
            }
            ForEach(month.walks) { walk in
                NavigationLink(value: walk.id) { JournalRow(walk: walk) }
                    .buttonStyle(PressableCardStyle())
            }
        }
        .padding(.bottom, 10)
    }
}

private struct JournalRow: View {
    @Environment(AppModel.self) private var app
    let walk: WalkRecord

    var body: some View {
        HStack(spacing: 14) {
            WalkThumbnail(walk: walk)
                .frame(width: 78, height: 78)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(walk.trailName)
                    .font(.headline)
                    .foregroundStyle(Color.mossInk)
                Text(walk.startedAt, format: .dateTime.weekday(.wide).day().month().hour().minute())
                    .font(.footnote)
                    .foregroundStyle(Color.mossMuted)
                Text("\(Format.distance(walk.distanceMeters)) · \(Format.duration(walk.durationSeconds))")
                    .font(.footnote)
                    .foregroundStyle(Color.mossMuted)
            }
            Spacer(minLength: 4)
            if app.sync.isConfigured, walk.needsSync {
                Image(systemName: "icloud.slash")
                    .font(.caption)
                    .foregroundStyle(Color.mossMuted)
                    .accessibilityLabel("Not synced yet")
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.mossInk)
                .padding(.trailing, 6)
                .accessibilityHidden(true)
        }
        .padding(9)
        .mossCard()
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The walk's first photo, or its trail's artwork.
struct WalkThumbnail: View {
    @Environment(AppModel.self) private var app
    let walk: WalkRecord

    var body: some View {
        if let photo = walk.sortedPhotos.first {
            LocalPhotoView(fileName: photo.fileName, maxPixelSize: 800)
        } else if let trail = app.trails.trail(id: walk.trailID) {
            TrailArtwork(trail: trail)
        } else {
            ForestPlaceholder(seed: walk.trailID).clipped()
        }
    }
}

private struct JournalDiscoveries: View {
    let trails: [Trail]
    let reachedWaypointIDs: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(trails) { trail in
                if !trail.waypoints.isEmpty {
                    NavigationLink(value: trail) {
                        DiscoveryCollectionCard(name: trail.name, waypoints: trail.orderedWaypoints, reachedWaypointIDs: reachedWaypointIDs)
                    }
                    .buttonStyle(PressableCardStyle())
                }
            }
        }
    }
}

private struct DiscoveryCollectionCard: View {
    let name: String
    let waypoints: [Waypoint]
    let reachedWaypointIDs: Set<String>

    var body: some View {
        let found = waypoints.filter { reachedWaypointIDs.contains($0.id) }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(name)
                    .font(.headline)
                    .foregroundStyle(Color.mossInk)
                Spacer()
                Text("\(found) of \(waypoints.count)")
                    .font(.footnote)
                    .foregroundStyle(Color.mossMuted)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10, alignment: .top)], alignment: .leading, spacing: 14) {
                ForEach(waypoints) { waypoint in
                    DiscoveryBadge(waypoint: waypoint, isFound: reachedWaypointIDs.contains(waypoint.id))
                }
            }
        }
        .padding(16)
        .mossCard()
    }
}

private struct DiscoveryBadge: View {
    let waypoint: Waypoint
    let isFound: Bool

    var body: some View {
        VStack(spacing: 6) {
            WaypointArtwork(waypoint: waypoint)
                .frame(width: 58, height: 58)
                .clipShape(Circle())
                .saturation(isFound ? 1 : 0)
                .opacity(isFound ? 1 : 0.35)
            Text(waypoint.title)
                .font(.caption2)
                .foregroundStyle(isFound ? Color.mossInk : Color.mossMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(waypoint.title), \(isFound ? "found" : "not found yet")")
    }
}
