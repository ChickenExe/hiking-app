import SwiftData
import SwiftUI

/// "Walk complete" summary shown after finishing a walk.
struct WalkCompleteView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    let session: WalkSession

    @State private var highlight: WalkHighlight = .newTrail
    @State private var showsAllDiscoveries = false

    private var record: WalkRecord { session.record }
    private var trail: Trail { session.trail }

    var body: some View {
        ZStack(alignment: .top) {
            Color.mossForest.ignoresSafeArea()

            hero

            ScrollView {
                VStack(spacing: 26) {
                    topBar
                    header
                    statsCard
                    discoveriesSection
                    highlightCard
                    actions
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .readableWidth()
            }
            .scrollIndicators(.hidden)
        }
        .task { highlight = WalkHighlight.compute(for: record, in: context) }
    }

    // MARK: Sections

    private var hero: some View {
        TrailArtwork(trail: trail)
            .frame(height: 380)
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: Color.mossForest.opacity(0.15), location: 0),
                        .init(color: Color.mossForest.opacity(0.55), location: 0.55),
                        .init(color: Color.mossForest, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
    }

    private var topBar: some View {
        HStack {
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close") {
                app.closeWalk()
            }
            Spacer()
            ShareLink(item: shareText, subject: Text("\(trail.name) walk")) {
                CircleIcon(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel("Share walk")
        }
        .padding(.top, 4)
    }

    private var header: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.mossLime)
                .frame(width: 66, height: 66)
                .overlay(Circle().stroke(Color.mossLime, lineWidth: 2.5))
                .padding(.top, 34)
            VStack(spacing: 6) {
                Text("Walk complete")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
    }

    private var statsCard: some View {
        let distance = Format.distanceParts(record.distanceMeters)
        let time = Format.durationParts(record.durationSeconds)
        let elevation = Format.elevationParts(record.elevationGainMeters)
        return HStack(spacing: 0) {
            StatCell(value: distance.value, unit: distance.unit, label: "Distance")
            divider
            StatCell(value: time.value, unit: time.unit, label: "Time")
            divider
            StatCell(value: elevation.value, unit: elevation.unit, label: "Elevation")
        }
        .padding(.vertical, 18)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 1))
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 40)
    }

    private var discoveriesSection: some View {
        let items = discoveryItems
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Your discoveries")
                .font(.headline)
                .foregroundStyle(.white)
            if items.isEmpty {
                Text("No discoveries this time. They'll be waiting on your next walk.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    let visible = items.count > 4 && !showsAllDiscoveries ? Array(items.prefix(3)) : items
                    ForEach(visible) { item in
                        DiscoveryTile(item: item)
                    }
                    if items.count > 4 && !showsAllDiscoveries {
                        Button {
                            withAnimation { showsAllDiscoveries = true }
                        } label: {
                            MoreTile(count: items.count - 3)
                        }
                        .buttonStyle(PressableCardStyle())
                        .accessibilityLabel("Show \(items.count - 3) more discoveries")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var highlightCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(highlight.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
            HStack(spacing: 12) {
                TrailArtwork(trail: trail)
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(trail.name)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(highlight.detail(trailName: trail.name))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                TagPill(text: "Added to journal")
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.mossForestRaised))
    }

    private var actions: some View {
        VStack(spacing: 14) {
            Button("View in journal") { app.closeWalk(openJournal: true) }
                .buttonStyle(CreamCapsuleButtonStyle())
            Button("Done") { app.closeWalk() }
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.mossLime)
                .padding(.vertical, 6)
        }
        .padding(.top, 4)
    }

    // MARK: Data

    private var subtitle: String {
        let day = record.startedAt.formatted(.dateTime.weekday(.wide))
        let time = record.startedAt.formatted(date: .omitted, time: .shortened)
        return "\(trail.name) · \(day), \(time)"
    }

    /// Photos first (newest last), then discoveries reached without a photo.
    private var discoveryItems: [DiscoveryItem] {
        let photos = record.sortedPhotos
        var items = photos.map { DiscoveryItem.photo(id: $0.id.uuidString, fileName: $0.fileName) }
        let photographed = Set(photos.compactMap(\.waypointID))
        for waypoint in session.waypoints where session.reachedWaypointIDs.contains(waypoint.id) && !photographed.contains(waypoint.id) {
            items.append(.waypoint(waypoint))
        }
        return items
    }

    private var shareText: String {
        let found = session.waypoints.isEmpty ? "" : ", \(session.reachedCount) of \(session.waypoints.count) discoveries"
        return "I walked \(trail.name) with MOSS: \(Format.distance(record.distanceMeters)) in \(Format.duration(record.durationSeconds))\(found)."
    }
}

// MARK: - Pieces

struct StatCell: View {
    let value: String
    let unit: String
    let label: String
    var foreground: Color = .white

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 26, weight: .semibold))
                    .monospacedDigit()
                Text(unit)
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(foreground)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(foreground.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

enum DiscoveryItem: Identifiable {
    case photo(id: String, fileName: String)
    case waypoint(Waypoint)

    var id: String {
        switch self {
        case .photo(let id, _): "photo-\(id)"
        case .waypoint(let waypoint): "waypoint-\(waypoint.id)"
        }
    }
}

private struct DiscoveryTile: View {
    let item: DiscoveryItem

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                switch item {
                case .photo(_, let fileName):
                    LocalPhotoView(fileName: fileName)
                case .waypoint(let waypoint):
                    WaypointArtwork(waypoint: waypoint)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct MoreTile: View {
    let count: Int

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.mossForestRaised)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                VStack(spacing: 0) {
                    Text("+\(count)").font(.headline)
                    Text("more").font(.subheadline)
                }
                .foregroundStyle(.white)
            }
    }
}

/// The highlight card: first time on this trail, a personal best, or a repeat walk.
enum WalkHighlight: Equatable {
    case newTrail
    case personalBest(secondsFaster: Double)
    case repeatWalk(count: Int)

    var label: String {
        switch self {
        case .newTrail: "New trail"
        case .personalBest: "Personal best"
        case .repeatWalk: "Trail logged"
        }
    }

    func detail(trailName: String) -> String {
        switch self {
        case .newTrail:
            "Your first time on \(trailName)"
        case .personalBest(let seconds):
            "\(Format.duration(max(seconds, 60))) faster than your best"
        case .repeatWalk(let count):
            "You've walked it \(count) times"
        }
    }

    @MainActor
    static func compute(for record: WalkRecord, in context: ModelContext) -> WalkHighlight {
        let trailID = record.trailID
        let recordID = record.id
        let descriptor = FetchDescriptor<WalkRecord>(
            predicate: #Predicate { $0.trailID == trailID && $0.isCompleted == true && $0.id != recordID }
        )
        let previous = (try? context.fetch(descriptor)) ?? []
        guard !previous.isEmpty else { return .newTrail }
        if let best = previous.map(\.durationSeconds).min(), record.durationSeconds < best {
            return .personalBest(secondsFaster: best - record.durationSeconds)
        }
        return .repeatWalk(count: previous.count + 1)
    }
}
