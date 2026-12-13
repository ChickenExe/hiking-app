import Foundation

enum Difficulty: String, Codable, CaseIterable, Sendable {
    case easy, moderate, hard

    var label: String {
        switch self {
        case .easy: "Easy"
        case .moderate: "Moderate"
        case .hard: "Hard"
        }
    }

    /// Unknown values from the backend fall back to `.moderate` instead of failing
    /// the whole catalog download.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Difficulty(rawValue: raw.lowercased()) ?? .moderate
    }
}

/// A point of interest along a trail ("discovery"): reached by walking within range
/// of it, optionally captured with a photo.
struct Waypoint: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    /// Short call to action shown while walking, e.g. "Look for wood fern".
    var prompt: String
    /// Where to find it, e.g. "Along the shaded creek".
    var detail: String
    /// SF Symbol used when there is no image.
    var symbol: String
    /// Name of a bundled image asset, if any.
    var imageName: String?
    /// Remote image, cached on disk after the first download.
    var imageURL: String?
    var latitude: Double
    var longitude: Double
    var order: Int

    var coordinate: Coordinate { Coordinate(lat: latitude, lon: longitude) }
}

/// Trail content. Read-only on the device: it ships bundled with the app and is
/// refreshed from the backend when online (see `TrailStore`).
struct Trail: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var summary: String
    var region: String?
    var distanceMeters: Double
    var estimatedMinutes: Int
    /// Nil when there is no elevation data for the area.
    var elevationGainMeters: Double?
    var difficulty: Difficulty
    var imageName: String?
    var imageURL: String?
    var isFeatured: Bool
    var sortOrder: Int
    var route: [Coordinate]
    var waypoints: [Waypoint]
    var updatedAt: Date

    var orderedWaypoints: [Waypoint] { waypoints.sorted { $0.order < $1.order } }
    var start: Coordinate? { route.first }

    /// Ends where it starts; otherwise the distance is one way.
    var isLoop: Bool { TrailBuilder.isLoop(route) }

    /// "Steep Ravine Trail is 2.5 km one way…" for trails nobody has written about.
    @MainActor var displaySummary: String {
        guard summary.isEmpty else { return summary }
        let shape = isLoop ? "loop" : "one-way trail"
        let climb = elevationGainMeters.map { " with \(Format.elevation($0)) of climbing" } ?? ""
        return "A \(Format.distance(distanceMeters)) \(shape)\(climb)."
    }

    /// Whether the name, region or a discovery contains `search`. Empty matches all.
    func matches(_ search: String) -> Bool {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return true }
        return ([name, region ?? ""] + waypoints.map(\.title)).contains { $0.localizedStandardContains(term) }
    }

    /// "42 min · 2.8 km · Easy"
    @MainActor var metaLine: String {
        "\(Format.minutes(estimatedMinutes)) · \(Format.distance(distanceMeters)) · \(difficulty.label)"
    }

    /// "2.8 km · 42 min"
    @MainActor var shortMetaLine: String {
        "\(Format.distance(distanceMeters)) · \(Format.minutes(estimatedMinutes))"
    }
}

extension JSONDecoder {
    /// Decoder for bundled/cached content and Supabase responses. Postgres timestamps
    /// come with fractional seconds and offsets, which `.iso8601` rejects.
    static var moss: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            if let date = MossDateParser.parse(string) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unrecognised date: \(string)"))
        }
        return decoder
    }
}

extension JSONEncoder {
    static var moss: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

enum MossDateParser {
    static func parse(_ string: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: string) { return date }
        // Postgres can send microseconds, more digits than some OS versions accept.
        if let range = string.range(of: #"\.\d+"#, options: .regularExpression) {
            var trimmed = string
            trimmed.removeSubrange(range)
            return plain.date(from: trimmed)
        }
        return nil
    }
}
