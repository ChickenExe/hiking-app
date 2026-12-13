import SwiftUI

/// The map during a walk. Its own view, so each GPS fix redraws only this.
struct WalkMapView: View {
    @Environment(AppModel.self) private var app
    let session: WalkSession
    @Binding var camera: TrailCamera

    var body: some View {
        TrailMap(
            route: session.trail.route,
            track: session.accumulator.points.map(\.coordinate),
            waypoints: session.waypoints,
            reachedWaypointIDs: session.reachedWaypointIDs,
            nextWaypointID: session.nextWaypoint?.id,
            walker: session.currentLocation,
            heading: session.heading,
            layer: AppSettings.shared.mapLayer,
            usesStoredImagery: !app.offlineMaps.isOnline && app.offlineMaps.isDownloaded(session.trail.id),
            insets: UIEdgeInsets(top: 150, left: 40, bottom: 300, right: 40),
            camera: $camera
        )
    }
}
