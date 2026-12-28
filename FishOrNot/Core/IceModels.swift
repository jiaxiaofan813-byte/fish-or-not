import Foundation

/// What kind of trip the app is planning.
enum Season: String, Codable, CaseIterable, Identifiable {
    case ice, openWater
    var id: String { rawValue }
    var title: String { L10n.text(self == .ice ? "Ice" : "Open water") }
    /// December through March plans ice trips unless the person chooses otherwise. This is a calendar default, not a claim that ice exists.
    static func automatic(at date: Date) -> Self {
        [12, 1, 2, 3].contains(MinnesotaTime.calendar.component(.month, from: date)) ? .ice : .openWater
    }
}

enum IceKind: String, Codable, CaseIterable, Identifiable {
    case clear, white
    var id: String { rawValue }
    var title: String { L10n.text(self == .clear ? "Clear ice" : "White ice") }
}

/// Minimums from the Minnesota DNR ice thickness page. White ice is about half as strong, so it needs twice the thickness.
enum IceGuide {
    static let sourceURL = URL(string: "https://www.dnr.state.mn.us/safety/ice/thickness.html")!
    static let walk = 4.0
    /// Same DNR page, loads that stay in one place for more than two hours: a person standing needs 6 inches.
    static let stay = 6.0
    static let retestFeet = 150

    struct Load: Identifiable, Equatable {
        let id: String
        let title: String
        let icon: String
        let range: ClosedRange<Double>
        /// Cars and trucks are shown as DNR reference only; the app never tells anyone to drive on ice.
        let referenceOnly: Bool
    }
    enum Status: Equatable { case below, lowEnd, meets, reference }

    static let loads: [Load] = [
        .init(id: "walk", title: "On foot", icon: "figure.walk", range: 4...4, referenceOnly: false),
        .init(id: "stay", title: "Sit for hours", icon: "chair.lounge.fill", range: 6...6, referenceOnly: false),
        .init(id: "snowmobile", title: "Snowmobile, small ATV", icon: "snowflake", range: 5...7, referenceOnly: false),
        .init(id: "sideBySide", title: "Side-by-side ATV", icon: "car.side.fill", range: 7...8, referenceOnly: false),
        .init(id: "car", title: "Small car or SUV", icon: "car.fill", range: 9...10, referenceOnly: true),
        .init(id: "truck", title: "Truck", icon: "truck.pickup.side.fill", range: 11...17, referenceOnly: true)
    ]

    static func status(of load: Load, clearInches: Double) -> Status {
        if load.referenceOnly { return .reference }
        if clearInches >= load.range.upperBound { return .meets }
        return clearInches >= load.range.lowerBound ? .lowEnd : .below
    }
}

/// One measurement a person made with a tape. The app never creates one; its own guess is an `IceEstimate`, which stays separate.
struct IceReading: Codable, Equatable, Identifiable {
    enum Verdict: Equatable { case stayOff, keepMoving, setUp }
    static let limit: ClosedRange<Double> = 0...24

    var id = UUID()
    let waterID: String?
    let waterName: String
    let inches: Double
    let kind: IceKind
    var measuredAt = Date()

    /// Thickness of clear ice with about the same strength.
    var clearInches: Double { kind == .clear ? inches : inches / 2 }
    var verdict: Verdict {
        clearInches < IceGuide.walk ? .stayOff : clearInches < IceGuide.stay ? .keepMoving : .setUp
    }
    /// Smallest reading of the same kind of ice that meets a clear-ice minimum.
    func required(_ clear: Double) -> Double { kind == .clear ? clear : clear * 2 }
    static func text(_ inches: Double) -> String {
        L10n.text("%@ in", inches.formatted(.number.precision(.fractionLength(0...1))))
    }
}

/// Official per-lake facts bundled with the app. None of them is an ice thickness.
struct IceRecords: Codable, Equatable {
    struct History: Codable, Equatable { let median: String; let years: Int }
    let schemaVersion: Int
    let checkedAt: Date
    let aeratedSeason: String
    let aerated: Set<String>
    let movingWater: Set<String>
    let iceIn: [String: History]

    static let aeratedSourceURL = URL(string: "https://www.dnr.state.mn.us/eco/lakeaeration/index.html")!
    static let iceInSourceURL = URL(string: "https://www.dnr.state.mn.us/ice_in/index.html")!

    private static let cached: Result<Self, Error> = Result {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "IceRecords", withExtension: "json") else { throw PlanningIssue.iceData }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let value = try decoder.decode(Self.self, from: Data(contentsOf: url))
        guard value.schemaVersion == 1, !value.aerated.isEmpty, !value.movingWater.isEmpty, !value.iceIn.isEmpty else { throw PlanningIssue.iceData }
        return value
    }
    static func bundled() throws -> Self { try cached.get() }

    /// Lakes where thin ice or open water is expected all winter are never recommended for ice fishing.
    func allowsIceTrip(lake: String) -> Bool { !aerated.contains(lake) && !movingWater.contains(lake) }

    /// The year a winter starts in: January 2027 belongs to the winter of 2026.
    static func winter(of date: Date) -> Int {
        let parts = MinnesotaTime.calendar.dateComponents([.year, .month], from: date)
        return parts.month! >= 7 ? parts.year! : parts.year! - 1
    }
    /// Historic median ice-in date placed in the winter that contains `date`.
    func usualIceIn(lake: String, at date: Date) -> Date? {
        guard let parts = iceIn[lake]?.median.split(separator: "-").compactMap({ Int($0) }), parts.count == 2 else { return nil }
        let winter = Self.winter(of: date)
        return MinnesotaTime.calendar.date(from: DateComponents(year: parts[0] >= 7 ? winter : winter + 1, month: parts[0], day: parts[1], hour: 12))
    }
}

/// When a lake froze over, from DNR observers. It says nothing about thickness.
struct IceInStatus: Equatable {
    let reported: Date?
    let usual: Date?
    let years: Int
}

/// Air temperatures measured at the nearest weather station over the last three days.
struct RecentCold: Codable, Equatable {
    let station: String
    let hours: Int
    let hoursAboveFreezing: Int
    let highF: Double
    let lowF: Double
    let until: Date
    /// A few hours above freezing are enough to ask for more frequent testing.
    var thawed: Bool { hoursAboveFreezing >= 3 }
}

extension Species {
    static let iceTargets: [Self] = [.bluegill, .crappie, .perch, .walleye, .pike]

    /// Walleye and northern pike close on inland waters after the last Sunday in February; panfish stay open.
    static func winterClosing(at date: Date) -> Date {
        let calendar = MinnesotaTime.calendar, year = IceRecords.winter(of: date) + 1
        let march = calendar.date(from: DateComponents(year: year, month: 3, day: 1))!
        let weekday = calendar.component(.weekday, from: march)
        return calendar.date(byAdding: .day, value: weekday == 1 ? -6 : -(weekday - 2), to: march)!
    }
    /// The closing moment is midnight after that Sunday. Only the winter part of the season is modelled.
    func openForIce(at date: Date) -> Bool {
        guard self == .walleye || self == .pike else { return Self.iceTargets.contains(self) }
        let month = MinnesotaTime.calendar.component(.month, from: date)
        return month >= 6 || date < Self.winterClosing(at: date)
    }
}
