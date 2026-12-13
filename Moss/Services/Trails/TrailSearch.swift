import CoreLocation
import MapKit
import Observation

/// Searches an area for trails and hands the results to the `TrailStore`.
@MainActor
@Observable
final class TrailSearch {
    enum State: Equatable {
        case idle, searching, finished, failed(String)
    }

    private(set) var state: State = .idle
    @ObservationIgnored private let store: TrailStore

    init(store: TrailStore) { self.store = store }

    static let radii = 2_000.0...12_000.0

    func search(near center: CLLocationCoordinate2D, radius: Double = 8_000) async {
        guard state != .searching else { return }
        state = .searching
        do {
            let area = await Self.areaName(at: center)
            let radius = min(max(radius, Self.radii.lowerBound), Self.radii.upperBound)
            let trails = try await TrailFinder.trails(
                near: Coordinate(lat: center.latitude, lon: center.longitude), radius: radius, region: area
            )
            // Keep the last results when there's nothing here.
            if !trails.isEmpty { store.setFound(trails) }
            state = trails.isEmpty ? .failed("No named trails are mapped here. Search covers the United States; try moving or zooming out.") : .finished
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Where a typed place is, e.g. "Boulder" or "Zion National Park".
    static func locate(_ text: String) async -> MKCoordinateRegion? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        return MKCoordinateRegion(center: item.placemark.coordinate, latitudinalMeters: 14_000, longitudinalMeters: 14_000)
    }

    /// Looked up for the middle of the area, to about a kilometer, not the exact spot.
    private static func areaName(at center: CLLocationCoordinate2D) async -> String? {
        let rough = CLLocation(latitude: (center.latitude * 100).rounded() / 100, longitude: (center.longitude * 100).rounded() / 100)
        let place = try? await CLGeocoder().reverseGeocodeLocation(rough).first
        return place?.locality ?? place?.subAdministrativeArea ?? place?.administrativeArea
    }
}
