import Foundation

/// One recorded GPS fix.
struct TrackPoint: Codable, Hashable, Sendable {
    var lat: Double
    var lon: Double
    /// Altitude in meters, when the fix had a valid vertical accuracy.
    var alt: Double?
    var t: Date
    /// Horizontal accuracy in meters.
    var acc: Double

    var coordinate: Coordinate { Coordinate(lat: lat, lon: lon) }
}

/// Turns a raw stream of GPS fixes into a clean track with distance and elevation
/// gain, rejecting the usual noise: inaccurate fixes, impossible jumps and jitter
/// while standing still.
struct TrackAccumulator: Sendable {
    private(set) var points: [TrackPoint]
    private(set) var distance: Double
    private(set) var elevationGain: Double

    /// Fixes less accurate than this (meters) are ignored.
    var maxHorizontalAccuracy = 35.0
    /// Fixes implying a faster speed than this (m/s) are treated as GPS jumps.
    var maxPlausibleSpeed = 7.0
    /// Movement below this (meters) is treated as jitter, not walking.
    var minStep = 4.0
    /// Altitude has to change by this much (meters) before it counts, which filters
    /// out barometric/GPS noise that would otherwise inflate elevation gain.
    var elevationThreshold = 3.0

    private var altitudeAnchor: Double?
    private var segmentBroken = false

    init(points: [TrackPoint] = [], distance: Double = 0, elevationGain: Double = 0) {
        self.points = points
        self.distance = distance
        self.elevationGain = elevationGain
        self.altitudeAnchor = points.last(where: { $0.alt != nil })?.alt
    }

    /// The next accepted point starts a new segment: no distance is added between it
    /// and the previous point (used after pausing or switching location source).
    mutating func breakSegment() {
        segmentBroken = true
    }

    /// Adds a fix. Returns whether it was accepted into the track.
    @discardableResult
    mutating func add(_ point: TrackPoint) -> Bool {
        guard point.acc >= 0, point.acc <= maxHorizontalAccuracy else { return false }

        if let last = points.last, !segmentBroken {
            let step = Geo.distance(last.coordinate, point.coordinate)
            let dt = point.t.timeIntervalSince(last.t)
            guard dt > 0 else { return false }
            guard step / dt <= maxPlausibleSpeed else { return false }
            guard step >= minStep else { return false }
            distance += step
        }
        segmentBroken = false

        if let alt = point.alt {
            if let anchor = altitudeAnchor {
                let delta = alt - anchor
                if delta >= elevationThreshold {
                    elevationGain += delta
                    altitudeAnchor = alt
                } else if delta <= -elevationThreshold {
                    altitudeAnchor = alt
                }
            } else {
                altitudeAnchor = alt
            }
        }

        points.append(point)
        return true
    }
}
