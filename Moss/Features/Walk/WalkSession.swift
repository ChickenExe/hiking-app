import CoreLocation
import Observation
import SwiftData
import UIKit

/// Drives one walk: consumes GPS fixes (real or simulated), tracks distance,
/// elevation and progress along the trail, detects discoveries and off-route, and
/// saves everything to the device as it goes. Entirely offline.
@MainActor
@Observable
final class WalkSession: Identifiable {
    enum Phase { case walking, complete }

    /// What the status pill over the map shows.
    struct Status: Equatable {
        enum Tone { case normal, warning, success }
        var text: String
        var tone: Tone
    }

    let id = UUID()
    /// The trail in the direction it's being walked.
    private(set) var trail: Trail
    private(set) var geometry: RouteGeometry
    private(set) var waypoints: [Waypoint]
    let record: WalkRecord
    let startedAt: Date

    private(set) var phase: Phase = .walking
    private(set) var currentLocation: CLLocation?
    private(set) var progressMeters: Double
    private(set) var distanceFromRoute: Double?
    private(set) var hasJoinedRoute: Bool
    private(set) var reachedWaypointIDs: Set<String>
    /// The most recently reached discovery, for the "Found" toast.
    private(set) var lastReachedWaypoint: Waypoint?
    private(set) var isPaused = false
    private(set) var isSimulating = false
    private(set) var accumulator: TrackAccumulator

    /// Within this distance (meters) of a discovery it counts as reached.
    static let waypointRadius = 30.0
    /// A photo taken within this distance (meters) of a discovery belongs to it.
    static let photoRadius = 75.0
    /// Farther than this from the route (meters) is off route.
    static let offRouteThreshold = 50.0

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let location: LocationManager
    @ObservationIgnored private var simulator: WalkSimulator?
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var pausedSeconds: Double
    /// Set once the record is deleted, so nothing touches it afterwards.
    @ObservationIgnored private var isDiscarded = false
    @ObservationIgnored private var lastSavedAt = Date.distantPast

    init(trail: Trail, context: ModelContext, location: LocationManager, resuming existing: WalkRecord? = nil) {
        let trail = existing?.isReversed == true ? TrailBuilder.reversed(trail) : trail
        self.trail = trail
        self.context = context
        self.location = location
        self.geometry = RouteGeometry(points: trail.route)
        self.waypoints = trail.orderedWaypoints

        if let existing {
            record = existing
            startedAt = existing.startedAt
            // Everything since the walk started that wasn't walking counts as paused,
            // including the time it spent saved for later or the app wasn't running.
            pausedSeconds = max(0, Date().timeIntervalSince(existing.startedAt) - existing.durationSeconds)
            var restored = TrackAccumulator(points: existing.track, distance: existing.distanceMeters, elevationGain: existing.elevationGainMeters)
            // Don't count the gap between the last saved fix and the first new one.
            restored.breakSegment()
            accumulator = restored
            progressMeters = existing.routeProgressMeters
            hasJoinedRoute = existing.routeProgressMeters > 0
            reachedWaypointIDs = Set(existing.reachedWaypointIDs)
        } else {
            let record = WalkRecord(trail: trail)
            context.insert(record)
            try? context.save()
            self.record = record
            startedAt = record.startedAt
            pausedSeconds = 0
            accumulator = TrackAccumulator()
            progressMeters = 0
            hasJoinedRoute = false
            reachedWaypointIDs = []
        }
    }

    // MARK: Derived state

    var nextWaypoint: Waypoint? {
        waypoints.first { !reachedWaypointIDs.contains($0.id) }
    }

    var reachedCount: Int { reachedWaypointIDs.count }

    var remainingMeters: Double { max(0, geometry.length - progressMeters) }

    var isOffRoute: Bool { (distanceFromRoute ?? 0) > Self.offRouteThreshold }

    var hasReachedEnd: Bool {
        hasJoinedRoute && progressMeters >= geometry.length - 40
    }

    var distanceToNextWaypoint: Double? {
        guard let next = nextWaypoint, let here = currentCoordinate else { return nil }
        return Geo.distance(here, next.coordinate)
    }

    /// Direction of travel when moving, otherwise the compass.
    var heading: Double? {
        if let loc = currentLocation, loc.course >= 0, loc.speed > 0.5 { return loc.course }
        return location.heading
    }

    private var currentCoordinate: Coordinate? {
        currentLocation.map { Coordinate(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude) }
    }

    /// Walking time so far, excluding pauses.
    func elapsed(at now: Date = .now) -> TimeInterval {
        let pausedNow = pausedAt.map { now.timeIntervalSince($0) } ?? 0
        return max(0, now.timeIntervalSince(startedAt) - pausedSeconds - pausedNow)
    }

    /// Estimated time to the end of the trail: the trail's expected pace at first,
    /// then the walker's own pace once there is enough data.
    func remainingSeconds(at now: Date = .now) -> TimeInterval {
        let trailPace = geometry.length / Double(max(trail.estimatedMinutes, 1) * 60)
        var pace = trailPace
        let walkingTime = elapsed(at: now)
        if accumulator.distance > 250, walkingTime > 180 {
            pace = min(max(accumulator.distance / walkingTime, 0.4), 2.5)
        }
        return remainingMeters / max(pace, 0.1)
    }

    func status(at now: Date = .now) -> Status {
        if isPaused {
            return Status(text: "Paused · \(Format.duration(elapsed(at: now))) walked", tone: .normal)
        }
        guard let here = currentCoordinate else {
            return Status(text: isSimulating ? "Starting simulation…" : "Finding your location…", tone: .normal)
        }
        if hasReachedEnd {
            return Status(text: "Trail end reached", tone: .success)
        }
        if !hasJoinedRoute, (distanceFromRoute ?? .infinity) > Self.offRouteThreshold {
            // A one-way trail can be started from either end.
            let ends = [trail.route.first, trail.isLoop ? nil : trail.route.last].compactMap { $0 }
            let distance = ends.map { Geo.distance(here, $0) }.min() ?? 0
            return Status(text: "Head to the trailhead · \(Format.distance(distance))", tone: .warning)
        }
        if isOffRoute, let off = distanceFromRoute {
            return Status(text: "Off route · \(Format.distance(off)) from trail", tone: .warning)
        }
        return Status(
            text: "\(Format.duration(remainingSeconds(at: now))) · \(Format.distance(remainingMeters)) left",
            tone: .normal
        )
    }

    // MARK: Lifecycle

    func begin(simulated: Bool) {
        isSimulating = simulated
        startLocationSource()
    }

    func setSimulating(_ simulated: Bool) {
        guard simulated != isSimulating, phase == .walking else { return }
        isSimulating = simulated
        accumulator.breakSegment()
        startLocationSource()
    }

    func togglePause() {
        guard phase == .walking else { return }
        if let pausedAt {
            pausedSeconds += Date().timeIntervalSince(pausedAt)
            self.pausedAt = nil
            isPaused = false
            accumulator.breakSegment()
        } else {
            pausedAt = Date()
            isPaused = true
        }
        save(force: true)
    }

    /// Ends the walk, saves it as completed and shows the summary.
    func finish() {
        guard phase == .walking else { return }
        stopLocationSource()
        let now = Date()
        if let pausedAt {
            pausedSeconds += now.timeIntervalSince(pausedAt)
            self.pausedAt = nil
            isPaused = false
        }
        record.endedAt = now
        record.durationSeconds = elapsed(at: now)
        record.isCompleted = true
        record.needsSync = true
        save(force: true)
        phase = .complete
    }

    /// Stops tracking and deletes the walk and its photos.
    func discard() {
        stopLocationSource()
        isDiscarded = true
        record.deleteWithPhotos(in: context)
    }

    /// Stops tracking but keeps the unfinished walk so it can be resumed later.
    func suspend() {
        stopLocationSource()
        save(force: true)
    }

    // MARK: Photos

    /// Saves a photo to the walk, linked to the closest discovery within range. A
    /// discovery photographed before it was reached counts as found.
    func addPhoto(_ image: UIImage) throws {
        guard !isDiscarded else { return }
        let fileName = try PhotoStore.save(image)
        var waypointID: String?
        if let here = currentCoordinate {
            let closest = waypoints
                .map { (waypoint: $0, distance: Geo.distance(here, $0.coordinate)) }
                .min { $0.distance < $1.distance }
            if let closest, closest.distance <= Self.photoRadius {
                waypointID = closest.waypoint.id
                markReached(closest.waypoint)
            }
        }
        let photo = WalkPhoto(
            fileName: fileName,
            waypointID: waypointID,
            latitude: currentLocation?.coordinate.latitude,
            longitude: currentLocation?.coordinate.longitude
        )
        context.insert(photo)
        photo.walk = record
        save(force: true)
    }

    // MARK: Location handling

    private func startLocationSource() {
        stopLocationSource()
        if isSimulating {
            accumulator.maxPlausibleSpeed = .infinity
            let simulator = WalkSimulator(geometry: geometry, startProgress: progressMeters)
            simulator.onLocation = { [weak self] in self?.ingest($0) }
            simulator.start()
            self.simulator = simulator
        } else {
            accumulator.maxPlausibleSpeed = 7
            location.onLocation = { [weak self] in self?.ingest($0) }
            location.startTracking()
        }
    }

    private func stopLocationSource() {
        simulator?.stop()
        simulator = nil
        location.onLocation = nil
        location.stopTracking()
    }

    private func ingest(_ fix: CLLocation) {
        guard phase == .walking, !isDiscarded else { return }
        currentLocation = fix
        let here = Coordinate(lat: fix.coordinate.latitude, lon: fix.coordinate.longitude)

        if let projection = geometry.project(here, near: hasJoinedRoute ? progressMeters : 0) {
            distanceFromRoute = projection.distanceFromRoute
            if projection.distanceFromRoute <= Self.offRouteThreshold, fix.horizontalAccuracy <= 50 {
                var progress = projection.progress
                if !hasJoinedRoute, !trail.isLoop, progress > geometry.length * 0.75 {
                    progress = geometry.length - progress
                    reverseDirection()
                }
                hasJoinedRoute = true
                if !isPaused { progressMeters = progress }
            }
        }

        guard !isPaused else { return }

        accumulator.add(TrackPoint(
            lat: here.lat,
            lon: here.lon,
            alt: fix.verticalAccuracy > 0 ? fix.altitude : nil,
            t: fix.timestamp,
            acc: fix.horizontalAccuracy
        ))

        let radius = Self.waypointRadius + min(max(fix.horizontalAccuracy, 0), 20)
        for waypoint in waypoints where !reachedWaypointIDs.contains(waypoint.id) {
            if Geo.distance(here, waypoint.coordinate) <= radius {
                markReached(waypoint)
            }
        }

        save(force: false)
    }

    /// The walker is starting from the trail's far end: measure progress from there.
    private func reverseDirection() {
        trail = TrailBuilder.reversed(trail)
        geometry = RouteGeometry(points: trail.route)
        waypoints = trail.orderedWaypoints
        record.isReversed.toggle()
    }

    private func markReached(_ waypoint: Waypoint) {
        guard !reachedWaypointIDs.contains(waypoint.id) else { return }
        reachedWaypointIDs.insert(waypoint.id)
        lastReachedWaypoint = waypoint
        save(force: true)
    }

    /// Writes progress to SwiftData: immediately for important changes, otherwise at
    /// most every 15 seconds to spare the battery.
    private func save(force: Bool) {
        let now = Date()
        guard !isDiscarded, force || now.timeIntervalSince(lastSavedAt) > 15 else { return }
        lastSavedAt = now
        record.track = accumulator.points
        record.distanceMeters = accumulator.distance
        record.elevationGainMeters = accumulator.elevationGain
        record.routeProgressMeters = progressMeters
        record.pausedSeconds = pausedSeconds
        record.reachedWaypointIDs = waypoints.map(\.id).filter { reachedWaypointIDs.contains($0) }
        if !record.isCompleted { record.durationSeconds = elapsed(at: now) }
        record.updatedAt = now
        try? context.save()
    }
}
