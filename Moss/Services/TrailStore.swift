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

    /// Every trail the app knows: the catalog, trails you've kept, and the latest search.
    private(set) var trails: [Trail] = []
    /// Results of the latest search for trails in an area.
    private(set) var found: [Trail] = []
    private(set) var source: Source = .bundled

    private var catalog: [Trail] = []
    /// Found trails that were saved or walked, so they outlive the next search.
    private var kept: [Trail] = []

    private static func file(_ name: String) -> URL {
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: name, directoryHint: .notDirectory)
    }

    private static var cacheURL: URL { file("trail-catalog.json") }
    private static var foundURL: URL { file("found-trails.json") }
    private static var keptURL: URL { file("kept-trails.json") }

    init() {
        load()
    }

    /// The catalog's featured trail, or the closest one when that's too far to walk today.
    func featured(near location: CLLocation?) -> Trail? {
        let pick = catalog.first(where: \.isFeatured) ?? trails.first
        guard let location, let pick, let start = pick.start else { return pick }
        let here = Coordinate(lat: location.coordinate.latitude, lon: location.coordinate.longitude)
        guard Geo.distance(here, start) > 80_000 else { return pick }
        return nearest(to: location).first ?? pick
    }

    /// Replaces the last search's results.
    func setFound(_ trails: [Trail]) {
        found = trails
        Self.write(found, to: Self.foundURL)
        rebuild()
    }

    /// Holds on to a found trail once it's saved or walked.
    func keep(_ trail: Trail) {
        guard !catalog.contains(where: { $0.id == trail.id }), !kept.contains(where: { $0.id == trail.id }) else { return }
        kept.append(trail)
        Self.write(kept, to: Self.keptURL)
        rebuild()
    }

    private func rebuild() {
        var seen = Set<String>()
        trails = (catalog + kept + found).filter { seen.insert($0.id).inserted }
    }

    private static func write(_ trails: [Trail], to url: URL) {
        guard let data = try? JSONEncoder.moss.encode(trails) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func read(_ url: URL) -> [Trail] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder.moss.decode([Trail].self, from: data)) ?? []
    }

    func trail(id: String) -> Trail? {
        trails.first { $0.id == id }
    }

    /// Non-featured trails, closest trailhead first when a location is known.
    func nearby(from location: CLLocation?) -> [Trail] {
        let featuredID = featured(near: location)?.id
        return nearest(to: location).filter { $0.id != featuredID }
    }

    /// Every trail, closest trailhead first when a location is known.
    func nearest(to location: CLLocation?) -> [Trail] {
        guard let location else { return trails }
        let here = Coordinate(lat: location.coordinate.latitude, lon: location.coordinate.longitude)
        return trails.sorted { a, b in
            let da = a.start.map { Geo.distance(here, $0) } ?? .infinity
            let db = b.start.map { Geo.distance(here, $0) } ?? .infinity
            return da < db
        }
    }

    /// Replaces the catalog with the backend's and caches it for offline use. An empty
    /// response keeps what we have, so a misconfigured backend can't wipe the app.
    func applyRemote(_ remote: [Trail]) {
        guard !remote.isEmpty else { return }
        catalog = remote.sorted { $0.sortOrder < $1.sortOrder }
        source = .cached
        Self.write(catalog, to: Self.cacheURL)
        rebuild()
    }

    private func load() {
        let cached = Self.read(Self.cacheURL)
        catalog = cached.isEmpty ? Self.bundledTrails() : cached
        source = cached.isEmpty ? .bundled : .cached
        kept = Self.read(Self.keptURL)
        found = Self.read(Self.foundURL)
        rebuild()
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
