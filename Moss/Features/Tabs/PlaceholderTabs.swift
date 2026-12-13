import SwiftData
import SwiftUI

// Interim screens for the tabs outside the first mock. Each will be replaced by a
// designed screen in the next iteration.

struct DiscoverView: View {
    var body: some View {
        ComingSoonView(
            title: "Discover",
            systemImage: "leaf",
            message: "Curated walks, seasonal picks and new trails will live here."
        )
    }
}

/// Interim journal: lists completed walks so "View in journal" lands somewhere real.
struct JournalView: View {
    @Query(filter: #Predicate<WalkRecord> { $0.isCompleted == true }, sort: \WalkRecord.startedAt, order: .reverse)
    private var walks: [WalkRecord]

    var body: some View {
        NavigationStack {
            Group {
                if walks.isEmpty {
                    ComingSoonView(
                        title: "Your journal",
                        systemImage: "book",
                        message: "Finished walks, photos and discoveries will be collected here."
                    )
                } else {
                    List(walks) { walk in
                        HStack(spacing: 12) {
                            if let photo = walk.sortedPhotos.first {
                                LocalPhotoView(fileName: photo.fileName, maxPixelSize: 200)
                                    .frame(width: 52, height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            } else {
                                ForestPlaceholder(seed: walk.trailID)
                                    .frame(width: 52, height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(walk.trailName).font(.headline)
                                Text("\(walk.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(Format.distance(walk.distanceMeters)) · \(Format.duration(walk.durationSeconds))")
                                    .font(.caption)
                                    .foregroundStyle(Color.mossMuted)
                            }
                            Spacer()
                            if walk.needsSync {
                                Image(systemName: "icloud.slash")
                                    .font(.caption)
                                    .foregroundStyle(Color.mossMuted)
                                    .accessibilityLabel("Not synced yet")
                            }
                        }
                        .listRowBackground(Color.white)
                    }
                    .scrollContentBackground(.hidden)
                    .background(Color.mossPaper)
                }
            }
            .navigationTitle("Journal")
        }
    }
}

/// Interim profile: shows backend sync status.
struct ProfileView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AvatarView(size: 54)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Walker").font(.headline)
                            Text("Accounts and settings are coming next")
                                .font(.caption)
                                .foregroundStyle(Color.mossMuted)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Sync") {
                    LabeledContent("Status", value: app.sync.statusDescription)
                    if let last = app.sync.lastSyncedAt {
                        LabeledContent("Last synced", value: last.formatted(.relative(presentation: .named)))
                    }
                    LabeledContent("Trail catalog", value: app.trails.source == .cached ? "Downloaded" : "Built-in")
                    if app.sync.isConfigured {
                        Button("Sync now") { Task { await app.sync.syncNow() } }
                    }
                }
            }
            .navigationTitle("Profile")
        }
    }
}
