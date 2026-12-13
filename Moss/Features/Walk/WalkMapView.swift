import MapKit
import SwiftUI

/// Satellite map with the trail, discoveries, the walked track and the walker.
struct WalkMapView: View {
    let session: WalkSession
    @Binding var camera: MapCameraPosition
    @Binding var isFollowing: Bool

    var body: some View {
        Map(position: $camera, interactionModes: .all) {
            MapPolyline(coordinates: session.routeCoordinates)
                .stroke(Color.mossLime, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))

            if session.trackCoordinates.count > 1 {
                MapPolyline(coordinates: session.trackCoordinates)
                    .stroke(Color.white.opacity(0.8), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [1, 7]))
            }

            if let start = session.routeCoordinates.first {
                Annotation("Start", coordinate: start, anchor: .center) {
                    StartMarker()
                }
                .annotationTitles(.hidden)
            }

            ForEach(session.waypoints) { waypoint in
                Annotation(waypoint.title, coordinate: CLLocationCoordinate2D(latitude: waypoint.latitude, longitude: waypoint.longitude), anchor: .center) {
                    WaypointMarker(
                        waypoint: waypoint,
                        isReached: session.reachedWaypointIDs.contains(waypoint.id),
                        isNext: session.nextWaypoint?.id == waypoint.id
                    )
                }
                .annotationTitles(.hidden)
            }

            if let location = session.currentLocation {
                Annotation("You", coordinate: location.coordinate, anchor: .center) {
                    UserMarker(heading: session.heading)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.imagery(elevation: .realistic))
        .onMapCameraChange(frequency: .onEnd) { _ in
            if camera.positionedByUser { isFollowing = false }
        }
        .onChange(of: session.locationTick) {
            guard isFollowing else { return }
            withAnimation(.easeInOut(duration: 0.9)) {
                camera = Self.followCamera(for: session)
            }
        }
    }

    /// Camera centred a little south of the walker, so they sit above the bottom panel.
    static func followCamera(for session: WalkSession) -> MapCameraPosition {
        guard let location = session.currentLocation else { return overview(for: session) }
        let distance = 1_100.0
        let here = Coordinate(lat: location.coordinate.latitude, lon: location.coordinate.longitude)
        let center = Geo.destination(from: here, bearing: 180, meters: distance * 0.16)
        return .camera(MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: center.lat, longitude: center.lon),
            distance: distance,
            heading: 0,
            pitch: 0
        ))
    }

    /// The whole route, with room at the bottom for the discovery panel.
    static func overview(for session: WalkSession) -> MapCameraPosition {
        var rect = MKMapRect.null
        for coordinate in session.routeCoordinates {
            let point = MKMapPoint(coordinate)
            rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
        }
        guard !rect.isNull else { return .automatic }
        let width = max(rect.width, 500), height = max(rect.height, 500)
        let padded = MKMapRect(
            x: rect.midX - width * 0.75,
            y: rect.midY - height * 0.8,
            width: width * 1.5,
            height: height * 2.1
        )
        return .rect(padded)
    }
}

private struct StartMarker: View {
    var body: some View {
        Circle()
            .fill(Color.mossLime)
            .frame(width: 18, height: 18)
            .overlay(Circle().stroke(Color.mossInk, lineWidth: 3))
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
    }
}

private struct WaypointMarker: View {
    let waypoint: Waypoint
    let isReached: Bool
    let isNext: Bool

    var body: some View {
        WaypointArtwork(waypoint: waypoint)
            .frame(width: 50, height: 50)
            .clipShape(Circle())
            .overlay(Circle().stroke(isReached ? Color.mossLime : .white, lineWidth: 2.5))
            .padding(4)
            .background(Circle().fill(.white.opacity(0.28)))
            .overlay(alignment: .bottomTrailing) {
                if isReached {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.mossInk, Color.mossLime)
                        .font(.system(size: 20))
                        .offset(x: 2, y: 2)
                }
            }
            .scaleEffect(isNext ? 1.12 : 1)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
            .animation(.spring(duration: 0.4), value: isReached)
            .accessibilityLabel("\(waypoint.title)\(isReached ? ", found" : "")")
    }
}

private struct UserMarker: View {
    let heading: Double?
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.mossLime.opacity(0.35))
                .frame(width: 60, height: 60)
                .scaleEffect(pulse ? 1 : 0.6)
                .opacity(pulse ? 0 : 1)
            Circle()
                .fill(Color.mossLime)
                .frame(width: 38, height: 38)
                .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 2))
                .shadow(color: .black.opacity(0.4), radius: 5, y: 2)
            Image(systemName: heading == nil ? "circle.fill" : "location.north.fill")
                .font(.system(size: heading == nil ? 9 : 15, weight: .bold))
                .foregroundStyle(Color.mossInk)
                .rotationEffect(.degrees(heading ?? 0))
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityLabel("Your location")
    }
}
