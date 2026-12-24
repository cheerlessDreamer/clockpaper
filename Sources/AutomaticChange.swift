import Foundation

/// How often the clocks change by themselves. The raw value is in minutes.
enum ChangeInterval: Int, CaseIterable {
    case never = 0, fiveMinutes = 5, quarterHour = 15, hour = 60, twoHours = 120, day = 1440, twoDays = 2880

    var title: String {
        switch self {
        case .never: return "Never"
        case .fiveMinutes: return "Every 5 minutes"
        case .quarterHour: return "Every 15 minutes"
        case .hour: return "Every hour"
        case .twoHours: return "Every 2 hours"
        case .day: return "Every day"
        case .twoDays: return "Every 2 days"
        }
    }

    /// The next change. Changes keep to the clock on the wall: hourly is on the hour and daily is at midnight.
    func next(after date: Date, in zone: TimeZone = .current) -> Date? {
        guard self != .never else { return nil }
        let step = Double(rawValue * 60), offset = Double(zone.secondsFromGMT(for: date))
        let wall = ((date.timeIntervalSince1970 + offset) / step).rounded(.down) * step + step
        let next = Date(timeIntervalSince1970: wall - offset)
        // The clocks may go forward or back before then. If that skips the time itself, change as soon as it is past.
        let newOffset = zone.secondsFromGMT(for: next)
        if (next.timeIntervalSince1970 + Double(newOffset)).truncatingRemainder(dividingBy: step) == 0 { return next }
        let adjusted = Date(timeIntervalSince1970: wall - Double(newOffset))
        return adjusted > date && zone.secondsFromGMT(for: adjusted) == newOffset ? adjusted : next
    }
}

/// Picks the next clock at random for each display, showing every clock once before any comes round again.
struct ClockShuffle {
    private static let key = "shownClocks"

    private let defaults: UserDefaults
    private var shown: [String: [String]]    // by display

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shown = defaults.dictionary(forKey: Self.key) as? [String: [String]] ?? [:]
    }

    /// Displays showing the same clock stay matched. The others all get different ones.
    mutating func next(from clocks: [String], current: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (clock, displays) in Dictionary(grouping: current.keys.sorted(), by: { current[$0]! }).sorted(by: { $0.key < $1.key }) {
            let free = clocks.filter { $0 != clock && !result.values.contains($0) }
            var seen = Set(shown[displays[0]] ?? [])
            if free.allSatisfy(seen.contains) { seen = [] }
            guard let pick = free.filter({ !seen.contains($0) }).randomElement() else { continue }
            seen.formUnion([clock, pick])
            for display in displays {
                result[display] = pick
                shown[display] = seen.sorted()
            }
        }
        defaults.set(shown, forKey: Self.key)
        return result
    }
}
