import Foundation

extension Light {
    /// The light outside now, from the height of the sun. The place is the main city of the time zone,
    /// so this needs no permission to use the location.
    public static func outside(at date: Date = .now, in zone: TimeZone = .current) -> Light {
        let place = Sun.place(of: zone), height = Sun.height(at: date, latitude: place.latitude, longitude: place.longitude)
        let isRising = Sun.height(at: date + 300, latitude: place.latitude, longitude: place.longitude) > height
        if height > (isRising ? 0 : 10) { return .day } // the day picture is a morning one
        return height > -6 ? .dusk : .night
    }
}

enum Sun {
    /// Degrees above the horizon, good to about half a degree. From the Astronomical Almanac's short formula.
    static func height(at date: Date, latitude: Double, longitude: Double) -> Double {
        func sine(_ degrees: Double) -> Double { sin(degrees * .pi / 180) }
        func cosine(_ degrees: Double) -> Double { cos(degrees * .pi / 180) }
        let days = date.timeIntervalSince1970 / 86400 - 10957.5 // since noon on 1 January 2000
        let anomaly = 357.528 + 0.9856003 * days
        let along = 280.46 + 0.9856474 * days + 1.915 * sine(anomaly) + 0.02 * sine(2 * anomaly) // its path through the year
        let tilt = 23.439
        let declination = asin(sine(tilt) * sine(along)) * 180 / .pi
        let ascension = atan2(cosine(tilt) * sine(along), cosine(along)) * 180 / .pi
        let hourAngle = (280.46062 + 360.98564737 * days + longitude - ascension).truncatingRemainder(dividingBy: 360)
        return asin(sine(latitude) * sine(declination) + cosine(latitude) * cosine(declination) * cosine(hourAngle)) * 180 / .pi
    }

    /// From the system's time zone table, or a guess from the clock if the zone isn't in it.
    static func place(of zone: TimeZone) -> (latitude: Double, longitude: Double) {
        let table = (try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) ?? ""
        for line in table.split(separator: "\n") {
            let fields = line.split(separator: "\t")
            if fields.count > 2, fields[2] == zone.identifier, let place = coordinates(String(fields[1])) { return place }
        }
        return (0, Double(zone.secondsFromGMT()) / 3600 * 15)
    }

    /// Reads "+0627+00324": degrees and minutes, sometimes with seconds.
    static func coordinates(_ text: String) -> (latitude: Double, longitude: Double)? {
        guard let split = text.dropFirst().lastIndex(where: { $0 == "+" || $0 == "-" }) else { return nil }
        func degrees(_ part: Substring, digits: Int) -> Double? {
            let numbers = part.dropFirst(), rest = numbers.dropFirst(digits)
            guard let whole = Double(numbers.prefix(digits)), let minutes = Double(rest.prefix(2)) else { return nil }
            return (whole + minutes / 60 + (Double(rest.dropFirst(2)) ?? 0) / 3600) * (part.first == "-" ? -1 : 1)
        }
        guard let latitude = degrees(text[..<split], digits: 2), let longitude = degrees(text[split...], digits: 3) else { return nil }
        return (latitude, longitude)
    }
}
