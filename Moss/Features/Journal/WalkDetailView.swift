import SwiftData
import SwiftUI

/// Finds a walk by id, so navigation never holds on to a deleted record.
struct WalkDetailLoader: View {
    @Query private var matches: [WalkRecord]

    init(walkID: UUID) {
        _matches = Query(filter: #Predicate<WalkRecord> { $0.id == walkID })
    }

    var body: some View {
        if let walk = matches.first {
            WalkDetailView(walk: walk)
        } else {
            EmptyStateView(title: "Walk not found", systemImage: "book", message: "This walk is no longer in your journal.")
                .frame(maxHeight: .infinity)
                .background(Color.mossPaper)
        }
    }
}

/// One walk in the journal: the map of where you went, numbers, notes, photos and
/// discoveries.
struct WalkDetailView: View {
    @Environment(AppModel.self) private var app
    let walk: WalkRecord

    /// Decoded once; the stored track can be thousands of points.
    @State private var track: [Coordinate] = []
    @State private var confirmsDelete = false

    var body: some View {
        let trail = app.trails.trail(id: walk.trailID)

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(walk.startedAt, format: .dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
                        .font(.subheadline)
                        .foregroundStyle(Color.mossMuted)
                    Text(walk.trailName)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Color.mossInk)
                }

                if trail != nil || track.count > 1 {
                    RouteMapCard(
                        trailID: walk.trailID,
                        title: walk.trailName,
                        route: trail?.route ?? [],
                        track: track,
                        waypoints: trail?.orderedWaypoints ?? [],
                        reachedWaypointIDs: Set(walk.reachedWaypointIDs)
                    )
                }

                WalkStatsCard(
                    distanceMeters: walk.distanceMeters,
                    durationSeconds: walk.durationSeconds,
                    elevationGainMeters: walk.elevationGainMeters
                )

                WalkNotes(walk: walk)

                if !walk.photos.isEmpty {
                    WalkPhotoGrid(fileNames: walk.sortedPhotos.map(\.fileName))
                }

                if let trail, !trail.waypoints.isEmpty {
                    WaypointList(
                        title: "Discoveries",
                        waypoints: trail.orderedWaypoints,
                        reachedWaypointIDs: Set(walk.reachedWaypointIDs)
                    )
                }

                if let trail {
                    Button("Walk it again") { Task { await app.startWalk(trail) } }
                        .buttonStyle(LimeCapsuleButtonStyle(fullWidth: true))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 28)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.mossPaper)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareText)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Delete walk", systemImage: "trash", role: .destructive) { confirmsDelete = true }
            }
        }
        .alert("Delete this walk?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) { app.deleteWalk(walk) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The walk, its notes and its photos will be deleted. This can't be undone.")
        }
        .task {
            track = walk.track.map(\.coordinate)
        }
    }

    private var shareText: String {
        "I walked \(walk.trailName) with MOSS: \(Format.distance(walk.distanceMeters)) in \(Format.duration(walk.durationSeconds))."
    }
}

private struct WalkStatsCard: View {
    let distanceMeters: Double
    let durationSeconds: Double
    let elevationGainMeters: Double

    var body: some View {
        let distance = Format.distanceParts(distanceMeters)
        let time = Format.durationParts(durationSeconds)
        let elevation = Format.elevationParts(elevationGainMeters)
        VStack(spacing: 14) {
            HStack(spacing: 0) {
                StatCell(value: distance.value, unit: distance.unit, label: "Distance", foreground: .mossInk)
                StatCell(value: time.value, unit: time.unit, label: "Time", foreground: .mossInk)
                StatCell(value: elevation.value, unit: elevation.unit, label: "Elevation", foreground: .mossInk)
            }
            if let pace = Format.pace(meters: distanceMeters, seconds: durationSeconds) {
                Text("Average pace \(pace)")
                    .font(.footnote)
                    .foregroundStyle(Color.mossMuted)
            }
        }
        .padding(.vertical, 18)
        .mossCard()
    }
}

private struct WalkNotes: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    let walk: WalkRecord

    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Notes")
                    .font(.headline)
                    .foregroundStyle(Color.mossInk)
                Spacer()
                if isFocused {
                    Button("Done") { isFocused = false }
                        .font(.subheadline.weight(.semibold))
                }
            }
            TextField("What did you notice?", text: $draft, axis: .vertical)
                .lineLimit(3...)
                .focused($isFocused)
                .foregroundStyle(Color.mossInk)
                .padding(14)
                .mossCard(cornerRadius: 16)
        }
        .onAppear { draft = walk.notes }
        .onChange(of: isFocused) { _, focused in
            if !focused { save() }
        }
        .onDisappear(perform: save)
    }

    private func save() {
        guard walk.modelContext != nil, draft != walk.notes else { return }
        walk.notes = draft
        walk.updatedAt = .now
        walk.needsSync = true
        try? context.save()
        Task { await app.sync.syncNow() }
    }
}

private struct WalkPhotoGrid: View {
    let fileNames: [String]
    @State private var selection: PhotoSelection?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Photos")
                .font(.headline)
                .foregroundStyle(Color.mossInk)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                ForEach(fileNames, id: \.self) { fileName in
                    Button { selection = PhotoSelection(id: fileName) } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay { LocalPhotoView(fileName: fileName) }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableCardStyle())
                    .accessibilityLabel("Walk photo")
                }
            }
        }
        .fullScreenCover(item: $selection) { PhotoViewer(fileNames: fileNames, current: $0.id) }
    }
}

private struct PhotoSelection: Identifiable {
    let id: String
}

/// Full-screen photos, swiped between.
private struct PhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let fileNames: [String]
    @State private var current: String

    init(fileNames: [String], current: String) {
        self.fileNames = fileNames
        _current = State(initialValue: current)
    }

    var body: some View {
        TabView(selection: $current) {
            ForEach(fileNames, id: \.self) { fileName in
                FullPhoto(fileName: fileName).tag(fileName)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: fileNames.count > 1 ? .automatic : .never))
        .background(Color.black)
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            HStack {
                CircleIconButton(systemName: "xmark", accessibilityLabel: "Close") { dismiss() }
                Spacer()
                ShareLink(item: PhotoStore.url(for: current)) { CircleIcon(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Share photo")
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
        }
    }
}

private struct FullPhoto: View {
    let fileName: String
    @State private var image: UIImage?

    var body: some View {
        Color.black
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            }
            .task(id: fileName) { image = await PhotoStore.load(fileName, maxPixelSize: 2048) }
            .accessibilityElement()
            .accessibilityLabel("Walk photo")
    }
}
