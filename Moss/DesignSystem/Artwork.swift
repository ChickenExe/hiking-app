import SwiftUI
import UIKit

/// Image for a trail or waypoint. Resolution order:
/// 1. a bundled asset (`imageName`), so you can drop real photos into Assets.xcassets;
/// 2. a remote image (`imageURL`), cached on disk so it still shows offline;
/// 3. the generated placeholder.
///
/// Always fills the frame it is given and clips to it.
struct ArtworkImage<Placeholder: View>: View {
    let imageName: String?
    let imageURL: String?
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var remoteImage: UIImage?

    private var bundledImage: UIImage? {
        guard let imageName, !imageName.isEmpty else { return nil }
        return UIImage(named: imageName)
    }

    var body: some View {
        Color.clear
            .overlay {
                if let image = bundledImage ?? remoteImage {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    placeholder()
                }
            }
            .clipped()
            .task(id: imageURL) {
                guard bundledImage == nil, let imageURL, let url = URL(string: imageURL) else { return }
                remoteImage = await ImageDiskCache.shared.image(for: url)
            }
    }
}

struct TrailArtwork: View {
    let trail: Trail

    var body: some View {
        ArtworkImage(imageName: trail.imageName, imageURL: trail.imageURL) {
            ForestPlaceholder(seed: trail.id)
        }
        .accessibilityHidden(true)
    }
}

struct WaypointArtwork: View {
    let waypoint: Waypoint

    var body: some View {
        ArtworkImage(imageName: waypoint.imageName, imageURL: waypoint.imageURL) {
            ZStack {
                ForestPlaceholder(seed: waypoint.id, showsTrees: false)
                Image(systemName: waypoint.symbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A photo taken during a walk, loaded as a thumbnail off the main thread.
struct LocalPhotoView: View {
    let fileName: String
    var maxPixelSize: CGFloat = 600

    @State private var image: UIImage?

    var body: some View {
        Color.mossForestRaised
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: fileName) {
                let url = PhotoStore.url(for: fileName)
                let size = CGSize(width: maxPixelSize, height: maxPixelSize)
                image = await Task.detached(priority: .userInitiated) {
                    UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: size)
                }.value
            }
    }
}

/// Generated stand-in for missing photos: layered forest silhouettes in a gradient,
/// deterministic per `seed` so a trail always looks the same.
struct ForestPlaceholder: View {
    let seed: String
    var showsTrees = true

    private static let palettes: [[Color]] = [
        [Color(hex: 0x9DB58A), Color(hex: 0x4E6B3F), Color(hex: 0x223620)],
        [Color(hex: 0xB4C79A), Color(hex: 0x5D7A48), Color(hex: 0x2A3F24)],
        [Color(hex: 0x8FB39A), Color(hex: 0x3F6650), Color(hex: 0x1D3326)],
        [Color(hex: 0xA9BF8C), Color(hex: 0x52703A), Color(hex: 0x26391C)],
    ]

    private var stableHash: UInt64 {
        // String.hashValue changes between launches; FNV-1a does not.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in seed.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return hash
    }

    var body: some View {
        let palette = Self.palettes[Int(stableHash % UInt64(Self.palettes.count))]
        ZStack {
            LinearGradient(colors: palette, startPoint: .top, endPoint: .bottom)
            if showsTrees {
                Canvas { context, size in
                    var rng = SplitMix64(seed: stableHash)
                    for layer in 0..<3 {
                        let depth = Double(layer) / 2
                        let baseline = size.height * (0.62 + 0.16 * depth)
                        let treeColor = Color(hex: 0x14240F, opacity: 0.30 + 0.30 * depth)
                        let count = 6 + layer * 3
                        for i in 0..<count {
                            let x = size.width * (Double(i) + rng.unit()) / Double(count)
                            let height = size.height * (0.30 + 0.25 * rng.unit()) * (0.7 + 0.5 * depth)
                            let width = height * (0.32 + 0.1 * rng.unit())
                            context.fill(Self.pine(x: x, baseline: baseline, width: width, height: height), with: .color(treeColor))
                        }
                        context.fill(
                            Path(CGRect(x: 0, y: baseline - 1, width: size.width, height: size.height - baseline + 1)),
                            with: .color(treeColor)
                        )
                    }
                }
                LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center)
            }
        }
    }

    /// A three-tier pine silhouette.
    private static func pine(x: Double, baseline: Double, width: Double, height: Double) -> Path {
        var path = Path()
        for tier in 0..<3 {
            let t = Double(tier)
            let top = baseline - height + height * 0.22 * t
            let bottom = baseline - height * 0.38 + height * 0.19 * t
            let half = width * (0.30 + 0.12 * t)
            path.move(to: CGPoint(x: x, y: top))
            path.addLine(to: CGPoint(x: x + half, y: bottom))
            path.addLine(to: CGPoint(x: x - half, y: bottom))
            path.closeSubpath()
        }
        path.addRect(CGRect(x: x - width * 0.04, y: baseline - height * 0.2, width: width * 0.08, height: height * 0.2))
        return path
    }
}

/// Small deterministic RNG for placeholder art.
struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// Uniform in 0..<1.
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }
}
