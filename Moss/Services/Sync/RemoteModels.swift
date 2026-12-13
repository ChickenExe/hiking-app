import Foundation

// Row shapes for the Supabase tables in supabase/schema.sql. Column names are
// mapped explicitly rather than with a key strategy, which would mangle "IDs".

/// A row of `public.trails`.
struct RemoteTrail: Decodable {
    let id: String
    let name: String
    let summary: String
    let region: String?
    let distanceMeters: Double
    let estimatedMinutes: Int
    let elevationGainMeters: Double?
    let difficulty: Difficulty
    let imageURL: String?
    let isFeatured: Bool
    let sortOrder: Int
    let route: [Coordinate]
    let waypoints: [Waypoint]
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, summary, region, difficulty, route, waypoints
        case distanceMeters = "distance_meters"
        case estimatedMinutes = "estimated_minutes"
        case elevationGainMeters = "elevation_gain_meters"
        case imageURL = "image_url"
        case isFeatured = "is_featured"
        case sortOrder = "sort_order"
        case updatedAt = "updated_at"
    }

    var trail: Trail {
        Trail(
            id: id,
            name: name,
            summary: summary,
            region: region,
            distanceMeters: distanceMeters,
            estimatedMinutes: estimatedMinutes,
            elevationGainMeters: elevationGainMeters,
            difficulty: difficulty,
            // A bundled photo with this name still wins over the remote one.
            imageName: "trail-\(id)",
            imageURL: imageURL,
            isFeatured: isFeatured,
            sortOrder: sortOrder,
            route: route,
            waypoints: waypoints,
            updatedAt: updatedAt
        )
    }
}

/// A row of `public.walks`. `user_id` is filled in by the database from the token.
/// PostgREST bulk upserts need every row to have the same keys, so optionals are
/// always encoded (as null when absent).
struct RemoteWalk: Encodable {
    let id: UUID
    let trailID: String
    let trailName: String
    let startedAt: Date
    let endedAt: Date?
    let distanceMeters: Double
    let durationSeconds: Double
    let elevationGainMeters: Double
    let reachedWaypointIDs: [String]
    let track: [TrackPoint]
    let notes: String
    let isCompleted: Bool
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, track, notes
        case trailID = "trail_id"
        case trailName = "trail_name"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case distanceMeters = "distance_meters"
        case durationSeconds = "duration_seconds"
        case elevationGainMeters = "elevation_gain_meters"
        case reachedWaypointIDs = "reached_waypoint_ids"
        case isCompleted = "is_completed"
        case updatedAt = "updated_at"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(trailID, forKey: .trailID)
        try c.encode(trailName, forKey: .trailName)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(endedAt, forKey: .endedAt)
        try c.encode(distanceMeters, forKey: .distanceMeters)
        try c.encode(durationSeconds, forKey: .durationSeconds)
        try c.encode(elevationGainMeters, forKey: .elevationGainMeters)
        try c.encode(reachedWaypointIDs, forKey: .reachedWaypointIDs)
        try c.encode(track, forKey: .track)
        try c.encode(notes, forKey: .notes)
        try c.encode(isCompleted, forKey: .isCompleted)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

/// A row of `public.walk_photos`.
struct RemoteWalkPhoto: Encodable {
    let id: UUID
    let walkID: UUID
    let waypointID: String?
    let storagePath: String
    let takenAt: Date
    let latitude: Double?
    let longitude: Double?

    enum CodingKeys: String, CodingKey {
        case id, latitude, longitude
        case walkID = "walk_id"
        case waypointID = "waypoint_id"
        case storagePath = "storage_path"
        case takenAt = "taken_at"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(walkID, forKey: .walkID)
        try c.encode(waypointID, forKey: .waypointID)
        try c.encode(storagePath, forKey: .storagePath)
        try c.encode(takenAt, forKey: .takenAt)
        try c.encode(latitude, forKey: .latitude)
        try c.encode(longitude, forKey: .longitude)
    }
}
