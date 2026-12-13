import CoreLocation
import Observation
import SwiftData
import SwiftUI

/// App-wide state and services. Owns the active walk so it survives tab changes
/// and backgrounding.
@MainActor
@Observable
final class AppModel {
    enum Tab: Hashable {
        case discover, explore, journal, profile
    }

    var selectedTab: Tab = .explore
    var activeWalk: WalkSession?

    /// Trail the user tried to start while location access was denied.
    var locationDeniedTrail: Trail?

    let container: ModelContainer
    let trails: TrailStore
    let location: LocationManager
    let sync: SyncEngine

    init() {
        do {
            container = try ModelContainer(for: WalkRecord.self, WalkPhoto.self)
        } catch {
            fatalError("Could not open the walk database: \(error)")
        }
        trails = TrailStore()
        location = LocationManager()
        sync = SyncEngine(config: SupabaseConfig.load(), container: container, trails: trails)
    }

    /// The Simulator has no GPS, so walks there are simulated by default.
    static var simulatesByDefault: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    /// Asks for location if needed, then starts a walk on `trail`.
    func startWalk(_ trail: Trail) async {
        guard activeWalk == nil else { return }
        if Self.simulatesByDefault {
            begin(trail, simulated: true)
            return
        }
        let status = await location.requestAuthorization()
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            begin(trail, simulated: false)
        default:
            locationDeniedTrail = trail
        }
    }

    func startSimulatedWalk(_ trail: Trail) {
        guard activeWalk == nil else { return }
        begin(trail, simulated: true)
    }

    /// Continues a walk that was saved for later or interrupted.
    func resumeWalk(_ record: WalkRecord, on trail: Trail) {
        guard activeWalk == nil else { return }
        let session = WalkSession(trail: trail, context: container.mainContext, location: location, resuming: record)
        session.begin(simulated: Self.simulatesByDefault || !location.isAuthorized)
        activeWalk = session
    }

    /// Dismisses the walk flow, optionally switching to the journal, and syncs.
    func closeWalk(openJournal: Bool = false) {
        activeWalk = nil
        if openJournal { selectedTab = .journal }
        Task { await sync.syncNow() }
    }

    private func begin(_ trail: Trail, simulated: Bool) {
        let session = WalkSession(trail: trail, context: container.mainContext, location: location)
        session.begin(simulated: simulated)
        activeWalk = session
    }
}
