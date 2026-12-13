import Foundation

/// A map tile in the standard web scheme: `x` from the west, `y` from the north.
struct MapTile: Hashable, Codable, Sendable {
    var z: Int
    var x: Int
    var y: Int

    init(z: Int, x: Int, y: Int) {
        self.z = z
        self.x = x
        self.y = y
    }

    init(containing coordinate: Coordinate, z: Int) {
        let n = pow(2, Double(z))
        let lat = coordinate.lat * .pi / 180
        self.z = z
        x = Int(((coordinate.lon + 180) / 360 * n).rounded(.down))
        y = Int(((1 - asinh(tan(lat)) / .pi) / 2 * n).rounded(.down))
    }

    /// The tile `levels` zoom levels out that contains this one, and which part of it
    /// this tile is: a square of `size` at (`x`, `y`), as fractions of the parent.
    func ancestor(_ levels: Int) -> (tile: MapTile, x: Double, y: Double, size: Double) {
        let scale = 1 << levels
        return (
            MapTile(z: z - levels, x: x / scale, y: y / scale),
            Double(x % scale) / Double(scale),
            Double(y % scale) / Double(scale),
            1 / Double(scale)
        )
    }

    /// Every tile along a route, with its neighbours, at each zoom level.
    static func covering(_ route: [Coordinate], zooms: ClosedRange<Int>) -> Set<MapTile> {
        let geometry = RouteGeometry(points: route)
        // Closer together than the smallest tile is wide, so none is stepped over.
        let steps = max(1, Int(geometry.length / 150))
        let points = (0...steps).map { geometry.coordinate(at: geometry.length * Double($0) / Double(steps)) }
        var tiles = Set<MapTile>()
        for z in zooms {
            let limit = (1 << z) - 1
            for center in Set(points.map({ MapTile(containing: $0, z: z) })) {
                for x in max(0, center.x - 1)...min(limit, center.x + 1) {
                    for y in max(0, center.y - 1)...min(limit, center.y + 1) {
                        tiles.insert(MapTile(z: z, x: x, y: y))
                    }
                }
            }
        }
        return tiles
    }
}

/// USGS National Map tiles. They're in the public domain, so unlike Apple's they may be
/// kept on the phone. United States only.
enum TileSource: String, CaseIterable, Codable, Sendable {
    case topo = "USGSTopo"
    case imagery = "USGSImageryOnly"

    /// The closest zoom level the service has.
    static let maxZoom = 16

    func url(_ tile: MapTile) -> URL {
        URL(string: "https://basemap.nationalmap.gov/arcgis/rest/services/\(rawValue)/MapServer/tile/\(tile.z)/\(tile.y)/\(tile.x)")!
    }

    /// Where a downloaded tile is kept. Application Support, so iOS never clears it.
    func file(_ tile: MapTile) -> URL {
        Self.directory.appending(path: "\(rawValue)/\(tile.z)/\(tile.x)/\(tile.y).jpg", directoryHint: .notDirectory)
    }

    static let directory = URL.applicationSupportDirectory.appending(path: "MapTiles", directoryHint: .isDirectory)
}
