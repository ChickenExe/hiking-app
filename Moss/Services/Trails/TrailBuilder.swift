import Foundation

/// One mapped piece of a trail, as published by the agency that looks after it.
struct TrailPiece: Sendable {
    let id: String
    let name: String
    /// Who mapped it. Agencies overlap, so pieces only join up within one source.
    let source: String
    let points: [Coordinate]
}

/// A named natural feature worth stopping for.
struct Place: Sendable {
    let id: String
    let name: String
    /// USGS feature class, e.g. "Falls".
    let kind: String
    let coordinate: Coordinate

    /// Symbol and how interesting it is (lower is better), or nil for kinds that aren't a
    /// spot you can stop at, such as valleys.
    var style: (symbol: String, rank: Int)? {
        switch kind {
        case "Falls": ("drop.fill", 0)
        case "Arch", "Pillar": ("mountain.2.fill", 0)
        case "Summit": ("mountain.2.fill", 1)
        case "Cliff", "Gap", "Rapids": ("mountain.2.fill", 2)
        case "Beach", "Lake": ("water.waves", 2)
        case "Woods": ("tree.fill", 2)
        case "Spring": ("drop.fill", 3)
        case "Flat": ("sun.max.fill", 4)
        default: nil
        }
    }

    /// "Waterfall" rather than the dataset's "Falls".
    var label: String {
        switch kind {
        case "Falls": "Waterfall"
        case "Pillar": "Rock formation"
        case "Flat": "Meadow or flat"
        default: kind
        }
    }
}

/// Turns mapped trail pieces and named places into trails. Pure, so the app and
/// `tools/build_catalog.sh` share it.
enum TrailBuilder {
    /// Path ends closer than this (meters) are the same trail crossing a road or clearing.
    static let joinTolerance = 80.0
    /// Places within this distance (meters) of a trail are discoveries on it.
    static let discoveryRange = 80.0
    static let maxDiscoveries = 8

    static func trails(
        from pieces: [TrailPiece],
        places: [Place],
        near center: Coordinate,
        region: String?,
        lengths: ClosedRange<Double> = 700...30_000
    ) -> [Trail] {
        var segments: [String: [String: [Segment]]] = [:]
        for piece in pieces where piece.points.count > 1 {
            guard let name = displayName(piece.name) else { continue }
            segments[name, default: [:]][piece.source, default: []]
                .append(Segment(id: piece.id, points: piece.points, length: length(piece.points)))
        }
        let stops = places.filter { $0.style != nil }

        return segments
            .flatMap { name, bySource in
                // Within each agency first, then across them where one takes over from another.
                nearbyLongest(lines(from: withoutCopies(bySource.values.flatMap(lines(from:)))))
                    .filter { lengths.contains($0.length) }
                    .map { makeTrail(name: name, line: $0, places: stops, center: center, region: region) }
            }
            .map { (trail: $0, distance: distance(from: center, to: $0)) }
            .sorted { ($0.distance, $0.trail.id) < ($1.distance, $1.trail.id) }
            .map(\.trail)
    }

    /// Spells out the dataset's abbreviations: "Bootjack Trl" becomes "Bootjack Trail".
    /// Nil when the name isn't a real one.
    static func displayName(_ raw: String) -> String? {
        let words = raw.replacingOccurrences(of: "_", with: "-").split(whereSeparator: \.isWhitespace).map { word in
            switch word.lowercased() {
            case "trl", "trl.", "tr", "tr.": "Trail"
            case "rd", "rd.": "Road"
            case "mtn", "mtn.": "Mountain"
            case "cyn", "cyn.": "Canyon"
            case "ck", "crk", "crk.": "Creek"
            default: String(word)
            }
        }
        let name = words.joined(separator: " ")
        guard let first = name.first, first.isUppercase || first.isNumber, name.count > 2,
              !["unknown", "unnamed", "none", "n/a", "trail"].contains(name.lowercased()) else { return nil }
        // Some agencies publish everything in capitals.
        return name == name.uppercased() && name.contains(" ") ? name.capitalized : name
    }

    /// Distance from `point` to the closest part of the trail.
    static func distance(from point: Coordinate, to trail: Trail) -> Double {
        RouteGeometry(points: trail.route).project(point)?.distanceFromRoute ?? .infinity
    }

    // MARK: Joining paths

    struct Segment {
        var id: String
        var points: [Coordinate]
        var length: Double
    }

    /// Joins pieces end to end, longest first.
    static func lines(from pieces: [Segment]) -> [Segment] {
        var remaining = longestFirst(pieces)
        var result: [Segment] = []
        while !remaining.isEmpty {
            var line = remaining.removeFirst()
            while !isLoop(line.points), let (index, joined) = bestExtension(of: line, with: remaining) {
                line = joined
                remaining.remove(at: index)
            }
            line.length = length(line.points)
            result.append(line)
        }
        return result
    }

    /// Drops second copies of a stretch that two agencies have both mapped.
    static func withoutCopies(_ lines: [Segment]) -> [Segment] {
        longestFirst(lines).reduce(into: []) { kept, line in
            let samples = samples(along: line.points, count: 20)
            let isCopy = kept.contains { existing in
                let geometry = RouteGeometry(points: existing.points)
                let covered = samples.filter { (geometry.project($0)?.distanceFromRoute ?? .infinity) < 60 }
                return covered.count > samples.count / 2
            }
            if !isCopy { kept.append(line) }
        }
    }

    /// Drops side branches, keeping the longest line. Trails far apart that only share a
    /// name are all kept.
    static func nearbyLongest(_ lines: [Segment]) -> [Segment] {
        longestFirst(lines).reduce(into: []) { kept, line in
            let middle = line.points[line.points.count / 2]
            let isBranch = kept.contains { existing in
                (RouteGeometry(points: existing.points).project(middle)?.distanceFromRoute ?? .infinity) < 1500
            }
            if !isBranch { kept.append(line) }
        }
    }

    private static func longestFirst(_ lines: [Segment]) -> [Segment] {
        lines.sorted { $0.length == $1.length ? $0.id < $1.id : $0.length > $1.length }
    }

    /// The piece whose end is closest to either end of `line`, joined on; longer pieces
    /// win ties, so forks follow the main trail.
    private static func bestExtension(of line: Segment, with pieces: [Segment]) -> (Int, Segment)? {
        guard let first = line.points.first, let last = line.points.last else { return nil }
        var best: (index: Int, gap: Double, length: Double, points: [Coordinate])?
        for (index, piece) in pieces.enumerated() {
            guard let start = piece.points.first, let end = piece.points.last else { continue }
            let options: [(Double, () -> [Coordinate])] = [
                (Geo.distance(last, start), { line.points + piece.points }),
                (Geo.distance(last, end), { line.points + piece.points.reversed() }),
                (Geo.distance(first, end), { piece.points + line.points }),
                (Geo.distance(first, start), { piece.points.reversed() + line.points }),
            ]
            for (gap, join) in options where gap <= joinTolerance {
                let isCloser = best.map { gap < $0.gap - 1 || (abs(gap - $0.gap) <= 1 && piece.length > $0.length) } ?? true
                if isCloser { best = (index, gap, piece.length, join()) }
            }
        }
        guard let best else { return nil }
        let piece = pieces[best.index]
        return (best.index, Segment(
            id: min(line.id, piece.id),
            points: best.points.reduce(into: []) { if $0.last != $1 { $0.append($1) } },
            length: line.length + piece.length
        ))
    }

    static func isLoop(_ points: [Coordinate]) -> Bool {
        guard points.count > 3, let first = points.first, let last = points.last else { return false }
        return Geo.distance(first, last) <= joinTolerance && length(points) > 300
    }

    static func length(_ points: [Coordinate]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + Geo.distance($1.0, $1.1) }
    }

    // MARK: Making a trail

    private static func makeTrail(name: String, line: Segment, places: [Place], center: Coordinate, region: String?) -> Trail {
        var route = line.points
        if isLoop(route), let first = route.first, route.last != first {
            route.append(first)
        } else if let first = route.first, let last = route.last, Geo.distance(center, last) < Geo.distance(center, first) {
            route.reverse()
        }
        route = thinned(route).map { Coordinate(lat: ($0.lat * 1e6).rounded() / 1e6, lon: ($0.lon * 1e6).rounded() / 1e6) }
        let id = "usgs-\(line.id)"
        let geometry = RouteGeometry(points: route)
        let meters = geometry.length.rounded()
        return Trail(
            id: id,
            name: name,
            summary: "",
            region: region,
            distanceMeters: meters,
            estimatedMinutes: minutes(meters: meters, gain: nil),
            elevationGainMeters: nil,
            difficulty: difficulty(meters: meters, gain: nil),
            imageName: "trail-\(id)",
            imageURL: nil,
            isFeatured: false,
            sortOrder: 0,
            route: route,
            waypoints: discoveries(along: geometry, trailID: id, places: places),
            updatedAt: Date(timeIntervalSince1970: 0)
        )
    }

    /// Named places beside the route. On a trail with few, its halfway point and end fill in.
    private static func discoveries(along geometry: RouteGeometry, trailID: String, places: [Place]) -> [Waypoint] {
        struct Stop {
            var progress: Double
            var id: String
            var title: String
            var prompt: String
            var detail: String
            var symbol: String
        }

        let candidates = places.compactMap { place -> (place: Place, rank: Int, symbol: String, progress: Double)? in
            guard let style = place.style, let projection = geometry.project(place.coordinate),
                  projection.distanceFromRoute <= discoveryRange else { return nil }
            return (place, style.rank, style.symbol, projection.progress)
        }
        var stops: [Stop] = []
        for item in candidates.sorted(by: { ($0.rank, $0.progress) < ($1.rank, $1.progress) }) where stops.count < maxDiscoveries {
            guard !stops.contains(where: { abs($0.progress - item.progress) < 80 }) else { continue }
            stops.append(Stop(progress: item.progress, id: "\(trailID)-\(item.place.id)", title: item.place.name,
                              prompt: "Look for \(item.place.name)", detail: item.place.label, symbol: item.symbol))
        }

        if stops.count < 3 {
            func fill(_ progress: Double, _ stop: Stop) {
                if !stops.contains(where: { abs($0.progress - progress) < 80 }) { stops.append(stop) }
            }
            let half = geometry.length / 2
            fill(half, Stop(progress: half, id: "\(trailID)-half", title: "Halfway point", prompt: "Pause at the halfway point",
                            detail: "Along the trail", symbol: "circle.lefthalf.filled"))
            if !isLoop(geometry.points) {
                fill(geometry.length, Stop(progress: geometry.length, id: "\(trailID)-end", title: "Trail end", prompt: "Reach the end of the trail",
                                           detail: "Along the trail", symbol: "flag.checkered"))
            }
        }
        return stops.sorted { $0.progress < $1.progress }.enumerated().map { order, stop in
            // On the trail itself, so walking past is enough to reach it.
            let spot = geometry.coordinate(at: stop.progress)
            return Waypoint(id: stop.id, title: stop.title, prompt: stop.prompt, detail: stop.detail, symbol: stop.symbol,
                            imageName: nil, imageURL: nil, latitude: spot.lat, longitude: spot.lon, order: order)
        }
    }

    /// Drops points closer than 5 m to the one before; some agencies record every step.
    private static func thinned(_ points: [Coordinate]) -> [Coordinate] {
        guard let last = points.last else { return points }
        var result = points.dropLast().reduce(into: [Coordinate]()) { kept, point in
            if kept.last.map({ Geo.distance($0, point) >= 5 }) ?? true { kept.append(point) }
        }
        result.append(last)
        return result
    }

    // MARK: Elevation, time and difficulty

    /// `count` evenly spaced points along a route, for looking up elevations.
    static func samples(along route: [Coordinate], count: Int) -> [Coordinate] {
        let geometry = RouteGeometry(points: route)
        return (0..<count).map { geometry.coordinate(at: geometry.length * Double($0) / Double(max(count - 1, 1))) }
    }

    /// Total climb in meters, ignoring ups and downs smaller than 3 m.
    static func climb(_ elevations: [Double]) -> Double {
        guard var anchor = elevations.first else { return 0 }
        var gain = 0.0
        for value in elevations {
            if value - anchor >= 3 { gain += value - anchor; anchor = value }
            if anchor - value >= 3 { anchor = value }
        }
        return gain.rounded()
    }

    /// Naismith's rule: 5 km/h, plus a minute for every 10 m climbed.
    static func minutes(meters: Double, gain: Double?) -> Int {
        max(1, Int((meters / 5000 * 60 + (gain ?? 0) / 10).rounded()))
    }

    /// The same trail walked from the other end.
    static func reversed(_ trail: Trail) -> Trail {
        var trail = trail
        trail.route.reverse()
        trail.waypoints = trail.orderedWaypoints.reversed().enumerated().map { order, waypoint in
            var waypoint = waypoint
            waypoint.order = order
            // "Trail end" belongs to whichever end comes last.
            if waypoint.id == "\(trail.id)-end", let end = trail.route.last {
                waypoint.latitude = end.lat
                waypoint.longitude = end.lon
                waypoint.order = trail.waypoints.count
            }
            return waypoint
        }.sorted { $0.order < $1.order }
        return trail
    }

    static func difficulty(meters: Double, gain: Double?) -> Difficulty {
        let gain = gain ?? 0
        if meters > 12_000 || gain > 450 { return .hard }
        if meters > 5_000 || gain > 150 { return .moderate }
        return .easy
    }

    /// Fills in the climb, and what follows from it. A one-way trail is turned to start at
    /// its lower end, so the climb shown is never less than what there is to walk.
    static func apply(elevations: [Double], to trail: Trail) -> Trail {
        guard let first = elevations.first, let last = elevations.last, elevations.count > 1 else { return trail }
        var trail = trail
        var elevations = elevations
        if !trail.isLoop, last < first {
            trail = reversed(trail)
            elevations.reverse()
        }
        let gain = climb(elevations)
        trail.elevationGainMeters = gain
        trail.estimatedMinutes = minutes(meters: trail.distanceMeters, gain: gain)
        trail.difficulty = difficulty(meters: trail.distanceMeters, gain: gain)
        return trail
    }
}
