import Foundation

/// Display formatting for distances and durations. Metric for now; a units setting
/// can switch these later.
enum Format {
    /// "80 m", "1.2 km".
    static func distance(_ meters: Double) -> String {
        let parts = distanceParts(meters)
        return "\(parts.value) \(parts.unit)"
    }

    static func distanceParts(_ meters: Double) -> (value: String, unit: String) {
        let m = max(0, meters)
        if m < 1000 {
            let rounded = m < 100 ? (m / 5).rounded() * 5 : (m / 10).rounded() * 10
            return ("\(Int(rounded))", "m")
        }
        return (String(format: "%.1f", m / 1000), "km")
    }

    /// "46 min", "1 h 35 min".
    static func duration(_ seconds: Double) -> String {
        let parts = durationParts(seconds)
        return "\(parts.value) \(parts.unit)"
    }

    static func durationParts(_ seconds: Double) -> (value: String, unit: String) {
        let minutes = max(0, Int((seconds / 60).rounded()))
        if minutes < 60 { return ("\(minutes)", "min") }
        let h = minutes / 60, m = minutes % 60
        return (m == 0 ? "\(h)" : "\(h) h \(m)", m == 0 ? "h" : "min")
    }

    /// "42 min" from a whole number of minutes.
    static func minutes(_ minutes: Int) -> String {
        duration(Double(minutes) * 60)
    }

    static func elevationParts(_ meters: Double) -> (value: String, unit: String) {
        ("\(Int(max(0, meters).rounded()))", "m")
    }
}
