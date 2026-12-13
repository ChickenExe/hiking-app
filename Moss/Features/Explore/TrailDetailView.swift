import SwiftUI

/// Minimal trail detail so every trail can be started. To be fully designed with
/// the next batch of screens.
struct TrailDetailView: View {
    @Environment(AppModel.self) private var app
    let trail: Trail

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                TrailArtwork(trail: trail)
                    .frame(height: 340)

                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let region = trail.region {
                            Text(region)
                                .font(.subheadline)
                                .foregroundStyle(Color.mossMuted)
                        }
                        Text(trail.name)
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(Color.mossInk)
                    }

                    HStack(spacing: 0) {
                        stat(Format.distance(trail.distanceMeters), "Distance")
                        stat(Format.minutes(trail.estimatedMinutes), "Time")
                        stat("\(Int(trail.elevationGainMeters)) m", "Elevation")
                        stat(trail.difficulty.label, "Level")
                    }
                    .padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.mossHairline))

                    Text(trail.summary)
                        .font(.body)
                        .foregroundStyle(Color.mossInk.opacity(0.85))

                    if !trail.waypoints.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Along the way")
                                .font(.headline)
                            ForEach(trail.orderedWaypoints) { waypoint in
                                HStack(spacing: 12) {
                                    WaypointArtwork(waypoint: waypoint)
                                        .frame(width: 48, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(waypoint.title).font(.subheadline.weight(.semibold))
                                        Text(waypoint.detail).font(.caption).foregroundStyle(Color.mossMuted)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 110)
        }
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.hidden)
        .background(Color.mossPaper)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button("Start walk") { Task { await app.startWalk(trail) } }
                .buttonStyle(LimeCapsuleButtonStyle(fullWidth: true))
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color.mossPaper.opacity(0.95))
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mossInk)
            Text(label).font(.caption).foregroundStyle(Color.mossMuted)
        }
        .frame(maxWidth: .infinity)
    }
}
