import Foundation
import Testing
@testable import Moss

struct TrailBuilderTests {
    private let origin = Coordinate(lat: 37.9, lon: -122.57)

    private func line(from start: Double, to end: Double, east: Double = 0) -> [Coordinate] {
        let base = Geo.destination(from: origin, bearing: 90, meters: east)
        return stride(from: start, through: end, by: end > start ? 50 : -50).map { Geo.destination(from: base, bearing: 0, meters: $0) }
    }

    private func trails(_ pieces: [TrailPiece], _ places: [Place] = []) -> [Trail] {
        TrailBuilder.trails(from: pieces, places: places, near: origin, region: nil)
    }

    @Test func joinsPiecesInAnyOrderAndDirection() throws {
        let result = trails([
            TrailPiece(id: "b", name: "Ridge Trl", source: "NPS", points: line(from: 1500, to: 1000)),
            TrailPiece(id: "a", name: "Ridge Trl", source: "NPS", points: line(from: 0, to: 1000)),
            TrailPiece(id: "c", name: "Ridge Trl", source: "NPS", points: line(from: 1550, to: 2500)),
        ])
        let trail = try #require(result.first)
        #expect(result.count == 1)
        #expect(trail.name == "Ridge Trail")
        #expect(abs(trail.distanceMeters - 2500) < 5)
        #expect(!trail.isLoop)
    }

    @Test func sameStretchFromTwoAgenciesIsOneTrail() throws {
        let result = trails([
            TrailPiece(id: "a", name: "Ridge Trail", source: "NPS", points: line(from: 0, to: 1000)),
            TrailPiece(id: "b", name: "Ridge Trl", source: "State", points: line(from: 0, to: 1000, east: 8)),
            TrailPiece(id: "c", name: "Ridge Trl", source: "State", points: line(from: 1000, to: 2000)),
        ])
        #expect(result.count == 1)
        #expect(abs(try #require(result.first).distanceMeters - 2000) < 20)
    }

    @Test func ignoresShortAndUnnamedPieces() {
        #expect(trails([
            TrailPiece(id: "a", name: "Unknown", source: "", points: line(from: 0, to: 2000)),
            TrailPiece(id: "b", name: "to Stinson Beach", source: "", points: line(from: 0, to: 2000)),
            TrailPiece(id: "c", name: "Spur Trail", source: "", points: line(from: 0, to: 200)),
        ]).isEmpty)
    }

    @Test func placesBesideTheTrailBecomeDiscoveries() throws {
        let beside = Geo.destination(from: Geo.destination(from: origin, bearing: 0, meters: 500), bearing: 90, meters: 60)
        let far = Geo.destination(from: origin, bearing: 90, meters: 900)
        let trail = try #require(trails(
            [TrailPiece(id: "a", name: "Creek Trail", source: "", points: line(from: 0, to: 2000))],
            [
                Place(id: "1", name: "Silver Falls", kind: "Falls", coordinate: beside),
                Place(id: "2", name: "Far Peak", kind: "Summit", coordinate: far),
                Place(id: "3", name: "Dry Gulch", kind: "Valley", coordinate: beside),
            ]
        ).first)
        #expect(trail.orderedWaypoints.map(\.title) == ["Silver Falls", "Halfway point", "Trail end"])
    }

    @Test func startsAtTheLowerEnd() throws {
        let trail = try #require(trails([TrailPiece(id: "a", name: "Hill Trail", source: "", points: line(from: 0, to: 2000))]).first)
        let turned = TrailBuilder.apply(elevations: [300, 200, 100], to: trail)
        #expect(turned.route.first == trail.route.last)
        #expect(turned.elevationGainMeters == 200)
        #expect(turned.difficulty == .moderate)
        let end = try #require(turned.orderedWaypoints.last)
        #expect(end.title == "Trail end" && end.coordinate == turned.route.last)
    }
}

struct MapTileTests {
    @Test func findsKnownTile() {
        // Golden Gate Bridge, checked against the standard tile formula.
        let tile = MapTile(containing: Coordinate(lat: 37.8199, lon: -122.4783), z: 12)
        #expect(tile == MapTile(z: 12, x: 654, y: 1582))
    }

    @Test func ancestorPointsAtTheRightPart() {
        let (parent, x, y, size) = MapTile(z: 18, x: 4 * 100 + 3, y: 4 * 200 + 1).ancestor(2)
        #expect(parent == MapTile(z: 16, x: 100, y: 200))
        #expect(x == 0.75 && y == 0.25 && size == 0.25)
    }

    @Test func routeIsCoveredAtEveryZoom() {
        let start = Coordinate(lat: 37.9, lon: -122.57)
        let route = [start, Geo.destination(from: start, bearing: 45, meters: 5000)]
        let tiles = MapTile.covering(route, zooms: 11...16)
        let middle = Geo.destination(from: start, bearing: 45, meters: 2500)
        for z in 11...16 { #expect(tiles.contains(MapTile(containing: middle, z: z))) }
        #expect(tiles.count < 300)
    }
}
