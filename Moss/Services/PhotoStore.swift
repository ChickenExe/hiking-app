import UIKit

/// Walk photos live as JPEG files in Application Support (SwiftData keeps only the
/// file name), so they are always available offline and excluded from caches.
enum PhotoStore {
    enum PhotoError: Error { case encodingFailed }

    static var directory: URL {
        let url = URL.applicationSupportDirectory.appending(path: "WalkPhotos", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(for fileName: String) -> URL {
        directory.appending(path: fileName, directoryHint: .notDirectory)
    }

    /// Downscales to at most 2048 px, saves as JPEG and returns the file name.
    static func save(_ image: UIImage) throws -> String {
        let resized = image.downscaled(maxDimension: 2048)
        guard let data = resized.jpegData(compressionQuality: 0.82) else { throw PhotoError.encodingFailed }
        let fileName = "\(UUID().uuidString).jpg"
        try data.write(to: url(for: fileName), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return fileName
    }

    /// Decodes a photo off the main thread, no larger than `maxPixelSize` on its longest side.
    static func load(_ fileName: String, maxPixelSize: CGFloat) async -> UIImage? {
        let path = url(for: fileName).path
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let image = UIImage(contentsOfFile: path) else { return nil }
            let scale = min(1, maxPixelSize / max(image.size.width, image.size.height, 1))
            return image.preparingThumbnail(of: CGSize(width: image.size.width * scale, height: image.size.height * scale))
        }.value
    }

    static func delete(fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
    }
}

extension UIImage {
    /// Returns a copy no larger than `maxDimension` on its longest side, with the
    /// orientation baked in.
    func downscaled(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
