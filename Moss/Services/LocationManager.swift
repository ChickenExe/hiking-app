import CoreLocation
import Observation

/// Wraps CLLocationManager. During a walk it streams fixes to `onLocation`, keeps
/// running in the background (blue status-bar pill) and needs no network.
@MainActor
@Observable
final class LocationManager: NSObject, CLLocationManagerDelegate {
    private(set) var authorization: CLAuthorizationStatus
    private(set) var lastLocation: CLLocation?
    /// Compass heading in degrees, when the device has a magnetometer.
    private(set) var heading: CLLocationDirection?

    /// Receives every fix while tracking. Set by the active walk.
    @ObservationIgnored var onLocation: ((CLLocation) -> Void)?

    @ObservationIgnored private let manager: CLLocationManager
    @ObservationIgnored private var authorizationContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?

    override init() {
        let manager = CLLocationManager()
        self.manager = manager
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
        manager.headingFilter = 5
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    /// Asks for When In Use access if it has not been decided yet, and returns the result.
    func requestAuthorization() async -> CLAuthorizationStatus {
        guard authorization == .notDetermined else { return authorization }
        // A second request while the prompt is showing (double tap) must not leak the first.
        authorizationContinuation?.resume(returning: .notDetermined)
        authorizationContinuation = nil
        return await withCheckedContinuation { continuation in
            authorizationContinuation = continuation
            manager.requestWhenInUseAuthorization()
        }
    }

    /// A single fix for sorting trails by distance, only if already authorized.
    func refreshCurrentLocation() {
        guard isAuthorized else { return }
        manager.requestLocation()
    }

    /// Where the phone is now, or nil if that can't be found within a few seconds.
    func currentLocation() async -> CLLocation? {
        refreshCurrentLocation()
        for _ in 0..<40 {
            if let lastLocation, lastLocation.timestamp.timeIntervalSinceNow > -300 { return lastLocation }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return nil }
        }
        return lastLocation
    }

    /// Continuous high-accuracy tracking, including while the app is in the background.
    func startTracking() {
        guard isAuthorized else { return }
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    func stopTracking() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
        manager.allowsBackgroundLocationUpdates = false
        heading = nil
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if status != .notDetermined, let continuation = self.authorizationContinuation {
                self.authorizationContinuation = nil
                continuation.resume(returning: status)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            for location in locations {
                self.lastLocation = location
                self.onLocation?(location)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in self.heading = value }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Transient failures (no fix yet, tunnel, dense canopy) are expected outdoors;
        // Core Location keeps trying, so there is nothing to do here.
    }
}
