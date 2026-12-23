import Foundation

/// A stretch of the day that can have its own player.
public enum DayPart: String, CaseIterable, Codable, Identifiable, Sendable {
    case morning, afternoon, evening, night

    public var id: Self { self }
    public var name: String { rawValue.capitalized }
    /// The hour it begins. It lasts until the next one.
    public var hour: Int {
        switch self {
        case .morning: 6
        case .afternoon: 12
        case .evening: 18
        case .night: 22
        }
    }

    /// The part `date` is in, and when it began: the night may have begun the day before.
    public static func current(at date: Date = .now, in calendar: Calendar = .current) -> (part: DayPart, began: Date) {
        let hour = calendar.component(.hour, from: date)
        let part = allCases.last { $0.hour <= hour } ?? .night
        let day = hour < part.hour ? calendar.date(byAdding: .day, value: -1, to: date) ?? date : date
        return (part, calendar.date(bySettingHour: part.hour, minute: 0, second: 0, of: day) ?? day)
    }
}
