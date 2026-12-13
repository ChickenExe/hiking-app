import Foundation

/// Walks deleted on the device that still have to be deleted from the backend.
/// Kept on disk so a walk deleted without signal doesn't survive on the server.
enum PendingDeletions {
    struct Entry: Codable, Equatable, Sendable {
        let walkID: UUID
        let photoPaths: [String]
    }

    private static let key = "sync.pendingDeletions"

    static var all: [Entry] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    static func add(_ entry: Entry) { store(all + [entry]) }

    static func remove(_ walkID: UUID) { store(all.filter { $0.walkID != walkID }) }

    private static func store(_ entries: [Entry]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: key)
    }
}
