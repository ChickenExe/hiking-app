import SwiftUI

/// Bottom panel over the map: the next discovery, the camera, and progress.
struct NextDiscoveryPanel: View {
    let session: WalkSession
    let onCamera: () -> Void
    let onFinish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Capsule()
                .fill(.white.opacity(0.3))
                .frame(width: 38, height: 5)
                .frame(maxWidth: .infinity)

            if session.hasReachedEnd {
                finishRow
            } else if let next = session.nextWaypoint {
                Text("Next discovery")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                discoveryRow(next)
            } else {
                Text("All discoveries found")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                allFoundRow
            }

            if !session.waypoints.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(session.reachedCount) of \(session.waypoints.count) discoveries")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                    SegmentedProgressBar(total: session.waypoints.count, filled: session.reachedCount)
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                .fill(Color.mossForest.opacity(0.97))
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                        .stroke(.white.opacity(0.08), lineWidth: 1)
                }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func discoveryRow(_ waypoint: Waypoint) -> some View {
        HStack(spacing: 14) {
            WaypointArtwork(waypoint: waypoint)
                .frame(width: 66, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(waypoint.prompt)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(detailLine(for: waypoint))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            cameraButton
        }
    }

    private var allFoundRow: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(Color.mossInk)
                .frame(width: 66, height: 66)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.mossLime))
            VStack(alignment: .leading, spacing: 4) {
                Text("Keep following the route")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("\(Format.distance(session.remainingMeters)) to the finish")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: 8)
            cameraButton
        }
    }

    private var finishRow: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You made it to the end of \(session.trail.name)")
                .font(.headline)
                .foregroundStyle(.white)
            HStack(spacing: 12) {
                Button("Finish walk", action: onFinish)
                    .buttonStyle(LimeCapsuleButtonStyle(fullWidth: true))
                cameraButton
            }
        }
    }

    private var cameraButton: some View {
        Button(action: onCamera) {
            Image(systemName: "camera")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(Color.mossInk)
                .frame(width: 58, height: 58)
                .background(Circle().fill(Color.mossLime))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityLabel("Take a photo")
    }

    private func detailLine(for waypoint: Waypoint) -> String {
        guard let distance = session.distanceToNextWaypoint else { return waypoint.detail }
        return "\(waypoint.detail) · \(Format.distance(distance))"
    }
}
