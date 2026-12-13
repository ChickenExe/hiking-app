import CoreLocation

/// Feeds fake GPS fixes along a route so a walk can be tested at a desk or in the
/// Simulator. Walks at `speed` meters per (real) second, i.e. faster than a person.
@MainActor
final class WalkSimulator {
    var onLocation: ((CLLocation) -> Void)?
    var speed: Double = 12

    private let geometry: RouteGeometry
    private var progress: Double
    private var timer: Timer?

    init(geometry: RouteGeometry, startProgress: Double) {
        self.geometry = geometry
        self.progress = startProgress
    }

    func start() {
        stop()
        emit()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        progress = min(geometry.length, progress + speed)
        emit()
        if progress >= geometry.length { stop() }
    }

    private func emit() {
        let point = geometry.coordinate(at: progress)
        let location = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon),
            altitude: 60 + sin(progress / 350) * 25 + progress / 60,
            horizontalAccuracy: 5,
            verticalAccuracy: 4,
            course: geometry.bearing(at: progress),
            speed: speed,
            timestamp: Date()
        )
        onLocation?(location)
    }
}
