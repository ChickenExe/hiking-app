import MapKit
import UIKit

/// Draws USGS tiles, from the phone when they've been downloaded. Zooming past the
/// closest level enlarges it instead of going blank.
final class StoredTileOverlay: MKTileOverlay {
    let source: TileSource
    /// Only draw downloaded tiles, leaving the map underneath everywhere else.
    let storedOnly: Bool

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 20_000_000, diskCapacity: 100_000_000)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    init(source: TileSource, storedOnly: Bool) {
        self.source = source
        self.storedOnly = storedOnly
        super.init(urlTemplate: nil)
        canReplaceMapContent = !storedOnly
        maximumZ = 20
        tileSize = CGSize(width: 256, height: 256)
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let tile = MapTile(z: path.z, x: path.x, y: path.y)
        guard path.z > TileSource.maxZoom else {
            load(tile, result: result)
            return
        }
        let (parent, x, y, size) = tile.ancestor(path.z - TileSource.maxZoom)
        load(parent) { data, error in
            guard let data, let image = UIImage(data: data) else {
                result(nil, error)
                return
            }
            let side = 256.0
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let part = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).jpegData(withCompressionQuality: 0.85) { _ in
                image.draw(in: CGRect(x: -x / size * side, y: -y / size * side, width: side / size, height: side / size))
            }
            result(part, nil)
        }
    }

    private func load(_ tile: MapTile, result: @escaping (Data?, Error?) -> Void) {
        if let data = try? Data(contentsOf: source.file(tile)) {
            result(data, nil)
            return
        }
        guard !storedOnly else {
            result(nil, URLError(.resourceUnavailable))
            return
        }
        Self.session.dataTask(with: source.url(tile)) { data, response, error in
            let isTile = (response as? HTTPURLResponse)?.statusCode == 200
            result(isTile ? data : nil, isTile ? nil : error ?? URLError(.resourceUnavailable))
        }.resume()
    }
}
