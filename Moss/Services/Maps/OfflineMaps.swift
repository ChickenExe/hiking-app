import Foundation
import Network
import Observation

/// Maps downloaded for use without signal, one per trail.
@MainActor
@Observable
final class OfflineMaps {
    struct Download: Codable, Identifiable, Equatable, Sendable {
        /// The trail's id.
        let id: String
        let name: String
        let bytes: Int
        let tiles: Set<MapTile>
    }

    enum DownloadError: LocalizedError {
        case notCovered, failed

        var errorDescription: String? {
            switch self {
            case .notCovered: "Offline maps cover the United States only."
            case .failed: "The map couldn't be downloaded. Check your connection and try again."
            }
        }
    }

    private(set) var downloads: [Download] = []
    /// Fraction done, by trail id, while downloading.
    private(set) var progress: [String: Double] = [:]
    private(set) var isOnline = true

    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var tasks: [String: Task<Void, Error>] = [:]

    private static let zooms = 11...TileSource.maxZoom
    private static var manifestURL: URL { TileSource.directory.appending(path: "downloads.json") }

    init() {
        if let data = try? Data(contentsOf: Self.manifestURL) {
            downloads = (try? JSONDecoder().decode([Download].self, from: data)) ?? []
        }
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "moss.maps.network"))
    }

    var totalBytes: Int { downloads.reduce(0) { $0 + $1.bytes } }

    func isDownloaded(_ trailID: String) -> Bool { downloads.contains { $0.id == trailID } }

    /// Downloads the topographic and satellite maps along a trail.
    func download(_ trail: Trail) async throws {
        guard tasks[trail.id] == nil, !isDownloaded(trail.id) else { return }
        let task = Task { try await fetch(trail) }
        tasks[trail.id] = task
        progress[trail.id] = 0
        defer {
            tasks[trail.id] = nil
            progress[trail.id] = nil
        }
        do {
            try await task.value
        } catch {
            removeUnusedTiles(MapTile.covering(trail.route, zooms: Self.zooms))
            throw error
        }
    }

    func cancel(_ trailID: String) { tasks[trailID]?.cancel() }

    func remove(_ trailID: String) {
        guard let download = downloads.first(where: { $0.id == trailID }) else { return }
        downloads.removeAll { $0.id == trailID }
        saveManifest()
        removeUnusedTiles(download.tiles)
    }

    private func fetch(_ trail: Trail) async throws {
        let tiles = MapTile.covering(trail.route, zooms: Self.zooms)
        let jobs = TileSource.allCases.flatMap { source in tiles.map { (source, $0) } }
        var bytes = 0
        var done = 0
        try await withThrowingTaskGroup(of: Int.self) { group in
            var waiting = jobs.makeIterator()
            // A few at a time, to be polite to a public service.
            for _ in 0..<6 {
                guard let (source, tile) = waiting.next() else { break }
                group.addTask { try await Self.store(source, tile) }
            }
            while let size = try await group.next() {
                bytes += size
                done += 1
                progress[trail.id] = Double(done) / Double(jobs.count)
                if let (source, tile) = waiting.next() {
                    group.addTask { try await Self.store(source, tile) }
                }
            }
        }
        try Task.checkCancellation()
        downloads.append(Download(id: trail.id, name: trail.name, bytes: bytes, tiles: tiles))
        saveManifest()
    }

    /// Fetches one tile to disk, unless another trail already has it, and returns its size.
    nonisolated private static func store(_ source: TileSource, _ tile: MapTile) async throws -> Int {
        let file = source.file(tile)
        if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize { return size }
        var attempt = 0
        while true {
            try Task.checkCancellation()
            do {
                let (data, response) = try await URLSession.shared.data(for: URLRequest(url: source.url(tile), timeoutInterval: 20))
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 404 { throw DownloadError.notCovered }
                guard status == 200 else { throw DownloadError.failed }
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file, options: .atomic)
                return data.count
            } catch DownloadError.notCovered {
                throw DownloadError.notCovered
            } catch {
                attempt += 1
                try Task.checkCancellation()
                if attempt == 3 { throw DownloadError.failed }
                try await Task.sleep(for: .seconds(attempt))
            }
        }
    }

    private func saveManifest() {
        try? FileManager.default.createDirectory(at: TileSource.directory, withIntermediateDirectories: true)
        // Can be downloaded again, so it doesn't belong in backups.
        var directory = TileSource.directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
        try? JSONEncoder().encode(downloads).write(to: Self.manifestURL, options: .atomic)
    }

    /// Deletes those of `tiles` that no finished or running download needs.
    private func removeUnusedTiles(_ tiles: Set<MapTile>) {
        guard tasks.count <= 1 else { return }
        let unused = tiles.subtracting(downloads.reduce(into: Set<MapTile>()) { $0.formUnion($1.tiles) })
        Task.detached(priority: .utility) {
            for tile in unused {
                for source in TileSource.allCases { try? FileManager.default.removeItem(at: source.file(tile)) }
            }
        }
    }
}
