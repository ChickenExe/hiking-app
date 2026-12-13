import Foundation
import SwiftData

/// A walk the user has started. Saved on the device as it happens, so nothing is
/// lost without signal or if the app is killed; pushed to the backend once completed
/// and online (`needsSync`).
@Model
final class WalkRecord {
    @Attribute(.unique) var id: UUID
    var trailID: String
    var trailName: String
    var startedAt: Date
    var endedAt: Date?
    var distanceMeters: Double = 0
    /// Elapsed walking time, excluding pauses. Final once the walk is completed.
    var durationSeconds: Double = 0
    var pausedSeconds: Double = 0
    var elevationGainMeters: Double = 0
    /// Furthest point reached along the trail's route, in meters.
    var routeProgressMeters: Double = 0
    /// Walked from the trail's far end, so progress is measured from there.
    var isReversed: Bool = false
    @Attribute(.externalStorage) var trackData: Data?
    var reachedWaypointIDs: [String] = []
    /// The walker's own words about the walk, written in the journal.
    var notes: String = ""
    var isCompleted: Bool = false
    var needsSync: Bool = true
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \WalkPhoto.walk)
    var photos: [WalkPhoto] = []

    init(trail: Trail, startedAt: Date = .now) {
        self.id = UUID()
        self.trailID = trail.id
        self.trailName = trail.name
        self.startedAt = startedAt
        self.updatedAt = startedAt
    }

    /// The recorded GPS track (encoded as JSON in `trackData`).
    var track: [TrackPoint] {
        get {
            guard let trackData else { return [] }
            return (try? JSONDecoder.moss.decode([TrackPoint].self, from: trackData)) ?? []
        }
        set {
            trackData = try? JSONEncoder.moss.encode(newValue)
        }
    }

    var sortedPhotos: [WalkPhoto] {
        photos.sorted { $0.takenAt < $1.takenAt }
    }

    /// Deletes the record and its photo files, and queues the same on the backend.
    func deleteWithPhotos(in context: ModelContext) {
        if isCompleted {
            PendingDeletions.add(.init(walkID: id, photoPaths: photos.compactMap(\.remotePath)))
        }
        for photo in photos { PhotoStore.delete(fileName: photo.fileName) }
        context.delete(self)
        try? context.save()
    }
}

@Model
final class WalkPhoto {
    @Attribute(.unique) var id: UUID
    /// JPEG file in `PhotoStore.directory`.
    var fileName: String
    /// The discovery this photo was taken at, if any.
    var waypointID: String?
    var takenAt: Date
    var latitude: Double?
    var longitude: Double?
    /// Path in the backend's storage bucket once uploaded.
    var remotePath: String?
    var needsUpload: Bool = true
    var walk: WalkRecord?

    init(fileName: String, waypointID: String?, takenAt: Date = .now, latitude: Double?, longitude: Double?) {
        self.id = UUID()
        self.fileName = fileName
        self.waypointID = waypointID
        self.takenAt = takenAt
        self.latitude = latitude
        self.longitude = longitude
    }
}
