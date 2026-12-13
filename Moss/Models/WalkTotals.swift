import Foundation

/// Sums over a set of finished walks.
struct WalkTotals: Equatable {
    var walks = 0
    var distanceMeters = 0.0
    var durationSeconds = 0.0
    var elevationGainMeters = 0.0
    var trails = 0
    var discoveries = 0

    init(_ records: [WalkRecord]) {
        walks = records.count
        distanceMeters = records.reduce(0) { $0 + $1.distanceMeters }
        durationSeconds = records.reduce(0) { $0 + $1.durationSeconds }
        elevationGainMeters = records.reduce(0) { $0 + $1.elevationGainMeters }
        trails = Set(records.map(\.trailID)).count
        discoveries = Set(records.flatMap(\.reachedWaypointIDs)).count
    }
}

/// A month of walks in the journal, newest first.
struct WalkMonth: Identifiable {
    let id: Date
    let walks: [WalkRecord]

    /// `records` must be sorted newest first.
    static func group(_ records: [WalkRecord], calendar: Calendar = .current) -> [WalkMonth] {
        Dictionary(grouping: records) { calendar.dateInterval(of: .month, for: $0.startedAt)?.start ?? $0.startedAt }
            .map { WalkMonth(id: $0.key, walks: $0.value) }
            .sorted { $0.id > $1.id }
    }
}
