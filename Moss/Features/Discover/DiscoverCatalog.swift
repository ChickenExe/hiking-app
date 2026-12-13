import Foundation

/// Picks what Discover shows from the trail catalog and the walker's history.
struct DiscoverCatalog {
    struct Collection: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let trails: [Trail]
    }

    struct Unfound: Identifiable {
        let trail: Trail
        let waypoint: Waypoint
        var id: String { waypoint.id }
    }

    let todaysPick: Trail?
    let collections: [Collection]
    /// The next discovery still to find on each trail, then the ones after it.
    let unfound: [Unfound]

    init(trails: [Trail], walkedTrailIDs: Set<String>, reachedWaypointIDs: Set<String>, day: Date, calendar: Calendar = .current) {
        // Changes daily and favours trails not walked yet.
        let fresh = trails.filter { !walkedTrailIDs.contains($0.id) }
        let pool = fresh.isEmpty ? trails : fresh
        let dayNumber = calendar.ordinality(of: .day, in: .era, for: day) ?? 0
        todaysPick = pool.isEmpty ? nil : pool[dayNumber % pool.count]

        collections = [
            Collection(id: "short", title: "Short on time", subtitle: "45 minutes or less",
                       trails: trails.filter { $0.estimatedMinutes <= 45 }.sorted { $0.estimatedMinutes < $1.estimatedMinutes }),
            Collection(id: "climb", title: "Worth the climb", subtitle: "Trails that earn their views",
                       trails: trails.filter { ($0.elevationGainMeters ?? 0) >= 200 }.sorted { ($0.elevationGainMeters ?? 0) > ($1.elevationGainMeters ?? 0) }),
        ].filter { !$0.trails.isEmpty }

        let remaining = trails.map { trail in
            (trail, trail.orderedWaypoints.filter { !reachedWaypointIDs.contains($0.id) })
        }
        let depth = remaining.map(\.1.count).max() ?? 0
        unfound = (0..<depth).flatMap { index in
            remaining.compactMap { trail, waypoints in
                waypoints.indices.contains(index) ? Unfound(trail: trail, waypoint: waypoints[index]) : nil
            }
        }
    }
}
