import Foundation

/// Daily highs and lows from NOAA's Regional Climate Centers (ACIS). The request carries a lake's position rounded to a tenth of a degree
/// and two dates, never where the person is.
actor AirHistoryService: AirHistoryProviding {
    static let shared = AirHistoryService()
    static let sourceURL = URL(string: "https://www.rcc-acis.org/")!
    private struct Entry: Codable { let fetchedAt: Date; let history: AirHistory }
    private var cache: [String: Entry]
    private var pending: [String: Task<AirHistory?, Never>] = [:]
    private let cacheURL: URL
    private let session: URLSession

    init(cacheDirectory: URL? = nil, session: URLSession? = nil) {
        cacheURL = (cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]).appendingPathComponent("air-history-v1.json")
        cache = (try? Data(contentsOf: cacheURL)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        if let session { self.session = session } else {
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = 6
            configuration.timeoutIntervalForResource = 8
            self.session = URLSession(configuration: configuration)
        }
    }

    func history(near point: GeoPoint, now: Date) async -> AirHistory? {
        guard point.valid else { return nil }
        let place = String(format: "%.1f,%.1f", locale: Locale(identifier: "en_US_POSIX"), point.longitude, point.latitude)
        let first = Self.firstDay(of: now), saved = cache[place].flatMap { $0.history.firstDay == first ? $0 : nil }
        if let saved, (0..<6 * 3600).contains(now.timeIntervalSince(saved.fetchedAt)) { return saved.history }
        if let running = pending[place] { return await running.value }
        let session = self.session
        let task = Task { () -> AirHistory? in
            guard let request = Self.request(place: place, from: first, now: now) else { return nil }
            // Without this history a thin lake looks like any other, so a dropped request gets one more try.
            for attempt in 0..<2 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(600)) }
                if let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
                   let history = try? Self.parse(data, firstDay: first, now: now) { return history }
            }
            return nil
        }
        pending[place] = task
        let fresh = await task.value
        pending[place] = nil
        // Yesterday's download still describes most of the winter when the service is down.
        guard let fresh else { return Self.standIn(for: point, in: cache.filter { $0.value.history.firstDay == first && Self.current($0.value.history, now: now) }) }
        cache = cache.filter { $0.value.history.firstDay == first }
        cache[place] = Entry(fetchedAt: now, history: fresh)
        if let data = try? JSONEncoder().encode(cache) { try? data.write(to: cacheURL, options: .atomic) }
        return fresh
    }

    /// The closest place already known, up to 40 km away: daily means barely change over that distance.
    private static func standIn(for point: GeoPoint, in known: [String: Entry]) -> AirHistory? {
        known.compactMap { place, entry -> (Double, AirHistory)? in
            let parts = place.split(separator: ",").compactMap { Double($0) }
            guard parts.count == 2 else { return nil }
            return (point.distance(to: .init(latitude: parts[1], longitude: parts[0])), entry.history)
        }.filter { $0.0 <= 40_000 }.min { $0.0 < $1.0 }?.1
    }
    /// October 15 is before any lake in Minnesota freezes for good.
    static func firstDay(of date: Date) -> Date {
        MinnesotaTime.calendar.date(from: DateComponents(year: IceRecords.winter(of: date), month: 10, day: 15))!
    }
    private static func current(_ history: AirHistory, now: Date) -> Bool {
        let calendar = MinnesotaTime.calendar
        guard let end = calendar.date(byAdding: .day, value: history.meansF.count, to: history.firstDay) else { return false }
        return end >= calendar.date(byAdding: .day, value: -3, to: calendar.startOfDay(for: now))!
    }
    private static func text(_ day: Date) -> String {
        let p = MinnesotaTime.calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }

    static func request(place: String, from first: Date, now: Date) -> URLRequest? {
        guard let yesterday = MinnesotaTime.calendar.date(byAdding: .day, value: -1, to: now), yesterday > first else { return nil }
        struct Element: Encodable { let name: String }
        struct Body: Encodable { let loc, grid, sdate, edate: String; let elems: [Element] }
        var request = URLRequest(url: URL(string: "https://data.rcc-acis.org/GridData")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(Body(loc: place, grid: "1", sdate: text(first), edate: text(yesterday), elems: [.init(name: "maxt"), .init(name: "mint")]))
        return request
    }

    /// Rows are ["2026-12-01", high, low], with -999 for a missing value. A short gap repeats the day before; a long one gives no history at all.
    static func parse(_ data: Data, firstDay: Date, now: Date) throws -> AirHistory {
        guard let rows = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[Any]] else { throw PlanningIssue.forecasts }
        var means: [Double] = [], day = firstDay, missing = 0, trailing = 0
        for row in rows {
            guard row.count == 3, row[0] as? String == text(day) else { throw PlanningIssue.forecasts }
            if let high = row[1] as? Double, let low = row[2] as? Double, (-80...130).contains(high), (-80...130).contains(low), high >= low {
                means.append((high + low) / 2); trailing = 0
            } else {
                missing += 1; trailing += 1
                means.append(means.last ?? 45)
            }
            day = MinnesotaTime.calendar.date(byAdding: .day, value: 1, to: day)!
        }
        let history = AirHistory(firstDay: firstDay, meansF: Array(means.dropLast(trailing)))
        guard missing - trailing <= 5, !history.meansF.isEmpty, current(history, now: now) else { throw PlanningIssue.forecasts }
        return history
    }
}
