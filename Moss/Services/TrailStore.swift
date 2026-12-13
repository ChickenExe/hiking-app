import CoreLocation
import Foundation
import Observation

/// The trail catalog. Offline-first: it loads the last catalog downloaded from the
/// backend, or the catalog bundled with the app on first launch, so trails are
/// always available without signal. `SyncEngine` refreshes it when online.
@MainActor
@Observable
final class TrailStore {
    enum Source { case bundled, cached }

    private(set) var trails: [Trail] = []
    private(set) var source: Source = .bundled

    private static var cacheURL: URL {
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "trail-catalog.json", directoryHint: .notDirectory)
    }

    init() {
        load()
    }

    var featured: Trail? {
        trails.first(where: \.isFeatured) ?? trails.first
    }

    func trail(id: String) -> Trail? {
        trails.first { $0.id == id }
    }

    /// Non-featured trails, closest trailhead first when a location is known.
    func nearby(from location: CLLocation?) -> [Trail] {
        let others = trails.filter { $0.id != featured?.id }
        guard let location else { return others }
        let here = Coordinate(lat: location.coordinate.latitude, lon: location.coordinate.longitude)
        return others.sorted { a, b in
            let da = a.start.map { Geo.distance(here, $0) } ?? .infinity
            let db = b.start.map { Geo.distance(here, $0) } ?? .infinity
            return da < db
        }
    }

    /// Replaces the catalog with the backend's and caches it for offline use. An empty
    /// response keeps what we have, so a misconfigured backend can't wipe the app.
    func applyRemote(_ remote: [Trail]) {
        guard !remote.isEmpty else { return }
        trails = remote.sorted { $0.sortOrder < $1.sortOrder }
        source = .cached
        if let data = try? JSONEncoder.moss.encode(trails) {
            try? data.write(to: Self.cacheURL, options: .atomic)
        }
    }

    private func load() {
        if let data = try? Data(contentsOf: Self.cacheURL),
           let cached = try? JSONDecoder.moss.decode([Trail].self, from: data),
           !cached.isEmpty {
            trails = cached
            source = .cached
            return
        }
        trails = Self.bundledTrails()
        source = .bundled
    }

    static func bundledTrails() -> [Trail] {
        guard let url = Bundle.main.url(forResource: "SeedTrails", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let trails = try? JSONDecoder.moss.decode([Trail].self, from: data) else {
            assertionFailure("SeedTrails.json is missing or invalid")
            return []
        }
        return trails.sorted { $0.sortOrder < $1.sortOrder }
    }
}
