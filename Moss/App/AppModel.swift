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
    /// What the Journal tab shows, so a finished walk can be opened there.
    var journalPath = NavigationPath()
    var activeWalk: WalkSession?

    /// Trail the user tried to start while location access was denied.
    var locationDeniedTrail: Trail?
    /// Location was needed for something other than a walk, and is off.
    var isLocationDenied = false

    let container: ModelContainer
    let trails: TrailStore
    let location: LocationManager
    let sync: SyncEngine
    let offlineMaps = OfflineMaps()
    let trailSearch: TrailSearch

    init() {
        do {
            container = try ModelContainer(for: WalkRecord.self, WalkPhoto.self)
        } catch {
            fatalError("Could not open the walk database: \(error)")
        }
        trails = TrailStore()
        trailSearch = TrailSearch(store: trails)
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
        let finished = activeWalk?.record
        activeWalk = nil
        if openJournal, let finished {
            journalPath = NavigationPath([finished.id])
            selectedTab = .journal
        }
        Task { await sync.syncNow() }
    }

    /// Deletes a finished walk once its screen has closed, so no view is left reading it.
    func deleteWalk(_ walk: WalkRecord) {
        journalPath = NavigationPath()
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard walk.modelContext != nil else { return }
            walk.deleteWithPhotos(in: container.mainContext)
            await sync.syncNow()
        }
    }

    /// Deletes every walk and photo. Not available during a walk.
    func deleteAllWalks() {
        guard activeWalk == nil else { return }
        journalPath = NavigationPath()
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            let context = container.mainContext
            for walk in (try? context.fetch(FetchDescriptor<WalkRecord>())) ?? [] {
                walk.deleteWithPhotos(in: context)
            }
            await sync.syncNow()
        }
    }

    /// Saves or unsaves a trail.
    func toggleSaved(_ trail: Trail) {
        AppSettings.shared.toggleSaved(trail.id)
        if AppSettings.shared.isSaved(trail.id) { trails.keep(trail) }
    }

    private func begin(_ trail: Trail, simulated: Bool) {
        trails.keep(trail)
        let session = WalkSession(trail: trail, context: container.mainContext, location: location)
        session.begin(simulated: simulated)
        activeWalk = session
    }
}
