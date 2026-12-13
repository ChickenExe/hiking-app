import SwiftUI

/// Map preview card that opens the full map.
struct RouteMapCard: View {
    @Environment(AppModel.self) private var app
    let trailID: String
    let title: String
    let route: [Coordinate]
    var track: [Coordinate] = []
    var waypoints: [Waypoint] = []
    var reachedWaypointIDs: Set<String> = []

    @State private var isExpanded = false

    var body: some View {
        Button { isExpanded = true } label: {
            TrailMap(
                route: route,
                track: track,
                waypoints: waypoints,
                reachedWaypointIDs: reachedWaypointIDs,
                layer: AppSettings.shared.mapLayer,
                usesStoredImagery: !app.offlineMaps.isOnline && app.offlineMaps.isDownloaded(trailID),
                isInteractive: false,
                markerSize: 30,
                camera: .constant(.overview)
            )
            .allowsHitTesting(false)
            .frame(height: 220)
            .overlay(alignment: .topTrailing) {
                CircleIcon(systemName: "arrow.up.left.and.arrow.down.right", size: 34).padding(12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Map of \(title)")
        .accessibilityAddTraits(.isButton)
        .fullScreenCover(isPresented: $isExpanded) {
            FullRouteMap(trailID: trailID, route: route, track: track, waypoints: waypoints, reachedWaypointIDs: reachedWaypointIDs)
        }
    }
}

private struct FullRouteMap: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let trailID: String
    let route: [Coordinate]
    let track: [Coordinate]
    let waypoints: [Waypoint]
    let reachedWaypointIDs: Set<String>

    @State private var camera: TrailCamera = .overview

    var body: some View {
        TrailMap(
            route: route,
            track: track,
            waypoints: waypoints,
            reachedWaypointIDs: reachedWaypointIDs,
            layer: AppSettings.shared.mapLayer,
            usesStoredImagery: !app.offlineMaps.isOnline && app.offlineMaps.isDownloaded(trailID),
            markerSize: 42,
            insets: UIEdgeInsets(top: 110, left: 40, bottom: 80, right: 40),
            camera: $camera
        )
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            HStack(spacing: 12) {
                CircleIconButton(systemName: "xmark", accessibilityLabel: "Close map") { dismiss() }
                Spacer()
                if camera == .free {
                    CircleIconButton(systemName: "point.topleft.down.to.point.bottomright.curvepath", accessibilityLabel: "Show whole route") { camera = .overview }
                }
                MapLayerMenu { CircleIcon(systemName: "square.3.layers.3d") }
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
        }
        .preferredColorScheme(.dark)
    }
}

/// Chooses between satellite and topographic maps, everywhere in the app.
struct MapLayerMenu<Label: View>: View {
    @ViewBuilder let label: Label

    var body: some View {
        @Bindable var settings = AppSettings.shared
        Menu {
            Picker("Map", selection: $settings.mapLayer) {
                ForEach(MapLayer.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            label
        }
        .accessibilityLabel("Map style")
    }
}
