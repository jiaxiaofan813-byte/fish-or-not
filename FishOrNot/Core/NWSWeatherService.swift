import Foundation

actor NWSWeatherService: ForecastProviding {
    private struct Grid: Codable { let url: URL; let fetchedAt: Date; var detail: URL?; var stations: URL? }
    private struct Cache: Codable {
        var grids: [String: Grid] = [:]
        var forecasts: [String: ForecastSnapshot] = [:]
        var winter: [String: ForecastSnapshot]? = [:]
        var cold: [String: RecentCold]? = [:]
    }
    private var cache: Cache
    private let cacheURL: URL
    private let session: URLSession

    init(cacheDirectory: URL? = nil, session: URLSession? = nil) {
        let directory = cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cacheURL = directory.appendingPathComponent("nws-forecast-v1.json")
        cache = (try? JSONDecoder().decode(Cache.self, from: Data(contentsOf: cacheURL))) ?? Cache()
        if let session { self.session = session } else {
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = 15
            configuration.timeoutIntervalForResource = 20
            self.session = URLSession(configuration: configuration)
        }
    }

    func forecast(at point: GeoPoint) async throws -> ForecastSnapshot {
        guard point.valid else { throw PlanningIssue.forecasts }
        let key = Self.key(point)
        let now = Date()
        do {
            let grid: URL
            if let existing = cache.grids[key], now.timeIntervalSince(existing.fetchedAt) < 86_400 {
                grid = existing.url
            } else {
                struct PointResponse: Decodable { struct Properties: Decodable { let forecastHourly: URL; let forecastGridData: URL?; let observationStations: URL? }; let properties: Properties }
                let data = try await fetch(URL(string: "https://api.weather.gov/points/" + key)!)
                let links = try JSONDecoder().decode(PointResponse.self, from: data).properties
                grid = links.forecastHourly
                guard grid.host == "api.weather.gov", grid.scheme == "https" else { throw PlanningIssue.forecasts }
                cache.grids[key] = .init(url: grid, fetchedAt: now, detail: links.forecastGridData, stations: links.observationStations)
            }
            let cacheKey = grid.absoluteString
            if var cached = cache.forecasts[cacheKey], (-300..<1800).contains(now.timeIntervalSince(cached.fetchedAt)),
               (-300..<21_600).contains(now.timeIntervalSince(cached.updatedAt)) {
                cached.cached = true; return cached
            }
            var components = URLComponents(url: grid, resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "units", value: "us")]
            let url = components.url!
            let snapshot: ForecastSnapshot
            do { snapshot = try Self.parse(try await fetch(url), source: url, fetchedAt: Date()) }
            catch is CancellationError { throw CancellationError() }
            catch { snapshot = try await gridForecast(for: key) }
            guard (-300..<21_600).contains(Date().timeIntervalSince(snapshot.updatedAt)) else { throw PlanningIssue.forecasts }
            cache.forecasts[cacheKey] = snapshot
            persist()
            return snapshot
        } catch is CancellationError { throw CancellationError() }
        catch {
            guard let grid = cache.grids[key], var cached = cache.forecasts[grid.url.absoluteString],
                  (-300...10_800).contains(now.timeIntervalSince(cached.fetchedAt)),
                  (-300...21_600).contains(now.timeIntervalSince(cached.updatedAt)),
                  cached.hours.contains(where: { $0.end > now }) else { throw PlanningIssue.forecasts }
            cached.cached = true
            return cached
        }
    }

    private static func key(_ point: GeoPoint) -> String {
        String(format: "%.4f,%.4f", locale: Locale(identifier: "en_US_POSIX"), point.latitude, point.longitude)
    }

    /// NWS sometimes serves the raw grid while its hourly page is down. Both describe the same forecast.
    private func gridForecast(for key: String) async throws -> ForecastSnapshot {
        guard let detail = cache.grids[key]?.detail else { throw PlanningIssue.forecasts }
        let data = try await fetch(detail), snapshot = try Self.parseGrid(data, source: detail, fetchedAt: Date())
        if let merged = try? Self.merge(data, into: snapshot) { cache.winter = (cache.winter ?? [:]).merging([detail.absoluteString: merged]) { $1 } }
        return snapshot
    }

    /// Winter detail is a bonus, never a blocker: any failure returns the plain hourly forecast.
    func addingWinterDetail(to snapshot: ForecastSnapshot, at point: GeoPoint) async -> ForecastSnapshot {
        let now = Date()
        guard let detail = cache.grids[Self.key(point)]?.detail else { return snapshot }
        let id = detail.absoluteString
        if let cached = cache.winter?[id], cached.updatedAt == snapshot.updatedAt, (-300..<1800).contains(now.timeIntervalSince(cached.fetchedAt)) {
            var hit = cached; hit.cached = snapshot.cached; return hit
        }
        guard let data = try? await fetch(detail), let merged = try? Self.merge(data, into: snapshot) else { return snapshot }
        cache.winter = (cache.winter ?? [:]).merging([id: merged]) { $1 }
        persist()
        return merged
    }

    func recentCold(near point: GeoPoint) async -> RecentCold? {
        let now = Date()
        guard let stations = cache.grids[Self.key(point)]?.stations ?? cache.grids.values.compactMap(\.stations).first else { return nil }
        let id = stations.absoluteString
        if let cached = cache.cold?[id], (0..<3 * 3600).contains(now.timeIntervalSince(cached.until)) { return cached }
        struct Stations: Decodable {
            struct Feature: Decodable { struct Properties: Decodable { let stationIdentifier: String; let name: String }; let properties: Properties }
            let features: [Feature]
        }
        guard let data = try? await fetch(stations), let nearest = try? JSONDecoder().decode(Stations.self, from: data).features.first?.properties,
              nearest.stationIdentifier.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        var url = URLComponents(string: "https://api.weather.gov/stations/\(nearest.stationIdentifier)/observations")!
        url.queryItems = [URLQueryItem(name: "start", value: ISO8601DateFormatter().string(from: now.addingTimeInterval(-72 * 3600))), URLQueryItem(name: "limit", value: "500")]
        guard let page = url.url, let observations = try? await fetch(page),
              let cold = try? Self.parseCold(observations, station: nearest.name, now: now) else { return nil }
        cache.cold = (cache.cold ?? [:]).merging([id: cold]) { $1 }
        persist()
        return cold
    }

    /// The grid's run-length series: "start/duration" plus one value.
    private struct GridSeries: Decodable {
        struct Value: Decodable { let validTime: String; let value: Double? }
        let uom: String?
        let values: [Value]
    }
    /// Rates spread an accumulation evenly over its hours; other values hold for every hour they cover.
    private static func hourly(_ series: GridSeries?, unit: String, rate: Bool = false, _ convert: (Double) -> Double) -> [Date: Double] {
        guard let series, series.uom == "wmoUnit:" + unit else { return [:] }
        var result: [Date: Double] = [:]
        for item in series.values {
            guard let value = item.value, value.isFinite, let interval = interval(item.validTime) else { continue }
            let count = Int((interval.duration / 3600).rounded())
            for i in 0..<count { result[interval.start.addingTimeInterval(Double(i) * 3600)] = convert(rate ? value / Double(count) : value) }
        }
        return result
    }

    /// Builds the hourly forecast from the grid alone. An hour missing its temperature, wind or precipitation chance is left out.
    static func parseGrid(_ data: Data, source: URL, fetchedAt: Date) throws -> ForecastSnapshot {
        struct Response: Decodable {
            struct Weather: Decodable {
                struct Item: Decodable { let weather: String? }
                struct Value: Decodable { let validTime: String; let value: [Item] }
                let values: [Value]
            }
            struct Properties: Decodable { let updateTime: String; let temperature, windSpeed, probabilityOfPrecipitation: GridSeries?; let weather: Weather? }
            let properties: Properties
        }
        let p = try JSONDecoder().decode(Response.self, from: data).properties
        // Without the weather series a storm would look like a clear day, so there is no forecast.
        guard let updated = isoDate(p.updateTime), let weather = p.weather, !weather.values.isEmpty else { throw PlanningIssue.forecasts }
        var summaries: [Date: String] = [:]
        for item in weather.values {
            guard let interval = interval(item.validTime) else { throw PlanningIssue.forecasts }
            let text = item.value.compactMap(\.weather).map { $0.replacingOccurrences(of: "_", with: " ").capitalized }.joined(separator: ", ")
            for i in 0..<Int((interval.duration / 3600).rounded()) { summaries[interval.start.addingTimeInterval(Double(i) * 3600)] = text }
        }
        let wind = hourly(p.windSpeed, unit: "km_h-1") { $0 / 1.609344 }, rain = hourly(p.probabilityOfPrecipitation, unit: "percent") { $0 }
        let hours = hourly(p.temperature, unit: "degC") { $0 * 9 / 5 + 32 }.compactMap { start, f -> ForecastHour? in
            guard (-80...140).contains(f), let wind = wind[start], wind >= 0, let rain = rain[start], (0...100).contains(rain), let summary = summaries[start] else { return nil }
            return .init(start: start, end: start.addingTimeInterval(3600), fahrenheit: f, windMPH: wind, rainPercent: rain, summary: summary)
        }.sorted { $0.start < $1.start }
        guard !hours.isEmpty else { throw PlanningIssue.forecasts }
        return .init(hours: hours, updatedAt: updated, fetchedAt: fetchedAt, sourceURL: source)
    }

    /// Reads winter detail from the grid into the matching forecast hours.
    static func merge(_ data: Data, into snapshot: ForecastSnapshot) throws -> ForecastSnapshot {
        struct Response: Decodable {
            struct Properties: Decodable { let windChill, windGust, visibility, snowfallAmount, iceAccumulation: GridSeries? }
            let properties: Properties
        }
        let p = try JSONDecoder().decode(Response.self, from: data).properties
        let gusts = hourly(p.windGust, unit: "km_h-1") { $0 / 1.609344 }
        let chills = hourly(p.windChill, unit: "degC") { $0 * 9 / 5 + 32 }
        let sight = hourly(p.visibility, unit: "m") { $0 / 1609.344 }
        let snow = hourly(p.snowfallAmount, unit: "mm", rate: true) { $0 / 25.4 }
        let ice = hourly(p.iceAccumulation, unit: "mm", rate: true) { $0 / 25.4 }
        guard !gusts.isEmpty else { throw PlanningIssue.forecasts }
        let hours = snapshot.hours.map { hour -> ForecastHour in
            var hour = hour
            hour.gustMPH = gusts[hour.start]; hour.windChillF = chills[hour.start]; hour.visibilityMiles = sight[hour.start]
            hour.snowInches = snow[hour.start]; hour.iceInches = ice[hour.start]
            return hour
        }
        return .init(hours: hours, updatedAt: snapshot.updatedAt, fetchedAt: snapshot.fetchedAt, sourceURL: snapshot.sourceURL, cached: snapshot.cached,
                     countyName: snapshot.countyName, referenceWater: snapshot.referenceWater)
    }

    /// ISO 8601 "start/duration" with days and hours, such as 2026-12-28T04:00:00+00:00/P1DT6H.
    static func interval(_ text: String) -> DateInterval? {
        let parts = text.split(separator: "/")
        guard parts.count == 2, let start = isoDate(String(parts[0])),
              let match = String(parts[1]).wholeMatch(of: #/P(?:(\d+)D)?(?:T(\d+)H)?/#) else { return nil }
        let hours = (match.1.flatMap { Double($0) } ?? 0) * 24 + (match.2.flatMap { Double($0) } ?? 0)
        guard (1...400).contains(hours) else { return nil }
        return .init(start: start, duration: hours * 3600)
    }

    /// Averages the station's readings by hour, so stations reporting every five minutes count the same as hourly ones.
    static func parseCold(_ data: Data, station: String, now: Date) throws -> RecentCold {
        struct Response: Decodable {
            struct Feature: Decodable {
                struct Properties: Decodable { struct Value: Decodable { let value: Double?; let unitCode: String? }; let timestamp: String; let temperature: Value? }
                let properties: Properties
            }
            let features: [Feature]
        }
        var hours: [Int: [Double]] = [:]
        for item in try JSONDecoder().decode(Response.self, from: data).features.map(\.properties) {
            guard let c = item.temperature?.value, item.temperature?.unitCode == "wmoUnit:degC", (-60...50).contains(c), let time = isoDate(item.timestamp),
                  (0...72 * 3600).contains(now.timeIntervalSince(time)) else { continue }
            hours[Int(time.timeIntervalSince1970 / 3600), default: []].append(c * 9 / 5 + 32)
        }
        let means = hours.values.map { $0.reduce(0, +) / Double($0.count) }
        // Fewer than two days of data cannot support a statement about the last three.
        guard means.count >= 48, let high = means.max(), let low = means.min() else { throw PlanningIssue.forecasts }
        return .init(station: station, hours: means.count, hoursAboveFreezing: means.filter { $0 > 32 }.count, highF: high, lowF: low, until: now)
    }

    private func fetch(_ url: URL) async throws -> Data {
        try Task.checkCancellation()
        guard url.scheme == "https", url.host == "api.weather.gov" else { throw PlanningIssue.forecasts }
        var request = URLRequest(url: url)
        request.setValue("FishOrNot/0.3 (github.com/jiaxiaofan813-byte/fish-or-not)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/geo+json", forHTTPHeaderField: "Accept")
        var (data, response) = try await session.data(for: request)
        // NWS drops single requests with a 5xx fairly often. One quick second try, never more.
        if let http = response as? HTTPURLResponse, http.statusCode >= 500 {
            try await Task.sleep(for: .milliseconds(700))
            (data, response) = try await session.data(for: request)
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw PlanningIssue.forecasts }
        return data
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: cacheURL, options: .atomic)
    }

    static func parse(_ data: Data, source: URL, fetchedAt: Date) throws -> ForecastSnapshot {
        struct Response: Decodable {
            struct Properties: Decodable {
                struct Period: Decodable {
                    struct Probability: Decodable { let value: Double? }
                    let startTime: String
                    let endTime: String
                    let temperature: Double?
                    let temperatureUnit: String?
                    let windSpeed: String?
                    let probabilityOfPrecipitation: Probability?
                    let shortForecast: String
                }
                let updateTime: String?
                let generatedAt: String?
                let periods: [Period]
            }
            let properties: Properties
        }
        let p = try JSONDecoder().decode(Response.self, from: data).properties
        guard let updated = isoDate(p.updateTime ?? p.generatedAt ?? "") else { throw PlanningIssue.forecasts }
        let hours: [ForecastHour] = p.periods.compactMap { period in
            guard let start = isoDate(period.startTime), let end = isoDate(period.endTime), abs(end.timeIntervalSince(start) - 3600) < 1,
                  let temperature = period.temperature, temperature.isFinite,
                  let unit = period.temperatureUnit, ["F", "C"].contains(unit),
                  let rain = period.probabilityOfPrecipitation?.value, (0...100).contains(rain),
                  let wind = parseWind(period.windSpeed) else { return nil }
            let f = unit == "C" ? temperature * 9 / 5 + 32 : temperature
            guard (-80...140).contains(f) else { return nil }
            return .init(start: start, end: end, fahrenheit: f, windMPH: wind,
                         rainPercent: rain, summary: period.shortForecast)
        }.sorted { $0.start < $1.start }
        guard !hours.isEmpty else { throw PlanningIssue.forecasts }
        return .init(hours: hours, updatedAt: updated, fetchedAt: fetchedAt, sourceURL: source)
    }

    static func isoDate(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let date = f.date(from: text) { return date }
        f.formatOptions.insert(.withFractionalSeconds)
        return f.date(from: text)
    }

    static func parseWind(_ text: String?) -> Double? {
        guard let text else { return nil }
        if text.lowercased() == "calm" { return 0 }
        guard text.range(of: #"^\d+(?:\.\d+)?(?: to \d+(?:\.\d+)?)? mph$"#, options: .regularExpression) != nil else { return nil }
        let numbers = text.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted).compactMap(Double.init)
        guard let value = numbers.max(), (0...200).contains(value) else { return nil }
        return value
    }
}
