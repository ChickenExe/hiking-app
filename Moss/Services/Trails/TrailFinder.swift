import Foundation

/// Finds real walking trails around a point in the United States. Everything comes from
/// the USGS National Map: trails published by park agencies, named places, and elevation.
enum TrailFinder {
    enum FinderError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            "Couldn't reach the trail service. Check your connection and try again."
        }
    }

    private static let trailsURL = URL(string: "https://carto.nationalmap.gov/arcgis/rest/services/transportation/MapServer/37/query")!
    /// Landforms, and water features other than streams.
    private static let placeURLs = [5, 7].map {
        URL(string: "https://carto.nationalmap.gov/arcgis/rest/services/geonames/MapServer/\($0)/query")!
    }
    private static let elevationURL = URL(string: "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/getSamples")!
    /// The elevation service answers at most 1000 points per request.
    private static let maxElevationSamples = 960

    /// Trails within about `radius` meters of `center`, closest first. Empty where none are
    /// mapped, including everywhere outside the United States.
    static func trails(near center: Coordinate, radius: Double, region: String?, limit: Int = 30) async throws -> [Trail] {
        // About a kilometer: enough to find trails without sending the exact position.
        let area = Coordinate(lat: (center.lat * 100).rounded() / 100, lon: (center.lon * 100).rounded() / 100)
        let box = box(center: area, radius: radius + 800)
        async let pieces = trailPieces(in: box)
        async let places = places(in: box)
        // Places are a bonus; trails are worth showing without them.
        let (found, stops) = (try await pieces, (try? await places) ?? [])
        let trails = await Task.detached(priority: .userInitiated) {
            Array(TrailBuilder.trails(from: found, places: stops, near: center, region: region).prefix(limit))
        }.value
        try Task.checkCancellation()
        return try await addingElevation(to: trails)
    }

    /// "west,south,east,north", as the services expect.
    static func box(center: Coordinate, radius: Double) -> String {
        let north = Geo.destination(from: center, bearing: 0, meters: radius).lat
        let south = Geo.destination(from: center, bearing: 180, meters: radius).lat
        let east = Geo.destination(from: center, bearing: 90, meters: radius).lon
        let west = Geo.destination(from: center, bearing: 270, meters: radius).lon
        return [west, south, east, north].map { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), $0) }.joined(separator: ",")
    }

    static func trailPieces(in box: String) async throws -> [TrailPiece] {
        struct Properties: Decodable {
            let permanentidentifier: String?
            let name: String?
            let sourceoriginator: String?
            let hikerpedestrian: String?
        }
        let features: [Feature<Properties>] = try await features(
            trailsURL, box: box,
            fields: "permanentidentifier,name,sourceoriginator,hikerpedestrian",
            filter: "name IS NOT NULL"
        )
        return features.flatMap { feature -> [TrailPiece] in
            let isClosedToWalkers = feature.properties.hikerpedestrian?.uppercased().hasPrefix("N") == true
            guard !isClosedToWalkers, let id = feature.properties.permanentidentifier, let name = feature.properties.name else { return [] }
            return (feature.geometry?.lines ?? []).enumerated().map { index, points in
                TrailPiece(id: index == 0 ? id : "\(id)-\(index)", name: name, source: feature.properties.sourceoriginator ?? "", points: points)
            }
        }
    }

    static func places(in box: String) async throws -> [Place] {
        struct Properties: Decodable {
            let gaz_id: Int
            let gaz_name: String?
            let gaz_featureclass: String?
        }
        var places: [Place] = []
        for url in placeURLs {
            let features: [Feature<Properties>] = try await features(url, box: box, fields: "gaz_id,gaz_name,gaz_featureclass", filter: "1=1")
            places += features.compactMap { feature in
                guard let name = feature.properties.gaz_name, let kind = feature.properties.gaz_featureclass,
                      let point = feature.geometry?.lines.first?.first else { return nil }
                return Place(id: "\(feature.properties.gaz_id)", name: name, kind: kind, coordinate: point)
            }
        }
        return places
    }

    // MARK: GeoJSON

    private struct Collection<Properties: Decodable>: Decodable {
        let features: [Feature<Properties>]
    }

    private struct Feature<Properties: Decodable>: Decodable {
        let geometry: Shape?
        let properties: Properties
    }

    /// Any of the GeoJSON geometries the services send, as lines. A point is a line of one.
    private struct Shape: Decodable {
        let lines: [[Coordinate]]

        private enum CodingKeys: String, CodingKey { case type, coordinates }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            func coordinate(_ pair: [Double]) -> Coordinate? {
                pair.count >= 2 ? Coordinate(lat: pair[1], lon: pair[0]) : nil
            }
            switch try container.decode(String.self, forKey: .type) {
            case "Point":
                lines = [[try container.decode([Double].self, forKey: .coordinates)].compactMap(coordinate)]
            case "MultiPoint", "LineString":
                lines = [try container.decode([[Double]].self, forKey: .coordinates).compactMap(coordinate)]
            case "MultiLineString":
                lines = try container.decode([[[Double]]].self, forKey: .coordinates).map { $0.compactMap(coordinate) }
            default:
                lines = []
            }
        }
    }

    private static func features<Properties: Decodable>(_ url: URL, box: String, fields: String, filter: String) async throws -> [Feature<Properties>] {
        let data = try await post(url, form: [
            "geometry": box,
            "geometryType": "esriGeometryEnvelope",
            "inSR": "4326",
            "outSR": "4326",
            "spatialRel": "esriSpatialRelIntersects",
            "where": filter,
            "outFields": fields,
            "geometryPrecision": "6",
            "f": "geojson",
        ], timeout: 30)
        guard let collection = try? JSONDecoder().decode(Collection<Properties>.self, from: data) else { throw FinderError.unavailable }
        return collection.features
    }

    // MARK: Elevation

    /// Looks up elevations a few trails at a time, so each gets plenty of points.
    static func addingElevation(to trails: [Trail]) async throws -> [Trail] {
        let batchSize = 8
        let perTrail = maxElevationSamples / batchSize
        return try await withThrowingTaskGroup(of: (Int, [Trail]).self) { group in
            for start in stride(from: 0, to: trails.count, by: batchSize) {
                let batch = Array(trails[start..<min(start + batchSize, trails.count)])
                group.addTask {
                    let points = batch.flatMap { TrailBuilder.samples(along: $0.route, count: perTrail) }
                    // Trails are still useful without elevations.
                    guard let elevations = try? await elevations(at: points) else { return (start, batch) }
                    return (start, batch.enumerated().map { index, trail in
                        let known = elevations[(index * perTrail)..<((index + 1) * perTrail)].compactMap { $0 }
                        // A trail partly outside the data would get a misleading number.
                        return known.count == perTrail ? TrailBuilder.apply(elevations: known, to: trail) : trail
                    })
                }
            }
            var batches: [(Int, [Trail])] = []
            for try await batch in group { batches.append(batch) }
            try Task.checkCancellation()
            return batches.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
    }

    /// Meters above sea level for each point; nil where there is no data.
    static func elevations(at points: [Coordinate]) async throws -> [Double?] {
        struct Response: Decodable {
            struct Sample: Decodable {
                let locationId: Int
                let value: String
            }
            let samples: [Sample]
        }
        struct Geometry: Encodable {
            struct Reference: Encodable { let wkid = 4326 }
            let points: [[Double]]
            let spatialReference = Reference()
        }
        let geometry = try JSONEncoder().encode(Geometry(points: points.map { [$0.lon, $0.lat] }))
        let data = try await post(elevationURL, form: [
            "geometry": String(decoding: geometry, as: UTF8.self),
            "geometryType": "esriGeometryMultipoint",
            "returnFirstValueOnly": "true",
            "f": "json",
        ], timeout: 30)
        var result = [Double?](repeating: nil, count: points.count)
        for sample in try JSONDecoder().decode(Response.self, from: data).samples where result.indices.contains(sample.locationId) {
            result[sample.locationId] = Double(sample.value)
        }
        return result
    }

    private static func post(_ url: URL, form: [String: String], timeout: TimeInterval) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("MOSS-hiking-app/1.0", forHTTPHeaderField: "User-Agent")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = Data(form.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").utf8)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else { throw FinderError.unavailable }
            return data
        } catch {
            throw Task.isCancelled ? CancellationError() : FinderError.unavailable
        }
    }
}
