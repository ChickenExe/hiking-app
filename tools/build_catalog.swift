// Builds Moss/Resources/SeedTrails.json, the trails that ship with the app, from
// the USGS National Map. Run it with tools/build_catalog.sh.
import Foundation

@main
struct BuildCatalog {
    static let center = Coordinate(lat: 37.905, lon: -122.590)
    static let region = "Mount Tamalpais"

    /// Trails to ship, in order, with a few words about each. The first is featured.
    static let picks: [(name: String, summary: String)] = [
        ("Steep Ravine Trail", "Follows a creek through a canyon of redwoods, with footbridges and a wooden ladder beside a small fall."),
        ("Fern Creek Trail", "Leaves the valley floor and follows Fern Creek up through the redwoods."),
        ("Verna Dunshee Trail", "A short circuit just below the East Peak, with views over the bay on every side."),
        ("Matt Davis Trail", "Crosses open grassland and wooded canyons on the slopes above Stinson Beach."),
        ("Canopy View Trail", "Climbs out of the redwoods to the ridge above Muir Woods."),
        ("Ben Johnson Trail", "A shaded climb through redwoods and Douglas firs on the west side of Muir Woods."),
        ("Bootjack Trail", "Follows Redwood Creek upstream, then climbs to the meadows higher on the mountain."),
        ("Dipsea Trail", "Most of the Dipsea Race route, over the hills between Stinson Beach and Mill Valley."),
        ("Coastal Trail", "Open hillside walking high above the Pacific."),
        ("Redwood Creek Trail", "Follows Redwood Creek down the valley towards Muir Beach."),
        ("Hillside Trail", "Runs along the slope above the main Muir Woods valley, looking down into the redwoods."),
    ]

    static func main() async throws {
        let box = TrailFinder.box(center: center, radius: 8000)
        let all = TrailBuilder.trails(
            from: try await TrailFinder.trailPieces(in: box), places: try await TrailFinder.places(in: box), near: center, region: region
        )
        print("\(all.count) trails in the area")
        var chosen: [Trail] = []
        for pick in picks {
            guard var trail = all.filter({ $0.name == pick.name }).max(by: { $0.distanceMeters < $1.distanceMeters }) else {
                print("  missing: \(pick.name)")
                continue
            }
            trail.summary = pick.summary
            trail.isFeatured = chosen.isEmpty
            trail.sortOrder = chosen.count
            trail.updatedAt = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 86_400).rounded(.down) * 86_400)
            chosen.append(trail)
        }
        let finished = try await TrailFinder.addingElevation(to: chosen)
        for trail in finished {
            print("  \(trail.name): \(Int(trail.distanceMeters)) m, \(Int(trail.elevationGainMeters ?? -1)) m up, \(trail.estimatedMinutes) min, \(trail.difficulty.rawValue), \(trail.isLoop ? "loop" : "one way"), \(trail.route.count) points: \(trail.orderedWaypoints.map(\.title).joined(separator: ", "))")
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(finished).write(to: URL(filePath: CommandLine.arguments[1]))
    }
}
