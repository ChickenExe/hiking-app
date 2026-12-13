import SwiftData
import SwiftUI

/// Everything about a trail before walking it: the route, the numbers, what there
/// is to find, and how you've done on it before.
struct TrailDetailView: View {
    @Environment(AppModel.self) private var app
    @Query private var pastWalks: [WalkRecord]
    let trail: Trail

    init(trail: Trail) {
        self.trail = trail
        let trailID = trail.id
        _pastWalks = Query(filter: #Predicate<WalkRecord> { $0.trailID == trailID && $0.isCompleted == true })
    }

    var body: some View {
        let reached = Set(pastWalks.flatMap(\.reachedWaypointIDs))

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                TrailArtwork(trail: trail)
                    .frame(height: 340)

                VStack(alignment: .leading, spacing: 22) {
                    TrailTitle(name: trail.name, region: trail.region)
                    TrailStatsCard(
                        distanceMeters: trail.distanceMeters,
                        minutes: trail.estimatedMinutes,
                        elevationGainMeters: trail.elevationGainMeters,
                        difficulty: trail.difficulty,
                        isLoop: trail.isLoop
                    )
                    if let best = pastWalks.map(\.durationSeconds).min() {
                        TrailHistoryCard(count: pastWalks.count, bestSeconds: best)
                    }
                    Text(trail.displaySummary)
                        .font(.body)
                        .foregroundStyle(Color.mossInk.opacity(0.85))
                    RouteMapCard(trailID: trail.id, title: trail.name, route: trail.route, waypoints: trail.orderedWaypoints, reachedWaypointIDs: reached)
                    OfflineMapRow(trail: trail)
                    if let start = trail.start {
                        DirectionsButton(start: start)
                    }
                    if !trail.waypoints.isEmpty {
                        WaypointList(title: "Along the way", waypoints: trail.orderedWaypoints, reachedWaypointIDs: reached)
                    }
                    SafetyNote()
                }
                .padding(.horizontal, 20)
                .readableWidth()
            }
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.hidden)
        .background(Color.mossPaper)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SaveTrailButton(trail: trail)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("Start walk") { Task { await app.startWalk(trail) } }
                .buttonStyle(LimeCapsuleButtonStyle(fullWidth: true))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .readableWidth()
                .background(Color.mossPaper.opacity(0.95))
        }
    }
}

private struct SaveTrailButton: View {
    @Environment(AppModel.self) private var app
    let trail: Trail

    var body: some View {
        let isSaved = AppSettings.shared.isSaved(trail.id)
        Button(isSaved ? "Remove from saved" : "Save trail", systemImage: isSaved ? "heart.fill" : "heart") {
            app.toggleSaved(trail)
        }
        .sensoryFeedback(.selection, trigger: isSaved)
    }
}

private struct TrailTitle: View {
    let name: String
    let region: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let region {
                Text(region)
                    .font(.subheadline)
                    .foregroundStyle(Color.mossMuted)
            }
            Text(name)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.mossInk)
        }
    }
}

private struct TrailStatsCard: View {
    let distanceMeters: Double
    let minutes: Int
    let elevationGainMeters: Double?
    let difficulty: Difficulty
    let isLoop: Bool

    var body: some View {
        HStack(spacing: 0) {
            stat(Format.distance(distanceMeters), isLoop ? "Loop" : "One way")
            stat(Format.minutes(minutes), "Time")
            if let elevationGainMeters {
                stat(Format.elevation(elevationGainMeters), "Climb")
            }
            stat(difficulty.label, "Level")
        }
        .padding(.vertical, 14)
        .mossCard(cornerRadius: 18)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.mossInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(Color.mossMuted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct TrailHistoryCard: View {
    let count: Int
    let bestSeconds: Double

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.mossInk)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.mossLime))
                .accessibilityHidden(true)
            Text(count == 1 ? "Walked once in \(Format.duration(bestSeconds))" : "Walked \(count) times · best \(Format.duration(bestSeconds))")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.mossInk)
            Spacer(minLength: 0)
        }
        .padding(12)
        .mossCard(cornerRadius: 18)
    }
}

/// Downloads, shows progress for, or removes the trail's offline map.
private struct OfflineMapRow: View {
    @Environment(AppModel.self) private var app
    let trail: Trail
    @State private var error: String?

    var body: some View {
        let maps = app.offlineMaps
        HStack(spacing: 12) {
            Image(systemName: maps.isDownloaded(trail.id) ? "checkmark.icloud" : "arrow.down.circle")
                .font(.system(size: 20))
                .foregroundStyle(Color.mossInk)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Offline map")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mossInk)
                if let progress = maps.progress[trail.id] {
                    ProgressView(value: progress)
                        .tint(Color(hex: 0x6E8B57))
                        .accessibilityLabel("Downloading map")
                } else {
                    Text(maps.isDownloaded(trail.id) ? "Ready to use without signal" : "Keep the map for when there's no signal")
                        .font(.caption)
                        .foregroundStyle(Color.mossMuted)
                }
            }
            Spacer(minLength: 8)
            if maps.progress[trail.id] != nil {
                Button("Cancel") { maps.cancel(trail.id) }
            } else if maps.isDownloaded(trail.id) {
                Button("Remove") { maps.remove(trail.id) }
            } else {
                Button("Download") { Task { await download() } }
            }
        }
        .font(.subheadline.weight(.semibold))
        .padding(12)
        .mossCard(cornerRadius: 18)
        .alert("Map not downloaded", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func download() async {
        do {
            try await app.offlineMaps.download(trail)
        } catch is CancellationError {
            // Stopped by the user.
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct SafetyNote: View {
    var body: some View {
        Text("Level and time come from distance and climb only, not terrain or exposure. Trails change: check for closures and follow signs. Trail data: USGS The National Map.")
            .font(.caption)
            .foregroundStyle(Color.mossMuted)
    }
}

private struct DirectionsButton: View {
    @Environment(\.openURL) private var openURL
    let start: Coordinate

    var body: some View {
        Button {
            if let url = URL(string: "https://maps.apple.com/?daddr=\(start.lat),\(start.lon)") { openURL(url) }
        } label: {
            Label("Directions to the trailhead", systemImage: "arrow.triangle.turn.up.right.diamond")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.mossInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .mossCard(cornerRadius: 24)
        }
        .buttonStyle(PressableCardStyle())
    }
}

/// Discoveries in walking order, ticked once found.
struct WaypointList: View {
    let title: String
    let waypoints: [Waypoint]
    let reachedWaypointIDs: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.mossInk)
            ForEach(waypoints) { waypoint in
                WaypointRow(waypoint: waypoint, isReached: reachedWaypointIDs.contains(waypoint.id))
            }
        }
    }
}

private struct WaypointRow: View {
    let waypoint: Waypoint
    let isReached: Bool

    var body: some View {
        HStack(spacing: 12) {
            WaypointArtwork(waypoint: waypoint)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(waypoint.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mossInk)
                Text(waypoint.detail)
                    .font(.caption)
                    .foregroundStyle(Color.mossMuted)
            }
            Spacer(minLength: 0)
            if isReached {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color.mossInk, Color.mossLime)
                    .font(.system(size: 22))
                    .accessibilityLabel("Found")
            }
        }
        .accessibilityElement(children: .combine)
    }
}
