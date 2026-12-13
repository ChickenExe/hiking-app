import CoreLocation
import SwiftData
import Testing
import UIKit
@testable import Moss

@MainActor
struct WalkTests {
    private let container: ModelContainer
    private let location = LocationManager()
    private let trail: Trail

    init() throws {
        container = try ModelContainer(
            for: WalkRecord.self, WalkPhoto.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        trail = try #require(TrailStore.bundledTrails().first { $0.name == "Steep Ravine Trail" })
    }

    @Test func bundledTrailsAreComplete() {
        let trails = TrailStore.bundledTrails()
        #expect(trails.count == 11)
        #expect(trails.filter(\.isFeatured).count == 1)
        for trail in trails {
            let geometry = RouteGeometry(points: trail.route)
            #expect(abs(geometry.length - trail.distanceMeters) < 5)
            #expect(!trail.waypoints.isEmpty && !trail.summary.isEmpty && trail.elevationGainMeters != nil)
            // Every discovery can be reached by walking the route.
            for waypoint in trail.waypoints {
                #expect(try! #require(geometry.project(waypoint.coordinate)).distanceFromRoute < 5)
            }
        }
    }

    /// Regression: the days a walk spent saved for later used to count as walking.
    @Test func timeSavedForLaterIsNotWalkingTime() {
        let record = WalkRecord(trail: trail, startedAt: .now.addingTimeInterval(-86_400))
        record.durationSeconds = 600
        container.mainContext.insert(record)
        let session = WalkSession(trail: trail, context: container.mainContext, location: location, resuming: record)
        #expect(abs(session.elapsed() - 600) < 2)
    }

    /// Regression: arriving at a discovery ticks it off, and a photo taken there then
    /// used to be left unlinked.
    @Test func photoLinksToDiscoveryAlreadyReached() throws {
        let first = trail.orderedWaypoints[0]
        let record = WalkRecord(trail: trail)
        record.routeProgressMeters = try #require(RouteGeometry(points: trail.route).project(first.coordinate)).progress
        container.mainContext.insert(record)
        let session = WalkSession(trail: trail, context: container.mainContext, location: location, resuming: record)
        session.begin(simulated: true)
        #expect(session.reachedWaypointIDs == [first.id])

        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 10)).image { $0.fill(CGRect(x: 0, y: 0, width: 20, height: 10)) }
        try session.addPhoto(image)
        #expect(record.photos.first?.waypointID == first.id)
        session.discard()
    }

    @Test func walkCanStartFromEitherEnd() throws {
        let record = WalkRecord(trail: trail)
        container.mainContext.insert(record)
        let session = WalkSession(trail: trail, context: container.mainContext, location: location, resuming: record)
        session.begin(simulated: false)
        let end = try #require(trail.route.last)
        location.onLocation?(CLLocation(coordinate: end.clCoordinate, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: .now))
        #expect(session.progressMeters < 5)
        #expect(!session.hasReachedEnd)
        #expect(session.trail.route.first == end)
        #expect(record.isReversed)
        session.suspend()

        let resumed = WalkSession(trail: trail, context: container.mainContext, location: location, resuming: record)
        #expect(resumed.trail.route.first == end)
    }

    @Test func finishedWalkIsSavedOnce() throws {
        let session = WalkSession(trail: trail, context: container.mainContext, location: location)
        session.begin(simulated: true)
        session.finish()
        session.finish()
        let walks = try container.mainContext.fetch(FetchDescriptor<WalkRecord>())
        #expect(walks.count == 1)
        #expect(walks.first?.isCompleted == true)
        #expect(WalkHighlight.compute(for: session.record, in: container.mainContext) == .newTrail)
    }

    @Test func totalsCountEachTrailAndDiscoveryOnce() {
        let walks = (0..<2).map { _ in
            let walk = WalkRecord(trail: trail)
            walk.distanceMeters = 1000
            walk.reachedWaypointIDs = ["a", "b"]
            return walk
        }
        let totals = WalkTotals(walks)
        #expect(totals.walks == 2 && totals.trails == 1 && totals.discoveries == 2)
        #expect(totals.distanceMeters == 2000)
    }

    @Test func monthsAreNewestFirst() throws {
        let calendar = Calendar(identifier: .gregorian)
        let dates = [(2026, 12, 3), (2026, 12, 1), (2026, 11, 30)].compactMap {
            calendar.date(from: DateComponents(year: $0.0, month: $0.1, day: $0.2, hour: 12))
        }
        let months = WalkMonth.group(dates.map { WalkRecord(trail: trail, startedAt: $0) }, calendar: calendar)
        #expect(months.map(\.walks.count) == [2, 1])
    }

    @Test func discoverFavoursUnwalkedTrails() {
        let trails = TrailStore.bundledTrails()
        let walked = Set(trails.dropFirst().map(\.id))
        for day in 0..<5 {
            let catalog = DiscoverCatalog(trails: trails, walkedTrailIDs: walked, reachedWaypointIDs: [],
                                          day: .now.addingTimeInterval(Double(day) * 86_400))
            #expect(catalog.todaysPick?.id == trails.first?.id)
        }
        let allFound = DiscoverCatalog(trails: trails, walkedTrailIDs: [],
                                       reachedWaypointIDs: Set(trails.flatMap(\.waypoints).map(\.id)), day: .now)
        #expect(allFound.unfound.isEmpty && allFound.todaysPick != nil)
        #expect(DiscoverCatalog(trails: [], walkedTrailIDs: [], reachedWaypointIDs: [], day: .now).todaysPick == nil)
    }

    @Test func searchMatchesNameRegionAndDiscovery() {
        #expect(trail.matches("ravine") && trail.matches("tamalpais") && trail.matches("jim wright") && trail.matches("  "))
        #expect(!trail.matches("volcano"))
    }
}

@MainActor
struct SettingsTests {
    @Test func distanceUnits() {
        #expect(Format.distanceParts(84, units: .metric) == ("85", "m"))
        #expect(Format.distanceParts(997, units: .metric) == ("1.0", "km"))
        #expect(Format.distanceParts(30, units: .imperial) == ("100", "ft"))
        #expect(Format.distanceParts(1609.344, units: .imperial) == ("1.0", "mi"))
    }

    @Test func preferencesPersist() throws {
        let suite = "MossTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults, locale: Locale(identifier: "en_US"))
        #expect(settings.units == .imperial)
        settings.units = .metric
        settings.toggleSaved("fern-loop")
        settings.reminder = WalkReminder(isOn: true, weekday: 1, hour: 8, minute: 30)

        let reloaded = AppSettings(defaults: defaults, locale: Locale(identifier: "en_US"))
        #expect(reloaded.units == .metric && reloaded.isSaved("fern-loop"))
        #expect(reloaded.reminder == settings.reminder)
    }
}
