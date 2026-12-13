import Foundation
import Network
import Observation
import SwiftData

/// Offline-first sync. The device is the source of truth for the user's walks;
/// this pushes completed walks and photos to Supabase whenever there is signal and
/// refreshes the trail catalog. Runs on launch, on foreground, after each walk, and
/// when connectivity comes back. Every step can fail and retry later.
@MainActor
@Observable
final class SyncEngine {
    enum State: Equatable {
        case localOnly
        case idle
        case syncing
        case offline
        case failed(String)
    }

    private(set) var state: State
    private(set) var lastSyncedAt: Date?
    private(set) var isOnline = true

    @ObservationIgnored private let client: SupabaseClient?
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let trails: TrailStore
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var started = false

    private static let photoBucket = "walk-photos"
    private static let lastSyncKey = "sync.lastSyncedAt"

    init(config: SupabaseConfig?, container: ModelContainer, trails: TrailStore) {
        self.client = config.map { SupabaseClient(config: $0) }
        self.container = container
        self.trails = trails
        self.state = config == nil ? .localOnly : .idle
        self.lastSyncedAt = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date
    }

    var isConfigured: Bool { client != nil }

    var statusDescription: String {
        switch state {
        case .localOnly: "On this device only"
        case .idle: "Up to date"
        case .syncing: "Syncing…"
        case .offline: "Offline, will sync later"
        case .failed(let message): "Sync failed: \(message)"
        }
    }

    /// Starts watching connectivity; syncs as soon as signal returns.
    func start() {
        guard !started, client != nil else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let cameBack = online && !self.isOnline
                self.isOnline = online
                if !online, self.state != .syncing {
                    self.state = .offline
                }
                if cameBack {
                    await self.syncNow()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "moss.sync.network"))
    }

    func syncNow() async {
        guard let client else { return }
        guard isOnline else {
            state = .offline
            return
        }
        guard state != .syncing else { return }
        state = .syncing

        var failure: String?
        do {
            try await pullTrails(client)
        } catch {
            failure = error.localizedDescription
        }
        do {
            try await pushWalks(client)
            try await pushPhotos(client)
            try await pushDeletions(client)
        } catch {
            failure = error.localizedDescription
        }

        if let failure {
            state = isOnline ? .failed(failure) : .offline
        } else {
            state = .idle
            lastSyncedAt = .now
            UserDefaults.standard.set(lastSyncedAt, forKey: Self.lastSyncKey)
        }
    }

    // MARK: Steps

    private func pullTrails(_ client: SupabaseClient) async throws {
        let rows: [RemoteTrail] = try await client.select("trails", query: [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "sort_order.asc"),
        ])
        trails.applyRemote(rows.map(\.trail))
    }

    private func pushWalks(_ client: SupabaseClient) async throws {
        let context = container.mainContext
        let pending = try context.fetch(FetchDescriptor<WalkRecord>(
            predicate: #Predicate { $0.needsSync == true && $0.isCompleted == true }
        ))
        guard !pending.isEmpty else { return }

        let rows = pending.map { walk in
            RemoteWalk(
                id: walk.id,
                trailID: walk.trailID,
                trailName: walk.trailName,
                startedAt: walk.startedAt,
                endedAt: walk.endedAt,
                distanceMeters: walk.distanceMeters,
                durationSeconds: walk.durationSeconds,
                elevationGainMeters: walk.elevationGainMeters,
                reachedWaypointIDs: walk.reachedWaypointIDs,
                track: walk.track,
                notes: walk.notes,
                isCompleted: walk.isCompleted,
                updatedAt: walk.updatedAt
            )
        }
        try await client.upsert("walks", rows: rows)
        // A walk can be deleted or edited while the upload is in flight.
        for (walk, row) in zip(pending, rows) where walk.modelContext != nil && walk.updatedAt == row.updatedAt {
            walk.needsSync = false
        }
        try context.save()
    }

    private func pushPhotos(_ client: SupabaseClient) async throws {
        let context = container.mainContext
        let pending = try context.fetch(FetchDescriptor<WalkPhoto>(
            predicate: #Predicate { $0.needsUpload == true }
        ))
        guard !pending.isEmpty else { return }
        let userID = try await client.validSession().userID

        for photo in pending {
            // The walk row must exist first (foreign key).
            guard photo.modelContext != nil, let walk = photo.walk, walk.isCompleted, !walk.needsSync else { continue }
            guard let data = try? Data(contentsOf: PhotoStore.url(for: photo.fileName)) else {
                photo.needsUpload = false // File is gone; nothing to upload.
                continue
            }
            let path = "\(userID)/\(walk.id.uuidString.lowercased())/\(photo.id.uuidString.lowercased()).jpg"
            let row = RemoteWalkPhoto(
                id: photo.id,
                walkID: walk.id,
                waypointID: photo.waypointID,
                storagePath: path,
                takenAt: photo.takenAt,
                latitude: photo.latitude,
                longitude: photo.longitude
            )
            try await client.upload(bucket: Self.photoBucket, path: path, data: data, contentType: "image/jpeg")
            try await client.upsert("walk_photos", rows: [row])
            guard photo.modelContext != nil else {
                // Deleted during the upload, after its path could be queued.
                try await client.removeFiles(bucket: Self.photoBucket, paths: [path])
                continue
            }
            photo.remotePath = path
            photo.needsUpload = false
            try context.save()
        }
    }

    private func pushDeletions(_ client: SupabaseClient) async throws {
        for entry in PendingDeletions.all {
            try await client.removeFiles(bucket: Self.photoBucket, paths: entry.photoPaths)
            // Photo rows go with the walk (on delete cascade).
            try await client.delete("walks", id: entry.walkID)
            PendingDeletions.remove(entry.walkID)
        }
    }
}
