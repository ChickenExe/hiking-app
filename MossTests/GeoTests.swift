import Foundation
import Testing
@testable import Moss

struct GeoTests {
    private let origin = Coordinate(lat: 37.9, lon: -122.57)

    @Test func destinationAndDistanceAgree() {
        let there = Geo.destination(from: origin, bearing: 63, meters: 500)
        #expect(abs(Geo.distance(origin, there) - 500) < 0.5)
        #expect(abs(Geo.bearing(origin, there) - 63) < 0.1)
    }

    @Test func projectsOntoRoute() throws {
        let route = RouteGeometry(points: [origin, Geo.destination(from: origin, bearing: 0, meters: 1000)])
        let beside = Geo.destination(from: Geo.destination(from: origin, bearing: 0, meters: 400), bearing: 90, meters: 30)
        let projection = try #require(route.project(beside))
        #expect(abs(projection.progress - 400) < 2)
        #expect(abs(projection.distanceFromRoute - 30) < 1)
    }

    @Test func loopKeepsFinishApartFromStart() throws {
        let a = Geo.destination(from: origin, bearing: 0, meters: 600)
        let b = Geo.destination(from: a, bearing: 90, meters: 600)
        let loop = RouteGeometry(points: [origin, a, b, origin])
        #expect(try #require(loop.project(origin, near: 0)).progress < 1)
        #expect(try #require(loop.project(origin, near: loop.length - 50)).progress > loop.length - 1)
    }
}

struct TrackAccumulatorTests {
    private let origin = Coordinate(lat: 37.9, lon: -122.57)
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func point(_ meters: Double, _ seconds: Double, alt: Double? = nil, acc: Double = 5) -> TrackPoint {
        let c = Geo.destination(from: origin, bearing: 0, meters: meters)
        return TrackPoint(lat: c.lat, lon: c.lon, alt: alt, t: start.addingTimeInterval(seconds), acc: acc)
    }

    @Test func sumsDistanceAndIgnoresNoise() {
        var track = TrackAccumulator()
        track.add(point(0, 0))
        let jitter = track.add(point(2, 5))
        #expect(!jitter)
        let inaccurate = track.add(point(20, 10, acc: 80))
        #expect(!inaccurate)
        let jump = track.add(point(900, 12))
        #expect(!jump)
        let step = track.add(point(14, 14))
        #expect(step)
        #expect(abs(track.distance - 14) < 0.1)
    }

    @Test func gapsAddNoDistance() {
        var track = TrackAccumulator()
        track.add(point(0, 0))
        track.breakSegment()
        track.add(point(500, 600))
        #expect(track.distance == 0)
    }

    @Test func smallAltitudeChangesDoNotCount() {
        var track = TrackAccumulator()
        for (i, alt) in [100.0, 101, 99, 110, 109, 120].enumerated() {
            track.add(point(Double(i) * 10, Double(i) * 10, alt: alt))
        }
        #expect(track.elevationGain == 20)
    }
}
