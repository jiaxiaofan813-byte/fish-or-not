import XCTest
@testable import FishOrNotCore

private struct Routes: RouteProviding {
    let now: Date
    func route(from origin: GeoPoint, to destination: GeoPoint) async throws -> RouteEstimate { .init(seconds: 900, distanceMeters: 9000, checkedAt: now) }
}
private struct Weather: ForecastProviding {
    let snapshot: ForecastSnapshot
    func forecast(at point: GeoPoint) async throws -> ForecastSnapshot { snapshot }
}
private struct Air: AirHistoryProviding {
    let value: AirHistory?
    func history(near point: GeoPoint, now: Date) async -> AirHistory? { value }
}
private struct Dates: IceInProviding {
    let dates: [String: Date]
    func reported(winter: Int) async -> [String: Date] { dates }
}

final class IceEstimateTests: XCTestCase {
    private func date(_ text: String) -> Date { NWSWeatherService.isoDate(text)! }
    private func day(_ text: String) -> Date { date(text + "T12:00:00-06:00") }
    private func history(_ first: String, _ means: String) -> AirHistory {
        .init(firstDay: MinnesotaTime.calendar.startOfDay(for: day(first)), meansF: means.split(separator: " ").map { Double($0)! })
    }
    private func steady(_ f: Double, days: Int, until now: Date) -> AirHistory {
        .init(firstDay: MinnesotaTime.calendar.date(byAdding: .day, value: -days, to: MinnesotaTime.calendar.startOfDay(for: now))!, meansF: Array(repeating: f, count: days))
    }

    // MARK: Against real ice

    /// ACIS daily means near Ely, fall 2026. Arrowhead Outdoors reported what anglers found.
    private var ely: AirHistory { history("2026-10-15", "45 41 38.5 48 48.5 45 50.5 50.5 51.5 60 47.5 39.5 34 40.5 44 33.5 39.5 45.5 53 51 50 40 30.5 35 40 38 46.5 45 33 27.5 26.5 31 36.5 43.5 43.5 46 40.5 46 42 24 15.5 19.5 27.5 26 28.5 32.5 24.5 24.5 36 37.5 33.5 29.5 29 26.5 24.5 28.5 33 24 25 24 12 14.5 11 20 17 16.5 25 21.5 20.5") }
    /// ACIS daily means at Lake Pepin before two Corps of Engineers drilling days.
    private var pepin2026: AirHistory { history("2025-10-15", "48.5 49.5 58 58.5 52.5 45 51 42.5 37 37 39.5 45 48.5 49 44 41 38 40 38 42.5 43.5 47.5 40 41 37.5 29 23.5 24 39 37.5 38.5 48 41 33.5 31.5 33 37.5 33.5 34 38.5 42.5 41 36 25 23 21.5 21.5 17.5 12.5 22.5 6 4.5 19 13.5 3.5 16.5 25.5 19.5 9 7 -6 1 13.5 27 30 18 12.5 13.5 17.5 29 28 28.5 28.5 32 33.5 22 8 20.5 17 9 9.5 16.5 23.5 26 30 30.5 29 27 20.5 22 31.5 27.5 12 19.5 20 4.5 2 -4.5 2.5 10.5 -5.5 -13.5 -12.5 -9 1.5 0.5 -1 -1 3.5 10 17.5 9.5 7.5 11.5 29.5 20.5 14.5 25 30.5 24 26 30.5 34 37.5 38") }
    private var pepin2020: AirHistory { history("2019-10-15", "44 45.5 40.5 45 55 49.5 51.5 51 40 42 33 39 40 38.5 30.5 33 28 30 36.5 30.5 37 31 26.5 18 14.5 21.5 33 23.5 11.5 12.5 23.5 26 32 38 35 33.5 36.5 39 31 27 34 36 39.5 33.5 26.5 25 31 32 20 19 28 26.5 29.5 24 29.5 31.5 11.5 -0.5 3.5 9.5 11.5 2 4.5 18 7.5 3.5 18 26 28 29.5 30.5 33.5 33 31 24.5 34 38 28.5 14.5 23.5 34 29.5 26.5 30 29 15 12.5 28 14.5 11 13 22 21 8.5 1 15 13 8.5 5 12.5 29.5 29.5 31.5 29 26.5 23 18 20 23.5 29 36.5 33 23 11.5 14.5 17 19 14 8 12") }
    /// Minneapolis, fall 2026, when DNR said open water was still common in the south.
    private var minneapolis: AirHistory { history("2026-10-15", "50 48.5 43.5 46 55 52.5 55 58.5 59 63 61.5 49.5 43.5 50 57 47.5 48 51.5 60 60.5 53.5 50 40 39 42 44 49 48 46 32.5 31.5 34 37.5 43.5 48 51.5 46 54 48.5 32 24 26.5 29.5 31 32 39.5 34.5 35 39.5 43 42.5 41.5 42.5 34.5 34.5 36 36 33.5 40 31 24 23.5 17.5 24 25.5 18.5 34.5 36 34.5 33 20 12 21.5 29") }

    func testEstimatesMatchWhatPeopleMeasured() throws {
        // Dec 9: 2 to 4 inches, only on shallow lakes. Small lakes have to come out as too thin, big ones as barely started.
        let early = try XCTUnwrap(IceEstimate.make(history: ely, on: day("2026-12-09"), small: true)), bigEarly = try XCTUnwrap(IceEstimate.make(history: ely, on: day("2026-12-09"), small: false))
        XCTAssertTrue(early.tooThin); XCTAssertTrue((4...5).contains(early.highInches)); XCTAssertTrue(bigEarly.tooThin); XCTAssertEqual(bigEarly.lowInches, 0)
        // Dec 16: as much as 6.
        XCTAssertTrue((6...7).contains(try XCTUnwrap(IceEstimate.make(history: ely, on: day("2026-12-16"), small: true)).highInches))
        // Dec 23: 2 to 7 across area lakes.
        let late = try XCTUnwrap(IceEstimate.make(history: ely, on: day("2026-12-23"), small: false))
        XCTAssertTrue((2...3).contains(late.lowInches)); XCTAssertTrue((7...8).contains(late.highInches)); XCTAssertFalse(late.tooThin); XCTAssertTrue(late.patchy)
        // Feb 17, 2026: 10 to 23, mostly in the teens. Feb 12, 2020: single digits to 17.
        let thick = try XCTUnwrap(IceEstimate.make(history: pepin2026, on: day("2026-02-17"), small: false)), mild = try XCTUnwrap(IceEstimate.make(history: pepin2020, on: day("2020-02-12"), small: false))
        XCTAssertTrue((9...11).contains(thick.lowInches)); XCTAssertTrue((18...23).contains(thick.highInches))
        XCTAssertTrue((7...9).contains(mild.lowInches)); XCTAssertTrue((15...17).contains(mild.highInches))
        for small in [true, false] { XCTAssertTrue(try XCTUnwrap(IceEstimate.make(history: minneapolis, on: day("2026-12-28"), small: small)).tooThin) }
    }

    // MARK: The method

    func testColderAndLongerNeverMeansThinner() throws {
        let now = day("2027-01-20")
        var last = -1.0
        for f in stride(from: 40.0, through: -10, by: -2) {
            let e = try XCTUnwrap(IceEstimate.make(history: steady(f, days: 60, until: now), on: now, small: false))
            XCTAssertLessThanOrEqual(e.low, e.high); XCTAssertGreaterThanOrEqual(e.high, last); last = e.high
            let small = try XCTUnwrap(IceEstimate.make(history: steady(f, days: 60, until: now), on: now, small: true))
            XCTAssertGreaterThanOrEqual(small.low, e.low); XCTAssertGreaterThanOrEqual(small.high, e.high)
        }
        let warm = try XCTUnwrap(IceEstimate.make(history: steady(40, days: 60, until: now), on: now, small: true))
        XCTAssertEqual(warm.highInches, 0); XCTAssertNil(warm.since); XCTAssertFalse(warm.thawing); XCTAssertTrue(warm.tooThin)
    }
    func testAWarmWeekHidesTheNumber() throws {
        let now = day("2027-02-20"), cold = steady(10, days: 60, until: now)
        XCTAssertFalse(try XCTUnwrap(IceEstimate.make(history: cold, on: now, small: true)).thawing)
        let thaw = AirHistory(firstDay: cold.firstDay, meansF: Array(repeating: 10, count: 53) + Array(repeating: 38, count: 7))
        XCTAssertTrue(try XCTUnwrap(IceEstimate.make(history: thaw, on: now, small: true)).thawing)
    }
    func testForecastDaysExtendTheHistory() throws {
        let now = date("2027-01-10T08:00:00-06:00"), past = steady(20, days: 20, until: now), calendar = MinnesotaTime.calendar
        let hours = (0..<120).map { i -> ForecastHour in
            let start = calendar.startOfDay(for: now).addingTimeInterval(Double(i) * 3600)
            return .init(start: start, end: start.addingTimeInterval(3600), fahrenheit: 0, windMPH: 5, rainPercent: 0, summary: "")
        }
        let later = calendar.date(byAdding: .day, value: 4, to: now)!
        let today = try XCTUnwrap(IceEstimate.make(history: past, forecast: hours, on: now, small: true)), next = try XCTUnwrap(IceEstimate.make(history: past, forecast: hours, on: later, small: true))
        XCTAssertEqual(today.high, IceEstimate.fast * (20.0 * 12).squareRoot(), accuracy: 0.001)
        XCTAssertEqual(next.high, IceEstimate.fast * (20.0 * 12 + 4 * 32).squareRoot(), accuracy: 0.001)
    }
    func testAReportedFreezeUpStartsTheCount() throws {
        let now = day("2027-01-10"), past = steady(12, days: 60, until: now), froze = day("2027-01-01")
        let e = try XCTUnwrap(IceEstimate.make(history: past, on: now, small: false, frozeOver: froze))
        XCTAssertTrue(e.reported); XCTAssertEqual(e.high, IceEstimate.fast * (9.0 * 20).squareRoot(), accuracy: 0.001)
        XCTAssertLessThan(e.high, try XCTUnwrap(IceEstimate.make(history: past, on: now, small: false)).high)
    }

    // MARK: The feed

    func testDailyFeedToleratesShortGapsOnly() throws {
        let first = AirHistoryService.firstDay(of: day("2026-12-28")), now = date("2026-10-25T09:00:00-05:00")
        XCTAssertTrue(MinnesotaTime.calendar.isDate(first, inSameDayAs: day("2026-10-15"))); XCTAssertEqual(first, AirHistoryService.firstDay(of: day("2027-02-01")))
        func feed(_ missing: Set<Int>) -> Data { Data(#"{"data":[\#((15...24).map { #"["2026-10-\#($0)",\#(missing.contains($0) ? "-999,-999" : "40,30")]"# }.joined(separator: ","))]}"#.utf8) }
        XCTAssertEqual(try AirHistoryService.parse(feed([]), firstDay: first, now: now).meansF, Array(repeating: 35, count: 10))
        XCTAssertEqual(try AirHistoryService.parse(feed([18, 24]), firstDay: first, now: now).meansF.count, 9)
        XCTAssertThrowsError(try AirHistoryService.parse(feed([20, 21, 22, 23, 24]), firstDay: first, now: now))
        XCTAssertThrowsError(try AirHistoryService.parse(feed([15, 16, 17, 18, 19, 20]), firstDay: first, now: now))
        XCTAssertThrowsError(try AirHistoryService.parse(Data(#"{"error":"bad"}"#.utf8), firstDay: first, now: now))
    }
    func testTheRequestCarriesOnlyARoundedLakePosition() throws {
        let now = day("2026-12-28"), request = try XCTUnwrap(AirHistoryService.request(place: "-93.3,44.9", from: AirHistoryService.firstDay(of: now), now: now))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(Set(body.keys), ["loc", "grid", "sdate", "edate", "elems"])
        XCTAssertEqual(body["loc"] as? String, "-93.3,44.9"); XCTAssertEqual(body["sdate"] as? String, "2026-10-15"); XCTAssertEqual(body["edate"] as? String, "2026-12-27")
        XCTAssertNil(request.url?.query)
    }

    // MARK: The answer

    private let origin = StartingPoint(name: "Minneapolis", coordinate: .init(latitude: 44.9778, longitude: -93.265), kind: .manual)
    private func plan(_ air: AirHistory?, measured: Set<String> = [], favorites: Set<String> = [], gust: Double = 9, temperature: Double = 18) async throws -> LiveAssessment {
        let now = date("2027-01-10T08:00:00-06:00"), first = MinnesotaTime.calendar.startOfDay(for: now)
        let hours = (0..<150).map { i in
            let start = first.addingTimeInterval(Double(i) * 3600)
            return ForecastHour(start: start, end: start.addingTimeInterval(3600), fahrenheit: temperature, windMPH: 6, rainPercent: 5, summary: "Mostly Sunny",
                                gustMPH: gust, windChillF: 10, visibilityMiles: 10, snowInches: 0, iceInches: 0)
        }
        var prefs = Preferences(); prefs.choose(.ice, at: now)
        if !favorites.isEmpty { prefs.searchScope = .favorites; prefs.favoriteWaterIDs = favorites }
        let snapshot = ForecastSnapshot(hours: hours, updatedAt: now, fetchedAt: now, sourceURL: URL(string: "https://api.weather.gov/test")!)
        return try await LiveRecommendationEngine(weather: Weather(snapshot: snapshot), routes: Routes(now: now), iceIn: Dates(dates: [:]), air: Air(value: air))
            .plan(catalog: WaterCatalog.bundled(), evidence: SpeciesEvidence.bundled(), origin: origin, preferences: prefs, gear: [], measured: measured, now: now)
    }
    private var now: Date { date("2027-01-10T08:00:00-06:00") }

    func testThinIceIsANoOnAPerfectDay() async throws {
        let thin = try await plan(steady(31, days: 60, until: now), temperature: 31)
        XCTAssertFalse(thin.goToday); XCTAssertNil(thin.best); XCTAssertEqual(thin.thinSkipped, thin.reachable)
        guard case .thinIce(_, let high) = thin.todayBlock else { return XCTFail("\(String(describing: thin.todayBlock))") }
        XCTAssertLessThan(high, 6)
        // Thin ice outranks the wind as the reason: the wind will pass sooner.
        let windy = try await plan(steady(31, days: 60, until: now), gust: 40)
        guard case .thinIce = windy.todayBlock else { return XCTFail("\(String(describing: windy.todayBlock))") }
    }
    func testAColdWeekAheadOpensALaterDay() async throws {
        let result = try await plan(steady(30, days: 40, until: now), temperature: 5)
        XCTAssertFalse(result.goToday)
        let best = try XCTUnwrap(result.best)
        XCTAssertGreaterThan(best.start, now.addingTimeInterval(86_400 / 2)); XCTAssertEqual(best.ice?.tooThin, false)
    }
    func testThickIceNeverOverrulesTheWeather() async throws {
        let calm = try await plan(steady(5, days: 60, until: now)), gale = try await plan(steady(5, days: 60, until: now), gust: 40)
        XCTAssertTrue(calm.goToday); XCTAssertEqual(calm.best?.ice?.patchy, false); XCTAssertEqual(calm.thinSkipped, 0)
        XCTAssertFalse(gale.goToday); XCTAssertEqual(gale.todayBlock, .gusts(40))
    }
    func testAThawDoesNotClaimAnEstimate() async throws {
        let now = date("2027-01-10T08:00:00-06:00"), cold = steady(12, days: 75, until: now)
        let used = try await plan(cold), thaw = try await plan(.init(firstDay: cold.firstDay, meansF: Array(cold.meansF.dropLast(7)) + Array(repeating: 38, count: 7)))
        XCTAssertEqual(used.best?.ice?.thawing, false); XCTAssertTrue(used.note.contains("ice estimate"), used.note)
        XCTAssertEqual(thaw.best?.ice?.thawing, true); XCTAssertFalse(thaw.note.contains("ice estimate"), thaw.note)
    }
    func testNoHistoryLeavesTheWeatherAnswerAlone() async throws {
        let result = try await plan(nil)
        XCTAssertTrue(result.goToday); XCTAssertNil(result.best?.ice)
    }
    func testAMeasurementBeatsTheEstimate() async throws {
        let open = try await plan(nil), lake = try XCTUnwrap(open.best?.water.id), thin = steady(31, days: 60, until: now)
        let guess = try await plan(thin, favorites: [lake], temperature: 31), taped = try await plan(thin, measured: [lake], favorites: [lake], temperature: 31)
        XCTAssertFalse(guess.goToday); XCTAssertTrue(taped.goToday); XCTAssertEqual(taped.thinSkipped, 0)
    }

    /// Opt-in: the real feed.
    func testRealAirHistory() async throws {
        guard ProcessInfo.processInfo.environment["FISH_OR_NOT_NETWORK_TEST"] == "1" else { throw XCTSkip("Opt-in real network smoke test") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = AirHistoryService(cacheDirectory: directory)
        for (name, lat, lon) in [("Ely", 47.90, -91.87), ("Bemidji", 47.47, -94.88), ("Minneapolis", 44.94, -93.26), ("Baudette", 48.71, -94.60)] {
            let past = await service.history(near: .init(latitude: lat, longitude: lon), now: .now), value = try XCTUnwrap(past, name)
            let small = IceEstimate.make(history: value, on: .now, small: true), large = IceEstimate.make(history: value, on: .now, small: false)
            print("REAL_ICE_ESTIMATE:", name, value.meansF.count, "small", small?.text ?? "", small?.tooThin ?? "", "large", large?.text ?? "", large?.tooThin ?? "")
        }
    }
}
