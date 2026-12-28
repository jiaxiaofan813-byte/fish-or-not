import Foundation

/// What an ice-fishing window will feel like. Weather only: nothing here describes the ice.
struct WinterWindow: Equatable {
    enum Light: Equatable { case dawn, dusk }
    let feelsLikeF: Double
    let gustMPH: Double
    let snowInches: Double
    /// True when any hour of the window is above freezing.
    let thaw: Bool
    /// Set when the window touches sunrise or sunset, when DNR says fish are often on the move.
    let light: Light?
    /// False when the detailed NWS grid was unavailable, so gusts and visibility could not be checked.
    let detailed: Bool
}

/// The main reason today is a no.
enum IceBlock: Hashable {
    case tooLate, windChill(Int), gusts(Int), visibility, storm, heavySnow, rough
    /// The ice estimate for today, in whole inches.
    case thinIce(Int, Int)

    var message: String {
        switch self {
        case .tooLate: return L10n.text("Not enough light left today for the drive and your trip.")
        case .windChill(let f): return L10n.text("Wind chill down to %@ today.", L10n.temperature(f))
        case .gusts(let mph): return L10n.text("Gusts up to %@ today.", L10n.wind(mph))
        case .visibility: return L10n.text("Visibility drops below a mile today.")
        case .storm: return L10n.text("Storms, sleet or freezing rain today.")
        case .heavySnow: return L10n.text("Heavy snow today.")
        case .rough: return L10n.text("Cold and wind together make today a rough one.")
        case .thinIce(_, 0): return L10n.text("It has not been cold long enough for ice.")
        case .thinIce(let low, let high): return L10n.text("The ice is probably too thin: %d–%d in by our estimate. You need 4 everywhere you walk.", low, high)
        }
    }
    fileprivate var kind: Int {
        switch self { case .tooLate: 0; case .windChill: 1; case .gusts: 2; case .visibility: 3; case .storm: 4; case .heavySnow: 5; case .rough: 6; case .thinIce: 7 }
    }
}

enum IceRules {
    enum Outcome: Equatable { case good(score: Int, WinterWindow), blocked(IceBlock) }

    /// NWS: at this wind chill exposed skin can freeze in 30 minutes. No shelter changes that on the walk out.
    static let frostbiteWindChill = -19.0
    static let openAirWindChill = 0.0
    static func gustLimit(shelter: Bool) -> Double { shelter ? 30 : 20 }
    static let lightMargin: TimeInterval = 3600

    /// NWS wind chill formula, defined at or below 50°F with wind above 3 mph.
    static func windChill(fahrenheit t: Double, mph v: Double) -> Double {
        guard t <= 50, v > 3 else { return t }
        let p = pow(v, 0.16)
        return 35.74 + 0.6215 * t - 35.75 * p + 0.4275 * t * p
    }

    static func assess(_ hours: ArraySlice<ForecastHour>, shelter: Bool, sun: DateInterval) -> Outcome {
        let chill = hours.map { $0.windChillF ?? windChill(fahrenheit: $0.fahrenheit, mph: $0.windMPH) }.min() ?? 0
        let gust = hours.map { max($0.gustMPH ?? 0, $0.windMPH) }.max() ?? 0
        let snow = hours.compactMap(\.snowInches).reduce(0, +)
        if hours.contains(where: \.winterStorm) { return .blocked(.storm) }
        if chill <= frostbiteWindChill || (!shelter && chill < openAirWindChill) { return .blocked(.windChill(Int(chill.rounded()))) }
        if gust > gustLimit(shelter: shelter) { return .blocked(.gusts(Int(gust.rounded()))) }
        if hours.contains(where: { ($0.visibilityMiles ?? 10) < 1 }) { return .blocked(.visibility) }
        if snow >= 2 { return .blocked(.heavySnow) }

        let thaw = hours.contains { $0.fahrenheit > 32 }, rain = hours.map(\.rainPercent).max() ?? 0
        let start = hours.first!.start, end = hours.last!.end
        func touches(_ moment: Date) -> Bool { start < moment.addingTimeInterval(lightMargin) && end > moment.addingTimeInterval(-lightMargin) }
        let light: WinterWindow.Light? = touches(sun.end) ? .dusk : touches(sun.start) ? .dawn : nil
        var score = 100.0
        score -= max(0, gust - 5) * (shelter ? 0.6 : 1.2)
        score -= max(0, 20 - chill) * (shelter ? 0.4 : 1.0)
        score -= rain * (thaw ? 0.35 : 0.1) + snow * 8 + (thaw ? 8 : 0)
        score += light == nil ? 0 : 8
        let value = min(100, max(0, Int(score.rounded())))
        guard value >= 65 else { return .blocked(.rough) }
        return .good(score: value, .init(feelsLikeF: chill, gustMPH: gust, snowInches: snow, thaw: thaw, light: light,
                                         detailed: hours.allSatisfy { $0.gustMPH != nil }))
    }

    /// Every start time in the next five days that leaves an hour of twilight at most on either side of the sun.
    static func windows(water: WaterRecord, access: AccessPoint, mode: Access, route: RouteEstimate, forecast: ForecastSnapshot,
                        species: (Date) -> Species?, evidence: SpeciesEvidence, duration: Int, shelter: Bool,
                        gear: [GearItem], now: Date) -> (candidates: [LiveCandidate], today: IceBlock?) {
        guard (1...4).contains(duration) else { return ([], nil) }
        let calendar = MinnesotaTime.calendar, point = GeoPoint(latitude: access.latitude, longitude: access.longitude)
        let horizon = calendar.date(byAdding: .day, value: 5, to: calendar.startOfDay(for: now))!
        let arrival = now.addingTimeInterval(route.seconds + 15 * 60), hours = forecast.hours
        var results: [LiveCandidate] = [], blocks: [IceBlock] = []
        for i in hours.indices {
            let start = hours[i].start, end = start.addingTimeInterval(Double(duration) * 3600)
            guard start >= arrival, end <= horizon, let sun = Daylight.interval(on: start, at: point),
                  start >= sun.start.addingTimeInterval(-lightMargin), end <= sun.end.addingTimeInterval(lightMargin) else { continue }
            let window = hours[i...].prefix { $0.start < end }
            guard (window.last?.end ?? .distantPast) >= end,
                  zip(window, window.dropFirst()).allSatisfy({ abs($0.0.end.timeIntervalSince($0.1.start)) < 1 }) else { continue }
            switch assess(window, shelter: shelter, sun: sun) {
            case .blocked(let block):
                if calendar.isDate(start, inSameDayAs: now) { blocks.append(block) }
            case .good(let score, let winter):
                guard let target = species(start) else { continue }
                results.append(.init(water: water, accessPoint: access, route: route, forecast: forecast, start: start, end: end, score: score,
                                     species: target, evidence: evidence,
                                     fahrenheit: window.map(\.fahrenheit).reduce(0, +) / Double(window.count),
                                     windMPH: window.map(\.windMPH).max()!, rainPercent: window.map(\.rainPercent).max()!,
                                     gear: .make(species: target, inventory: gear), mode: mode, winter: winter))
            }
        }
        guard !results.contains(where: { calendar.isDate($0.start, inSameDayAs: now) }) else { return (results, nil) }
        // Report the reason that ruled out most of today, using its first example for the number.
        let common = Dictionary(grouping: blocks, by: \.kind).values.max { $0.count == $1.count ? $0[0].kind > $1[0].kind : $0.count < $1.count }
        return (results, common?.first ?? .tooLate)
    }
}

extension ForecastHour {
    /// Snow alone is part of winter fishing; ice falling from the sky and lightning are not.
    var winterStorm: Bool {
        let text = summary.lowercased()
        return ["thunder", "sleet", "freezing", "blizzard", "ice pellets", "wintry mix"].contains { text.contains($0) } || (iceInches ?? 0) >= 0.01
    }
}
