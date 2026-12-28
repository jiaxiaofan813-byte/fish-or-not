import Foundation

/// Minnesota DNR's list of dates lakes froze over, by year. The request carries only the year.
actor IceInService: IceInProviding {
    static let shared = IceInService()
    private struct Cache: Codable { let winter: Int; let fetchedAt: Date; let dates: [String: Date] }
    private var cache: Cache?
    private let cacheURL: URL
    private let session: URLSession

    init(cacheDirectory: URL? = nil, session: URLSession? = nil) {
        cacheURL = (cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]).appendingPathComponent("dnr-ice-in-v1.json")
        cache = (try? Data(contentsOf: cacheURL)).flatMap { try? JSONDecoder().decode(Cache.self, from: $0) }
        if let session { self.session = session } else {
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = 6
            configuration.timeoutIntervalForResource = 8
            self.session = URLSession(configuration: configuration)
        }
    }

    func reported(winter: Int) async -> [String: Date] {
        if let cache, cache.winter == winter, (0..<12 * 3600).contains(Date().timeIntervalSince(cache.fetchedAt)) { return cache.dates }
        var url = URLComponents(string: "https://maps.dnr.state.mn.us/cgi-bin/climatology/ice_in_by_year.cgi")!
        url.queryItems = [URLQueryItem(name: "year", value: String(winter))]
        guard let (data, response) = try? await session.data(from: url.url!), (response as? HTTPURLResponse)?.statusCode == 200,
              let dates = try? Self.parse(data, winter: winter) else { return cache?.winter == winter ? cache?.dates ?? [:] : [:] }
        let value = Cache(winter: winter, fetchedAt: .now, dates: dates)
        cache = value
        if let encoded = try? JSONEncoder().encode(value) { try? encoded.write(to: cacheURL, options: .atomic) }
        return dates
    }

    /// Early in a winter DNR answers with an error status and null results, which simply means nothing is published yet.
    static func parse(_ data: Data, winter: Int) throws -> [String: Date] {
        struct Response: Decodable { struct Lake: Decodable { let id: String; let ice_in_date: String? }; let results: [Lake]? }
        let calendar = MinnesotaTime.calendar
        let season = calendar.date(from: DateComponents(year: winter, month: 9, day: 1))!...calendar.date(from: DateComponents(year: winter + 1, month: 4, day: 1))!
        return try (JSONDecoder().decode(Response.self, from: data).results ?? []).reduce(into: [:]) { result, lake in
            let parts = (lake.ice_in_date ?? "").split(separator: "-").compactMap { Int($0) }
            guard lake.id.count == 8, parts.count == 3,
                  let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)), season.contains(date) else { return }
            result[lake.id] = date
        }
    }
}
