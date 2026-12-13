import Foundation

/// A plain latitude/longitude pair. Kept free of CoreLocation so route maths can be
/// unit-tested anywhere and stored as JSON (`{"lat": .., "lon": ..}`).
struct Coordinate: Codable, Hashable, Sendable {
    var lat: Double
    var lon: Double
}

enum Geo {
    static let earthRadius = 6_371_000.0

    /// Great-circle distance in meters.
    static func distance(_ a: Coordinate, _ b: Coordinate) -> Double {
        let lat1 = a.lat * .pi / 180, lat2 = b.lat * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.lon - a.lon) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// Initial bearing from `a` to `b`, degrees clockwise from north (0..<360).
    static func bearing(_ a: Coordinate, _ b: Coordinate) -> Double {
        let lat1 = a.lat * .pi / 180, lat2 = b.lat * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let deg = atan2(y, x) * 180 / .pi
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    /// The point `meters` away from `origin` along `bearing` degrees.
    static func destination(from origin: Coordinate, bearing: Double, meters: Double) -> Coordinate {
        let b = bearing * .pi / 180
        let d = meters / earthRadius
        let lat1 = origin.lat * .pi / 180, lon1 = origin.lon * .pi / 180
        let lat2 = asin(sin(lat1) * cos(d) + cos(lat1) * sin(d) * cos(b))
        let lon2 = lon1 + atan2(sin(b) * sin(d) * cos(lat1), cos(d) - sin(lat1) * sin(lat2))
        return Coordinate(lat: lat2 * 180 / .pi, lon: lon2 * 180 / .pi)
    }
}

/// Where a location sits relative to a route.
struct RouteProjection: Equatable, Sendable {
    /// Meters along the route from its start to the closest point.
    var progress: Double
    /// Meters between the location and the closest point on the route.
    var distanceFromRoute: Double
}

/// Pre-computed geometry for a trail polyline: cumulative distances, projection of a
/// position onto the route (for progress / remaining distance / off-route detection)
/// and interpolation along it (for the walk simulator).
struct RouteGeometry: Sendable {
    let points: [Coordinate]
    /// `cumulative[i]` is the distance along the route at `points[i]`.
    let cumulative: [Double]

    var length: Double { cumulative.last ?? 0 }

    init(points: [Coordinate]) {
        self.points = points
        var acc: [Double] = []
        acc.reserveCapacity(points.count)
        var total = 0.0
        for (i, p) in points.enumerated() {
            if i > 0 { total += Geo.distance(points[i - 1], p) }
            acc.append(total)
        }
        cumulative = acc
    }

    /// Projects `location` onto the route.
    ///
    /// Loops start and end in the same place, so a plain nearest-segment search would
    /// make progress jump between 0 and the full length. When `hint` (the last known
    /// progress) is given, segments near it are preferred; the whole route is searched
    /// only when nothing near the hint is within `rejoinTolerance` meters.
    func project(_ location: Coordinate, near hint: Double? = nil, rejoinTolerance: Double = 60) -> RouteProjection? {
        guard points.count >= 2 else {
            return points.first.map { RouteProjection(progress: 0, distanceFromRoute: Geo.distance($0, location)) }
        }
        if let hint {
            let lower = hint - 150, upper = hint + 400
            if let local = bestProjection(location, segments: { cumulative[$0 + 1] >= lower && cumulative[$0] <= upper }),
               local.distanceFromRoute <= rejoinTolerance {
                return local
            }
        }
        return bestProjection(location, segments: { _ in true })
    }

    private func bestProjection(_ location: Coordinate, segments include: (Int) -> Bool) -> RouteProjection? {
        // Local equirectangular frame centred on the location: accurate to well under a
        // meter over the few-hundred-meter distances that matter here.
        let metersPerDegLat = Geo.earthRadius * .pi / 180
        let metersPerDegLon = metersPerDegLat * cos(location.lat * .pi / 180)
        func local(_ c: Coordinate) -> (x: Double, y: Double) {
            ((c.lon - location.lon) * metersPerDegLon, (c.lat - location.lat) * metersPerDegLat)
        }

        var best: RouteProjection?
        for i in 0..<(points.count - 1) where include(i) {
            let a = local(points[i]), b = local(points[i + 1])
            let dx = b.x - a.x, dy = b.y - a.y
            let len2 = dx * dx + dy * dy
            var t = len2 > 0 ? -(a.x * dx + a.y * dy) / len2 : 0
            t = min(1, max(0, t))
            let px = a.x + t * dx, py = a.y + t * dy
            let dist = (px * px + py * py).squareRoot()
            if best == nil || dist < best!.distanceFromRoute {
                let segLength = cumulative[i + 1] - cumulative[i]
                best = RouteProjection(progress: cumulative[i] + t * segLength, distanceFromRoute: dist)
            }
        }
        return best
    }

    /// The point `progress` meters along the route (clamped to its ends).
    func coordinate(at progress: Double) -> Coordinate {
        guard let first = points.first else { return Coordinate(lat: 0, lon: 0) }
        guard points.count >= 2, progress > 0 else { return first }
        if progress >= length { return points[points.count - 1] }
        let i = segmentIndex(at: progress)
        let segLength = cumulative[i + 1] - cumulative[i]
        let t = segLength > 0 ? (progress - cumulative[i]) / segLength : 0
        let a = points[i], b = points[i + 1]
        return Coordinate(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t)
    }

    /// Direction of travel at `progress` meters along the route.
    func bearing(at progress: Double) -> Double {
        guard points.count >= 2 else { return 0 }
        let i = segmentIndex(at: min(max(progress, 0), length))
        return Geo.bearing(points[i], points[i + 1])
    }

    /// Index of the segment containing `progress` (binary search over `cumulative`).
    private func segmentIndex(at progress: Double) -> Int {
        var lo = 0, hi = points.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] <= progress { lo = mid } else { hi = mid }
        }
        return min(lo, points.count - 2)
    }
}
