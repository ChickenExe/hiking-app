import MapKit
import SwiftUI

/// Presented full screen for the whole walk: the map while walking, then the
/// summary, in one presentation so the transition is seamless.
struct WalkFlowView: View {
    let session: WalkSession

    var body: some View {
        ZStack {
            switch session.phase {
            case .walking:
                ActiveWalkView(session: session)
                    .transition(.opacity)
            case .complete:
                WalkCompleteView(session: session)
                    .transition(.opacity.combined(with: .scale(scale: 1.03)))
            }
        }
        .animation(.easeInOut(duration: 0.4), value: session.phase)
        .preferredColorScheme(.dark)
    }
}

/// The in-walk screen: satellite map, trail, status pill and next discovery.
struct ActiveWalkView: View {
    @Environment(AppModel.self) private var app
    let session: WalkSession

    @State private var camera: MapCameraPosition
    @State private var isFollowing = true
    @State private var showEndDialog = false
    @State private var showCamera = false
    @State private var toastWaypoint: Waypoint?
    @State private var photoError: String?

    init(session: WalkSession) {
        self.session = session
        _camera = State(initialValue: WalkMapView.overview(for: session))
    }

    var body: some View {
        ZStack(alignment: .top) {
            WalkMapView(session: session, camera: $camera, isFollowing: $isFollowing)
                .ignoresSafeArea()

            LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 170)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)

            VStack(spacing: 12) {
                topBar
                StatusPill(session: session)
                if let toastWaypoint {
                    FoundToast(waypoint: toastWaypoint)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
                mapButtons
                NextDiscoveryPanel(
                    session: session,
                    onCamera: { showCamera = true },
                    onFinish: { session.finish() }
                )
            }
        }
        .confirmationDialog("End this walk?", isPresented: $showEndDialog, titleVisibility: .visible) {
            Button("Finish and save") { session.finish() }
            Button("Save for later") {
                session.suspend()
                app.closeWalk()
            }
            Button("Discard walk", role: .destructive) {
                session.discard()
                app.closeWalk()
            }
            Button("Keep walking", role: .cancel) {}
        } message: {
            Text("Finish to see your summary, or save it and pick up where you left off.")
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(
                onImage: { image in
                    do { try session.addPhoto(image) } catch { photoError = "The photo couldn't be saved." }
                },
                onDismiss: { showCamera = false }
            )
            .ignoresSafeArea()
        }
        .alert("Photo not saved", isPresented: Binding(get: { photoError != nil }, set: { if !$0 { photoError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(photoError ?? "")
        }
        .sensoryFeedback(.success, trigger: session.reachedCount)
        .onChange(of: session.lastReachedWaypoint) { _, waypoint in
            guard let waypoint else { return }
            withAnimation(.spring(duration: 0.4)) { toastWaypoint = waypoint }
            Task {
                try? await Task.sleep(for: .seconds(3))
                if toastWaypoint == waypoint {
                    withAnimation(.easeOut(duration: 0.3)) { toastWaypoint = nil }
                }
            }
        }
    }

    private var topBar: some View {
        HStack {
            CircleIconButton(systemName: "xmark", accessibilityLabel: "End walk") {
                showEndDialog = true
            }
            Spacer()
            Text(session.trail.name)
                .font(.headline)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 4)
            Spacer()
            Menu {
                Button(session.isPaused ? "Resume walk" : "Pause walk",
                       systemImage: session.isPaused ? "play.fill" : "pause.fill") {
                    session.togglePause()
                }
                Button("Show whole route", systemImage: "map") {
                    isFollowing = false
                    withAnimation(.easeInOut) { camera = WalkMapView.overview(for: session) }
                }
                Toggle(isOn: Binding(get: { session.isSimulating }, set: { session.setSimulating($0) })) {
                    Label("Simulate walk", systemImage: "figure.walk.motion")
                }
                Divider()
                Button("Finish walk", systemImage: "flag.checkered") {
                    session.finish()
                }
            } label: {
                CircleIcon(systemName: "ellipsis")
            }
            .accessibilityLabel("Walk options")
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var mapButtons: some View {
        if !isFollowing && session.currentLocation != nil {
            HStack {
                Spacer()
                Button {
                    isFollowing = true
                    withAnimation(.easeInOut) { camera = WalkMapView.followCamera(for: session) }
                } label: {
                    CircleIcon(systemName: "location.fill", size: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Follow my location")
            }
            .padding(.horizontal, 18)
            .transition(.opacity)
        }
    }
}

/// "18 min · 1.2 km left", refreshed every second.
private struct StatusPill: View {
    let session: WalkSession

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let status = session.status(at: context.date)
            HStack(spacing: 6) {
                if status.tone == .warning {
                    Image(systemName: "exclamationmark.triangle.fill").font(.caption)
                } else if status.tone == .success {
                    Image(systemName: "flag.checkered").font(.caption)
                }
                Text(status.text)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .foregroundStyle(status.tone == .normal ? Color.white : Color.mossInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background {
                switch status.tone {
                case .normal:
                    Capsule().fill(.black.opacity(0.55)).background(.ultraThinMaterial, in: Capsule())
                case .warning:
                    Capsule().fill(Color.mossAmber)
                case .success:
                    Capsule().fill(Color.mossLime)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: status)
        }
    }
}

/// Brief confirmation when a discovery is reached.
private struct FoundToast: View {
    let waypoint: Waypoint

    var body: some View {
        HStack(spacing: 10) {
            WaypointArtwork(waypoint: waypoint)
                .frame(width: 34, height: 34)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text("Discovery found")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.mossInk.opacity(0.7))
                Text(waypoint.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mossInk)
            }
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.mossInk)
        }
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.mossLime))
        .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
    }
}
