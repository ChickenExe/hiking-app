import Foundation
import Observation

enum UnitSystem: String, CaseIterable, Identifiable, Sendable {
    case metric, imperial

    var id: String { rawValue }

    var label: String {
        switch self {
        case .metric: "Kilometers"
        case .imperial: "Miles"
        }
    }
}

enum MapLayer: String, CaseIterable, Identifiable, Sendable {
    case satellite, topo

    var id: String { rawValue }

    var label: String {
        switch self {
        case .satellite: "Satellite"
        case .topo: "Topographic"
        }
    }
}

/// The weekly walk reminder: a weekday (1 = Sunday, as in `Calendar`) and a time.
struct WalkReminder: Codable, Equatable, Sendable {
    var isOn = false
    var weekday = 7
    var hour = 9
    var minute = 0
}

/// The user's preferences, kept in UserDefaults.
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    var name: String {
        didSet { defaults.set(name, forKey: Key.name) }
    }
    var units: UnitSystem {
        didSet { defaults.set(units.rawValue, forKey: Key.units) }
    }
    var mapLayer: MapLayer {
        didSet { defaults.set(mapLayer.rawValue, forKey: Key.mapLayer) }
    }
    /// False until the first-launch introduction is finished.
    var hasOnboarded: Bool {
        didSet { defaults.set(hasOnboarded, forKey: Key.hasOnboarded) }
    }
    var reminder: WalkReminder {
        didSet { defaults.set(try? JSONEncoder().encode(reminder), forKey: Key.reminder) }
    }
    private(set) var savedTrailIDs: Set<String> {
        didSet { defaults.set(savedTrailIDs.sorted(), forKey: Key.savedTrails) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Key {
        static let name = "settings.name"
        static let units = "settings.units"
        static let reminder = "settings.reminder"
        static let mapLayer = "settings.mapLayer"
        static let hasOnboarded = "settings.hasOnboarded"
        static let savedTrails = "settings.savedTrails"
    }

    init(defaults: UserDefaults = .standard, locale: Locale = .current) {
        self.defaults = defaults
        name = defaults.string(forKey: Key.name) ?? ""
        units = defaults.string(forKey: Key.units).flatMap(UnitSystem.init(rawValue:))
            ?? (locale.measurementSystem == .metric ? .metric : .imperial)
        mapLayer = defaults.string(forKey: Key.mapLayer).flatMap(MapLayer.init(rawValue:)) ?? .satellite
        hasOnboarded = defaults.bool(forKey: Key.hasOnboarded)
        reminder = defaults.data(forKey: Key.reminder)
            .flatMap { try? JSONDecoder().decode(WalkReminder.self, from: $0) } ?? WalkReminder()
        savedTrailIDs = Set(defaults.stringArray(forKey: Key.savedTrails) ?? [])
    }

    func isSaved(_ trailID: String) -> Bool { savedTrailIDs.contains(trailID) }

    func toggleSaved(_ trailID: String) {
        if savedTrailIDs.contains(trailID) {
            savedTrailIDs.remove(trailID)
        } else {
            savedTrailIDs.insert(trailID)
        }
    }
}
