import Foundation

/// Daily mean air temperatures at one place since fall, one value per day with no gaps.
struct AirHistory: Codable, Equatable {
    let firstDay: Date
    let meansF: [Double]
}

/// A rough range for ice grown since freeze-up, worked out from air temperature alone. It is never a measurement:
/// it can turn a trip down, and it never says ice will hold anyone.
struct IceEstimate: Equatable {
    /// Inches of clear ice in a slow and in a fast spot.
    let low: Double
    let high: Double
    /// The day this freeze started, or the day DNR observers reported the lake frozen over.
    let since: Date?
    let reported: Bool
    /// More thaw than freeze over the last week. Ice loses strength before it loses thickness, so no number is shown.
    let thawing: Bool

    var lowInches: Int { Int(low) }
    var highInches: Int { Int(high.rounded()) }
    /// The middle of the range is under the walking minimum.
    var tooThin: Bool { (low + high) / 2 < IceGuide.walk }
    /// Some spots may still be under the walking minimum.
    var patchy: Bool { low < IceGuide.walk }
    /// "3–7 in"
    var text: String { L10n.text("%d–%d in", lowInches, highInches) }

    /// USACE's degree-day method, thickness = C × √(freezing degree days), usually uses C from 0.3 to 0.6. The top is held at 0.55
    /// because that is where measurements stopped; see docs/ICE_FISHING.md.
    static let slow = 0.3, fast = 0.55
    /// Freezing degree days that pass before ice forms. Small shallow lakes go first, big or deep ones much later.
    static let smallLag = (slow: 50.0, fast: 0.0), largeLag = (slow: 150.0, fast: 50.0)

    /// The estimate for the morning of `date`. Days after the history ends come from the forecast.
    static func make(history: AirHistory, forecast: [ForecastHour] = [], on date: Date, small: Bool, frozeOver: Date? = nil) -> IceEstimate? {
        let calendar = MinnesotaTime.calendar, target = calendar.startOfDay(for: date)
        guard var last = history.meansF.last else { return nil }
        let byDay = Dictionary(grouping: forecast) { calendar.startOfDay(for: $0.start) }
        let frozen = frozeOver.map { calendar.startOfDay(for: $0) }
        var total = 0.0, since: Date?, week: [Double] = [], index = 0
        while let day = calendar.date(byAdding: .day, value: index, to: calendar.startOfDay(for: history.firstDay)), day < target {
            if index < history.meansF.count { last = history.meansF[index] }
            // Half a day of forecast is enough for a mean; otherwise the day before stands in.
            else if let hours = byDay[day], hours.count >= 12 { last = hours.map(\.fahrenheit).reduce(0, +) / Double(hours.count) }
            index += 1
            week = Array((week + [32 - last]).suffix(7))
            if let frozen, day < frozen { continue }
            total = max(0, total + 32 - last)
            since = total == 0 ? nil : since ?? day
        }
        guard index >= 7 else { return nil }
        let lag = frozen != nil ? (slow: 0.0, fast: 0.0) : small ? smallLag : largeLag
        return .init(low: slow * max(0, total - lag.slow).squareRoot(), high: fast * max(0, total - lag.fast).squareRoot(),
                     since: frozen ?? since, reported: frozen != nil, thawing: total > 0 && week.reduce(0, +) < 0)
    }
}

extension WaterRecord {
    /// Only lakes DNR records as both small and shallow count as early to freeze. Unknown size counts as large.
    var freezesEarly: Bool { (areaAcres ?? .infinity) <= 200 && (maxDepthFeet ?? .infinity) <= 35 }
}

protocol AirHistoryProviding: Sendable {
    func history(near point: GeoPoint, now: Date) async -> AirHistory?
}

/// What a lake's own page needs to show an estimate for today.
struct IceEstimator: Sendable {
    static let live = IceEstimator(air: AirHistoryService.shared, iceIn: IceInService.shared)
    let air: any AirHistoryProviding
    let iceIn: (any IceInProviding)?

    func today(for water: WaterRecord, now: Date) async -> IceEstimate? {
        guard let records = try? IceRecords.bundled(), records.allowsIceTrip(lake: water.lakeNumber), let access = water.accessPoints.first else { return nil }
        async let history = air.history(near: .init(latitude: access.latitude, longitude: access.longitude), now: now)
        async let frozen = iceIn?.reported(winter: IceRecords.winter(of: now))[water.lakeNumber]
        guard let past = await history else { return nil }
        return .make(history: past, on: now, small: water.freezesEarly, frozeOver: await frozen)
    }
}
