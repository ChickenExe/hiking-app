import Foundation

/// Display formatting for distances and durations, in the units chosen in Profile.
/// Views that call these re-render when the setting changes.
@MainActor
enum Format {
    static var units: UnitSystem { AppSettings.shared.units }

    /// "80 m", "1.2 km" or "250 ft", "0.8 mi".
    static func distance(_ meters: Double) -> String {
        let parts = distanceParts(meters)
        return "\(parts.value) \(parts.unit)"
    }

    static func distanceParts(_ meters: Double) -> (value: String, unit: String) {
        distanceParts(meters, units: units)
    }

    nonisolated static func distanceParts(_ meters: Double, units: UnitSystem) -> (value: String, unit: String) {
        let m = max(0, meters)
        switch units {
        case .metric:
            let rounded = m < 100 ? (m / 5).rounded() * 5 : (m / 10).rounded() * 10
            if rounded < 1000 { return ("\(Int(rounded))", "m") }
            return (String(format: "%.1f", m / 1000), "km")
        case .imperial:
            let miles = m / 1609.344
            if miles < 0.1 { return ("\(Int((m * 3.28084 / 10).rounded()) * 10)", "ft") }
            return (String(format: "%.1f", miles), "mi")
        }
    }

    /// "46 min", "1 h 35 min".
    nonisolated static func duration(_ seconds: Double) -> String {
        let parts = durationParts(seconds)
        return "\(parts.value) \(parts.unit)"
    }

    nonisolated static func durationParts(_ seconds: Double) -> (value: String, unit: String) {
        let minutes = max(0, Int((seconds / 60).rounded()))
        if minutes < 60 { return ("\(minutes)", "min") }
        let h = minutes / 60, m = minutes % 60
        return (m == 0 ? "\(h)" : "\(h) h \(m)", m == 0 ? "h" : "min")
    }

    /// "42 min" from a whole number of minutes.
    nonisolated static func minutes(_ minutes: Int) -> String {
        duration(Double(minutes) * 60)
    }

    static func elevationParts(_ meters: Double) -> (value: String, unit: String) {
        let m = max(0, meters)
        switch units {
        case .metric: return ("\(Int(m.rounded()))", "m")
        case .imperial: return ("\(Int((m * 3.28084).rounded()))", "ft")
        }
    }

    static func elevation(_ meters: Double) -> String {
        let parts = elevationParts(meters)
        return "\(parts.value) \(parts.unit)"
    }

    /// Minutes per km or mile, e.g. "14:30 /km". Nil until there is a meaningful distance.
    static func pace(meters: Double, seconds: Double) -> String? {
        guard meters >= 50, seconds > 0 else { return nil }
        let unitLength = units == .metric ? 1000 : 1609.344
        let total = Int((seconds / (meters / unitLength)).rounded())
        return String(format: "%d:%02d /%@", total / 60, total % 60, units == .metric ? "km" : "mi")
    }
}
