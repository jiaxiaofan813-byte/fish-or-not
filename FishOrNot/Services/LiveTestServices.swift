#if DEBUG
import Foundation

struct TestRoutes: RouteProviding {
    var delay = 0.0
    var now: Date? = nil
    func route(from origin: GeoPoint, to destination: GeoPoint) async throws -> RouteEstimate {
        try Task.checkCancellation()
        if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
        return .init(seconds: 900, distanceMeters: 8_000, checkedAt: now ?? .now)
    }
}
struct TestWeather: ForecastProviding {
    let fail: Bool
    let noWindow: Bool
    func forecast(at point: GeoPoint) async throws -> ForecastSnapshot {
        try Task.checkCancellation()
        if fail { throw PlanningIssue.forecasts }
        let calendar = MinnesotaTime.calendar
        let start = calendar.startOfDay(for: .now)
        let hours = (0..<168).map { offset in
            let date = start.addingTimeInterval(Double(offset) * 3600)
            return ForecastHour(start: date, end: date.addingTimeInterval(3600), fahrenheit: noWindow ? 20 : 60, windMPH: 4, rainPercent: 5, summary: "Sunny")
        }
        return .init(hours: hours, updatedAt: .now, fetchedAt: .now, sourceURL: URL(string: "https://api.weather.gov/gridpoints/MPX/107,70/forecast/hourly")!, cached: true)
    }
}
/// Winter forecasts for UI tests: calm by default, or one bad day so the answer is "not today".
struct TestIceWeather: ForecastProviding {
    let scenario: String
    let now: Date
    func forecast(at point: GeoPoint) async throws -> ForecastSnapshot {
        try Task.checkCancellation()
        let start = MinnesotaTime.calendar.startOfDay(for: now)
        let hours = (0..<168).map { offset -> ForecastHour in
            let date = start.addingTimeInterval(Double(offset) * 3600), bad = scenario == "ice-storm" || (scenario == "ice-cold" && offset < 24)
            return ForecastHour(start: date, end: date.addingTimeInterval(3600), fahrenheit: bad ? -8 : 19, windMPH: 6, rainPercent: 10, summary: "Mostly Cloudy",
                                gustMPH: scenario == "ice-storm" ? 38 : 9, windChillF: bad ? -26 : 11, visibilityMiles: 10, snowInches: 0, iceInches: 0)
        }
        return .init(hours: hours, updatedAt: now.addingTimeInterval(-1800), fetchedAt: now, sourceURL: URL(string: "https://api.weather.gov/gridpoints/MPX/107,70/forecast/hourly")!, cached: true)
    }
    func recentCold(near point: GeoPoint) async -> RecentCold? {
        .init(station: "Minneapolis-St. Paul International Airport", hours: 72, hoursAboveFreezing: scenario == "ice-thaw" ? 9 : 0, highF: 28, lowF: 3, until: now)
    }
}
#endif
