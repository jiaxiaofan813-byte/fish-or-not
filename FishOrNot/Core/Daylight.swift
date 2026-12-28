import Foundation

/// Sunrise and sunset from the standard sunrise equation, accurate to about two minutes in Minnesota.
/// NWS `isDaytime` is a fixed 6 AM–6 PM flag, so it cannot decide whether a trip is in daylight.
enum Daylight {
    static func interval(on date: Date, at point: GeoPoint) -> DateInterval? {
        guard point.valid else { return nil }
        let calendar = MinnesotaTime.calendar, radians = Double.pi / 180, epoch = 2_451_545.0
        guard let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) else { return nil }
        let julianNoon = noon.timeIntervalSince1970 / 86_400 + 2_440_587.5
        let west = -point.longitude / 360
        let solarNoon = (julianNoon - epoch - west).rounded() + west
        let anomaly = (357.5291 + 0.98560028 * solarNoon) * radians
        let center = 1.9148 * sin(anomaly) + 0.02 * sin(2 * anomaly) + 0.0003 * sin(3 * anomaly)
        let ecliptic = anomaly + (center + 180 + 102.9372) * radians
        let transit = epoch + solarNoon + 0.0053 * sin(anomaly) - 0.0069 * sin(2 * ecliptic)
        let declination = asin(sin(ecliptic) * sin(23.44 * radians))
        let latitude = point.latitude * radians
        // -0.833° accounts for refraction and the size of the solar disc.
        let cosine = (sin(-0.833 * radians) - sin(latitude) * sin(declination)) / (cos(latitude) * cos(declination))
        guard (-1...1).contains(cosine) else { return nil }
        let half = acos(cosine) / (2 * Double.pi)
        func time(_ julian: Double) -> Date { Date(timeIntervalSince1970: (julian - 2_440_587.5) * 86_400) }
        return DateInterval(start: time(transit - half), end: time(transit + half))
    }

    static func covers(_ start: Date, _ end: Date, at point: GeoPoint) -> Bool {
        guard let sun = interval(on: start, at: point) else { return false }
        return sun.start <= start && end <= sun.end
    }
}
