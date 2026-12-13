import MapKit
import SwiftUI

/// Finds real trails anywhere in the United States: move the map or type a place,
/// then search the area.
struct FindTrailsView: View {
    @Environment(AppModel.self) private var app
    @State private var camera: MapCameraPosition = .automatic
    @State private var region: MKCoordinateRegion?
    @State private var place = ""
    @State private var placeNotFound = false

    var body: some View {
        let search = app.trailSearch

        VStack(spacing: 0) {
            FoundTrailsMap(camera: $camera, region: $region, trails: app.trails.found)
                .overlay(alignment: .bottom) {
                    Button { Task { await searchArea() } } label: {
                        if search.state == .searching {
                            HStack(spacing: 8) {
                                ProgressView().tint(Color.mossInk)
                                Text("Searching…")
                            }
                        } else {
                            Text("Search this area")
                        }
                    }
                    .buttonStyle(LimeCapsuleButtonStyle())
                    .disabled(search.state == .searching || region == nil)
                    .padding(.bottom, 30)
                }
            FoundTrailsList(trails: app.trails.found, state: search.state)
        }
        .background(Color.mossPaper)
        .searchable(text: $place, placement: .navigationBarDrawer(displayMode: .always), prompt: "Town, park or trailhead")
        .onSubmit(of: .search) { Task { await searchPlace() } }
        .navigationTitle("Find trails")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Use my location", systemImage: "location") { Task { await searchHere() } }
            }
        }
        .alert("Place not found", isPresented: $placeNotFound) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check the spelling or your connection, or move the map instead.")
        }
        .task {
            guard region == nil, let start = app.trails.found.first?.start ?? app.trails.featured(near: nil)?.start else { return }
            camera = .region(MKCoordinateRegion(center: start.clCoordinate, latitudinalMeters: 14_000, longitudinalMeters: 14_000))
        }
    }

    private func searchArea() async {
        guard let region else { return }
        await app.trailSearch.search(near: region.center, radius: region.span.latitudeDelta * 111_000 / 2)
    }

    private func searchPlace() async {
        guard let found = await TrailSearch.locate(place) else {
            placeNotFound = true
            return
        }
        camera = .region(found)
        await app.trailSearch.search(near: found.center)
    }

    private func searchHere() async {
        switch await app.location.requestAuthorization() {
        case .authorizedAlways, .authorizedWhenInUse:
            guard let here = await app.location.currentLocation() else { return }
            camera = .region(MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 14_000, longitudinalMeters: 14_000))
            await app.trailSearch.search(near: here.coordinate)
        default:
            app.isLocationDenied = true
        }
    }
}

private struct FoundTrailsMap: View {
    @Binding var camera: MapCameraPosition
    @Binding var region: MKCoordinateRegion?
    let trails: [Trail]

    var body: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            ForEach(trails) { trail in
                MapPolyline(coordinates: trail.route.map(\.clCoordinate))
                    .stroke(Color.mossLime, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            UserAnnotation()
        }
        .mapStyle(.hybrid(elevation: .flat, pointsOfInterest: .excludingAll))
        .onMapCameraChange(frequency: .onEnd) { region = $0.region }
        .frame(minHeight: 260)
    }
}

private struct FoundTrailsList: View {
    let trails: [Trail]
    let state: TrailSearch.State

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if case .failed(let message) = state {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(Color.mossInk)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .mossCard(cornerRadius: 16)
                }
                if trails.isEmpty {
                    EmptyStateView(title: "Find trails near you", systemImage: "map", message: "Move the map to where you'd like to walk, then search the area.")
                }
                ForEach(trails) { trail in
                    NavigationLink(value: trail) { TrailRow(trail: trail) }
                        .buttonStyle(PressableCardStyle())
                }
                Text("Searching sends the area on the map, never your exact position, to the U.S. Geological Survey.")
                    .font(.caption)
                    .foregroundStyle(Color.mossMuted)
            }
            .padding(20)
            .readableWidth()
        }
    }
}
