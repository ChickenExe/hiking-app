import CoreLocation
import SwiftData
import SwiftUI

/// Home: featured trail plus trails near you.
struct ExploreView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WalkRecord> { $0.isCompleted == false }, sort: \WalkRecord.startedAt, order: .reverse)
    private var unfinishedWalks: [WalkRecord]

    @State private var path = NavigationPath()
    @State private var showsReminder = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header

                    if app.activeWalk == nil, let walk = unfinishedWalks.first(where: { $0.modelContext != nil }), let trail = app.trails.trail(id: walk.trailID) {
                        ResumeWalkCard(
                            walk: walk,
                            onResume: { app.resumeWalk(walk, on: trail) },
                            onDiscard: { walk.deleteWithPhotos(in: context) }
                        )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Explore")
                            .font(.subheadline)
                            .foregroundStyle(Color.mossMuted)
                        Text("Walks made for noticing")
                            .font(.system(size: 27, weight: .semibold))
                            .foregroundStyle(Color.mossInk)
                    }

                    if let featured = app.trails.featured(near: app.location.lastLocation) {
                        FeaturedTrailCard(
                            trail: featured,
                            onOpen: { path.append(featured) },
                            onStart: { Task { await app.startWalk(featured) } }
                        )
                    }

                    nearYou
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
                .readableWidth()
            }
            .scrollIndicators(.hidden)
            .background(Color.mossPaper)
            .refreshable { await app.sync.syncNow() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Trail.self) { trail in
                TrailDetailView(trail: trail)
            }
            .navigationDestination(for: ExploreRoute.self) { route in
                switch route {
                case .allTrails: TrailListView()
                case .findTrails: FindTrailsView()
                }
            }
            .sheet(isPresented: $showsReminder) { ReminderSheet() }
            .task { app.location.refreshCurrentLocation() }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text("MOSS")
                .font(.system(size: 24, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(Color.mossInk)
            Spacer()
            Button {
                showsReminder = true
            } label: {
                Image(systemName: AppSettings.shared.reminder.isOn ? "bell.badge" : "bell")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Color.mossInk)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Walk reminder")
            Button {
                app.selectedTab = .profile
            } label: {
                AvatarView(size: 38)
            }
            .accessibilityLabel("Profile")
        }
        .padding(.top, 8)
    }

    private var nearYou: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Near you")
                    .font(.headline)
                    .foregroundStyle(Color.mossInk)
                Spacer()
                NavigationLink(value: ExploreRoute.allTrails) {
                    Text("View all")
                        .font(.footnote)
                        .foregroundStyle(Color.mossMuted)
                }
            }
            NavigationLink(value: ExploreRoute.findTrails) { FindTrailsCard() }
                .buttonStyle(PressableCardStyle())
            ForEach(app.trails.nearby(from: app.location.lastLocation).prefix(8)) { trail in
                Button {
                    path.append(trail)
                } label: {
                    TrailRow(trail: trail, walker: app.location.lastLocation)
                }
                .buttonStyle(PressableCardStyle())
            }
        }
    }
}

enum ExploreRoute: Hashable {
    case allTrails, findTrails
}

struct AvatarView: View {
    var size: CGFloat

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: [Color(hex: 0xC9D9A8), Color(hex: 0x6E8B57)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(.white.opacity(0.95))
            }
    }
}

struct FeaturedTrailCard: View {
    let trail: Trail
    let onOpen: () -> Void
    let onStart: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            TrailArtwork(trail: trail)
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(trail.name)
                        .font(.title3.weight(.semibold))
                    Text(trail.metaLine)
                        .font(.footnote)
                        .opacity(0.85)
                }
                .foregroundStyle(.white)
                Spacer()
                Button("Start walk", action: onStart)
                    .buttonStyle(LimeCapsuleButtonStyle())
            }
            .padding(18)
        }
        .frame(height: 320)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(trail.name), \(trail.metaLine)")
    }
}

private struct FindTrailsCard: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "map")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.mossInk)
                .frame(width: 46, height: 46)
                .background(Circle().fill(Color.mossLime))
            VStack(alignment: .leading, spacing: 3) {
                Text("Find trails")
                    .font(.headline)
                    .foregroundStyle(Color.mossInk)
                Text("Search near you or anywhere in the US")
                    .font(.footnote)
                    .foregroundStyle(Color.mossMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .mossCard()
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct TrailRow: View {
    let trail: Trail
    /// Shows how far away the trail starts, when known.
    var walker: CLLocation?

    var body: some View {
        HStack(spacing: 14) {
            TrailArtwork(trail: trail)
                .frame(width: 108, height: 78)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                Text(trail.name)
                    .font(.headline)
                    .foregroundStyle(Color.mossInk)
                Text(trail.shortMetaLine)
                    .font(.subheadline)
                    .foregroundStyle(Color.mossMuted)
                if let walker, let start = trail.start {
                    let here = Coordinate(lat: walker.coordinate.latitude, lon: walker.coordinate.longitude)
                    Text("\(Format.distance(Geo.distance(here, start))) away")
                        .font(.footnote)
                        .foregroundStyle(Color.mossMuted)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.mossInk)
                .padding(.trailing, 6)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.mossHairline, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct ResumeWalkCard: View {
    let walk: WalkRecord
    let onResume: () -> Void
    let onDiscard: () -> Void

    @State private var confirmsDiscard = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "figure.hiking")
                    .foregroundStyle(Color.mossInk)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.mossLime))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Walk in progress")
                        .font(.subheadline.weight(.semibold))
                    Text("\(walk.trailName) · started \(walk.startedAt.formatted(date: .omitted, time: .shortened)) · \(Format.distance(walk.distanceMeters))")
                        .font(.caption)
                        .foregroundStyle(Color.mossMuted)
                }
            }
            HStack(spacing: 10) {
                Button("Resume", action: onResume)
                    .buttonStyle(LimeCapsuleButtonStyle(fullWidth: true))
                Button("Discard", role: .destructive) { confirmsDiscard = true }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .alert("Discard this walk?", isPresented: $confirmsDiscard) {
                        Button("Discard", role: .destructive, action: onDiscard)
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("The walk so far and its photos will be deleted.")
                    }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.mossHairline, lineWidth: 1))
    }
}
