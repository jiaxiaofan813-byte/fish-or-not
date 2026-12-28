import Foundation

struct WaterRecord: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let county: String
    let lakeNumber: String
    let lakeFinderURL: URL
    let accessPoints: [AccessPoint]

    var sourceCheckedAt: Date? = nil
    var areaAcres: Double? = nil
    var maxDepthFeet: Double? = nil
    var availableReports: [String]? = nil
    var metadataSourceURL: URL? = nil

    var supportedAccess: Set<Access> {
        accessPoints.reduce(into: Set<Access>()) { $0.formUnion($1.verification?.supportedAccess ?? []) }
    }

    func matches(_ query: String, access: Access?, county: String? = nil) -> Bool {
        if let county, self.county != county { return false }
        if let access, !supportedAccess.contains(access) { return false }
        let text = [name, self.county, lakeNumber, lakeNumber == "27003100" ? "Calhoun Bde Maka Ska" : ""].joined(separator: " ")
        let terms = query.split(whereSeparator: \.isWhitespace)
        return terms.allSatisfy { text.localizedStandardContains(String($0)) }
    }

    /// The way onto the ice: a public ramp or landing first, then any other verified access. River, creek and dam sites are left out
    /// because DNR warns that ice over flowing water is often dangerous.
    func iceAccess(from origin: GeoPoint, at date: Date) -> AccessPoint? {
        accessPoints.filter { point in
            Access.allCases.contains { point.permitsNavigation(for: $0, at: date) }
                && point.name.range(of: #"\b(river|creek|channel|dame?|chute)\b"#, options: [.regularExpression, .caseInsensitive]) == nil
        }.min { a, b in
            let ramps = (a.type == .boatLaunch, b.type == .boatLaunch)
            if ramps.0 != ramps.1 { return ramps.0 }
            return origin.distance(to: .init(latitude: a.latitude, longitude: a.longitude)) < origin.distance(to: .init(latitude: b.latitude, longitude: b.longitude))
        }
    }

    func destination(accessID: String, for mode: Access, at date: Date = .now) -> WaterDestination? {
        guard let point = accessPoints.first(where: { $0.id == accessID }),
              point.permitsNavigation(for: mode, at: date) else { return nil }
        return WaterDestination(waterID: id, waterName: name, accessID: point.id,
                                accessName: point.name, latitude: point.latitude, longitude: point.longitude)
    }
}

/// Only a validated catalog record can create a route destination; demo plans never do so.
struct WaterDestination: Equatable {
    let waterID: String
    let waterName: String
    let accessID: String
    let accessName: String
    let latitude: Double
    let longitude: Double
}

struct WaterCatalog: Codable {
    let schemaVersion: Int
    let regionID: String
    let waters: [WaterRecord]

    var counties: [String] { Array(Set(waters.map(\.county))).sorted() }

    func search(_ query: String, access: Access? = nil, county: String? = nil) -> [WaterRecord] {
        waters.filter { $0.matches(query, access: access, county: county) }
            .sorted { $0.name == $1.name ? $0.county < $1.county : $0.name < $1.name }
    }

    enum CatalogError: Error { case missingResource, invalidRecords }

    private static let cached: Result<Self, Error> = Result { try loadBundle() }
    static func bundled() throws -> Self { try cached.get() }
    private static func loadBundle() throws -> Self {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "MinnesotaWaters", withExtension: "json") else {
            throw CatalogError.missingResource
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let catalog = try decoder.decode(Self.self, from: data)
        guard catalog.schemaVersion == 1, catalog.regionID == LaunchCoverage.regionID,
              !catalog.waters.isEmpty, Set(catalog.waters.map(\.id)).count == catalog.waters.count else {
            throw CatalogError.invalidRecords
        }
        var pointIDs = Set<String>()
        for water in catalog.waters {
            guard water.id == "mn-" + water.lakeNumber, water.lakeNumber.count == 8,
                  !water.name.isEmpty, LaunchCoverage.counties.contains(water.county),
                  water.lakeFinderURL.host == "www.dnr.state.mn.us" else { throw CatalogError.invalidRecords }
            for point in water.accessPoints {
                guard pointIDs.insert(point.id).inserted, !point.isDemo,
                      let verification = point.verification,
                      verification.regionID == catalog.regionID,
                      verification.publicAccessConfirmed, !verification.supportedAccess.isEmpty,
                      verification.checkedAt < verification.reviewBy,
                      verification.sourceURL.scheme == "https",
                      verification.sourceURL.host == "enterprise.gisdata.mn.gov",
                      verification.sourceURL.path.hasPrefix("/aghost/rest/services/us_mn_state_dnr/"),
                      LaunchCoverage.contains(latitude: point.latitude, longitude: point.longitude)
                else { throw CatalogError.invalidRecords }
            }
        }
        return catalog
    }
}
