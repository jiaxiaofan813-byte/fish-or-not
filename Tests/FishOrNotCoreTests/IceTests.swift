import XCTest
@testable import FishOrNotCore

private struct IceRoutes: RouteProviding {
    let now: Date
    func route(from origin: GeoPoint, to destination: GeoPoint) async throws -> RouteEstimate { .init(seconds: 900, distanceMeters: 9000, checkedAt: now) }
}
private struct IceWeather: ForecastProviding {
    let snapshot: ForecastSnapshot
    func forecast(at point: GeoPoint) async throws -> ForecastSnapshot { snapshot }
}
private struct IceDates: IceInProviding {
    let dates: [String: Date]
    func reported(winter: Int) async -> [String: Date] { winter == 2026 ? dates : [:] }
}

final class IceTests: XCTestCase {
    private func date(_ text: String) -> Date { NWSWeatherService.isoDate(text)! }
    private var morning: Date { date("2027-01-10T08:00:00-06:00") }
    private var origin: StartingPoint { .init(name: "Minneapolis", coordinate: .init(latitude: 44.9778, longitude: -93.265), kind: .manual) }

    private func hours(from now: Date, _ change: (Date, inout ForecastHour) -> Void = { _, _ in }) -> [ForecastHour] {
        let first = MinnesotaTime.calendar.dateInterval(of: .hour, for: now)!.start
        return (0..<144).map { i in
            let start = first.addingTimeInterval(Double(i) * 3600)
            var hour = ForecastHour(start: start, end: start.addingTimeInterval(3600), fahrenheit: 18, windMPH: 6, rainPercent: 5, summary: "Mostly Sunny",
                                    gustMPH: 9, windChillF: 10, visibilityMiles: 10, snowInches: 0, iceInches: 0)
            change(start, &hour)
            return hour
        }
    }
    private func plan(at now: Date? = nil, shelter: Bool = false, species: Species = .any, favorites: Set<String> = [], iceIn: [String: Date] = [:],
                      _ change: (Date, inout ForecastHour) -> Void = { _, _ in }) async throws -> LiveAssessment {
        let now = now ?? morning
        var prefs = Preferences()
        prefs.choose(.ice, at: now); prefs.hasShelter = shelter; prefs.species = species
        if !favorites.isEmpty { prefs.searchScope = .favorites; prefs.favoriteWaterIDs = favorites }
        let snapshot = ForecastSnapshot(hours: hours(from: now, change), updatedAt: now, fetchedAt: now, sourceURL: URL(string: "https://api.weather.gov/test")!)
        return try await LiveRecommendationEngine(weather: IceWeather(snapshot: snapshot), routes: IceRoutes(now: now), iceIn: IceDates(dates: iceIn))
            .plan(catalog: WaterCatalog.bundled(), evidence: SpeciesEvidence.bundled(), origin: origin, preferences: prefs, gear: [], now: now)
    }
    private func isToday(_ value: Date) -> Bool { MinnesotaTime.calendar.isDate(value, inSameDayAs: morning) }

    // MARK: Thickness

    func testThicknessVerdictsFollowTheDNRMinimums() {
        func verdict(_ inches: Double, _ kind: IceKind = .clear) -> IceReading.Verdict { IceReading(waterID: nil, waterName: "", inches: inches, kind: kind).verdict }
        XCTAssertEqual([0, 3.5, 4, 5.5, 6, 24].map { verdict($0) }, [.stayOff, .stayOff, .keepMoving, .keepMoving, .setUp, .setUp])
        XCTAssertEqual([4, 7.5, 8, 11.5, 12].map { verdict($0, .white) }, [.stayOff, .stayOff, .keepMoving, .keepMoving, .setUp])
    }
    func testVehiclesAreNeverApproved() {
        for load in IceGuide.loads where ["car", "truck"].contains(load.id) {
            for inches in stride(from: 0.0, through: 24, by: 0.5) { XCTAssertEqual(IceGuide.status(of: load, clearInches: inches), .reference) }
        }
        let sled = IceGuide.loads.first { $0.id == "snowmobile" }!
        XCTAssertEqual([4.5, 5, 6.5, 7].map { IceGuide.status(of: sled, clearInches: $0) }, [.below, .lowEnd, .lowEnd, .meets])
    }
    func testNoIceTextClaimsSafety() throws {
        // The app may say a number meets a minimum. It may never say the ice is safe.
        for (_, value) in try englishStrings() where value.lowercased().contains("safe") {
            XCTAssertNil(value.range(of: #"\b(ice|it) is safe\b|\bsafe ice\b|\bsafe to\b"#, options: [.regularExpression, .caseInsensitive]), value)
        }
    }
    private func englishStrings() throws -> [String: String] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../FishOrNot/Localizable.xcstrings")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try XCTUnwrap(json["strings"] as? [String: Any]).reduce(into: [:]) { $0[$1.key] = $1.key }
    }

    // MARK: Weather

    func testWindChillMatchesTheNWSExample() {
        XCTAssertEqual(IceRules.windChill(fahrenheit: 0, mph: 15), -19, accuracy: 0.6)
        XCTAssertEqual(IceRules.windChill(fahrenheit: 20, mph: 2), 20)
    }
    func testACalmColdDayIsAYesAndPrefersTheEveningLight() async throws {
        let result = try await plan()
        let best = try XCTUnwrap(result.best)
        XCTAssertTrue(result.goToday)
        XCTAssertNil(result.todayBlock)
        XCTAssertEqual(result.season, .ice)
        XCTAssertNotNil(best.winter?.light)
        let sun = try XCTUnwrap(Daylight.interval(on: best.start, at: .init(latitude: best.accessPoint.latitude, longitude: best.accessPoint.longitude)))
        XCTAssertGreaterThanOrEqual(best.start, sun.start.addingTimeInterval(-3600))
        XCTAssertLessThanOrEqual(best.end, sun.end.addingTimeInterval(3600))
        XCTAssertTrue(Species.iceTargets.contains(best.species))
    }
    func testDangerousColdIsANoEvenWithAShelter() async throws {
        let shelter = try await plan(shelter: true) { if self.isToday($0) { $1.windChillF = -24 } }
        XCTAssertFalse(shelter.goToday)
        XCTAssertEqual(shelter.todayBlock, .windChill(-24))
        XCTAssertFalse(isToday(try XCTUnwrap(shelter.best).start))
    }
    func testShelterOpensUpColdAndWindyDays() async throws {
        for change in [{ (hour: inout ForecastHour) in hour.windChillF = -8 }, { (hour: inout ForecastHour) in hour.gustMPH = 26 }] {
            let without = try await plan { _, hour in change(&hour) }, with = try await plan(shelter: true) { _, hour in change(&hour) }
            XCTAssertFalse(without.goToday); XCTAssertNil(without.best)
            XCTAssertTrue(with.goToday)
        }
        let gale = try await plan(shelter: true) { _, hour in hour.gustMPH = 34 }
        XCTAssertEqual(gale.todayBlock, .gusts(34))
    }
    func testStormsWhiteoutsAndHeavySnowAreNoes() async throws {
        let cases: [(IceBlock, (inout ForecastHour) -> Void)] = [
            (.storm, { $0.summary = "Freezing Rain Likely" }), (.storm, { $0.iceInches = 0.05 }),
            (.visibility, { $0.visibilityMiles = 0.5 }), (.heavySnow, { $0.snowInches = 1.2 })
        ]
        for (expected, change) in cases {
            let result = try await plan(shelter: true) { _, hour in change(&hour) }
            XCTAssertEqual(result.todayBlock, expected); XCTAssertNil(result.best)
        }
        let flurries = try await plan { _, hour in hour.summary = "Chance Flurries"; hour.snowInches = 0.05; hour.rainPercent = 30 }
        XCTAssertTrue(flurries.goToday)
    }
    func testAThawStillAllowsATripButIsFlagged() async throws {
        let result = try await plan { _, hour in hour.fahrenheit = 36; hour.windChillF = 30 }
        XCTAssertTrue(result.goToday)
        XCTAssertEqual(result.best?.winter?.thaw, true)
    }
    func testMissingDetailFallsBackToSustainedWindAndTheFormula() async throws {
        let result = try await plan { _, hour in hour.gustMPH = nil; hour.windChillF = nil; hour.visibilityMiles = nil; hour.snowInches = nil; hour.iceInches = nil }
        let winter = try XCTUnwrap(result.best?.winter)
        XCTAssertFalse(winter.detailed)
        XCTAssertEqual(winter.gustMPH, 6)
        XCTAssertEqual(winter.feelsLikeF, IceRules.windChill(fahrenheit: 18, mph: 6), accuracy: 0.01)
    }
    func testLateInTheDayPointsToTomorrow() async throws {
        let result = try await plan(at: date("2027-01-10T17:30:00-06:00"))
        XCTAssertFalse(result.goToday)
        XCTAssertEqual(result.todayBlock, .tooLate)
        XCTAssertNotNil(result.best)
    }

    func testNothingInRangeDoesNotBlameTheWeather() async throws {
        let result = try await plan(favorites: ["mn-none"])
        XCTAssertEqual(result.reachable, 0); XCTAssertNil(result.best); XCTAssertNil(result.todayBlock)
    }

    // MARK: Lakes and seasons

    func testAeratedAndMovingWatersAreNeverRecommended() async throws {
        let records = try IceRecords.bundled(), catalog = try WaterCatalog.bundled()
        let reachable = catalog.waters.filter { !$0.accessPoints.isEmpty }
        XCTAssertGreaterThan(reachable.filter { records.aerated.contains($0.lakeNumber) }.count, 100)
        for name in ["Superior", "Pepin", "St. Anthony Falls Pool", "St. Croix"] {
            let water = try XCTUnwrap(reachable.first { $0.name == name })
            XCTAssertFalse(records.allowsIceTrip(lake: water.lakeNumber), name)
            let result = try await plan(favorites: [water.id])
            XCTAssertNil(result.best, name)
        }
        let aerated = try XCTUnwrap(reachable.first { records.aerated.contains($0.lakeNumber) && $0.supportedAccess.contains(.shore) })
        let result = try await plan(favorites: [aerated.id])
        XCTAssertEqual(result.compared, 0)
    }
    func testIceAccessAvoidsRiverAndDamSites() throws {
        for water in try WaterCatalog.bundled().waters {
            guard let access = water.iceAccess(from: origin.coordinate, at: morning) else { continue }
            XCTAssertNil(access.name.lowercased().range(of: #"\b(river|creek|dam)\b"#, options: .regularExpression), access.name)
        }
    }
    func testWalleyeAndPikeCloseAfterTheLastSundayOfFebruary() async throws {
        for (last, first) in [("2026-02-22T23:00:00-06:00", "2026-02-23T01:00:00-06:00"), ("2027-02-28T23:00:00-06:00", "2027-03-01T01:00:00-06:00"), ("2028-02-27T23:00:00-06:00", "2028-02-28T01:00:00-06:00")] {
            for species in [Species.walleye, .pike] {
                XCTAssertTrue(species.openForIce(at: date(last))); XCTAssertFalse(species.openForIce(at: date(first)))
            }
            XCTAssertTrue(Species.crappie.openForIce(at: date(first)))
        }
        let march = try await plan(at: date("2027-03-02T08:00:00-06:00"), species: .walleye)
        XCTAssertEqual(march.compared, 0)
        // Planning on the last weekend must not offer a walleye trip after closing day.
        let closing = try await plan(at: date("2027-02-27T08:00:00-06:00"), species: .walleye) { start, hour in
            if start < self.date("2027-03-01T00:00:00-06:00") { hour.windChillF = -30 }
        }
        XCTAssertNil(closing.best)
    }
    func testSeasonFollowsTheCalendarUntilSomeoneChooses() {
        var prefs = Preferences()
        XCTAssertEqual(prefs.season(at: date("2026-12-28T12:00:00-06:00")), .ice)
        XCTAssertEqual(prefs.season(at: date("2027-06-28T12:00:00-05:00")), .openWater)
        prefs.choose(.openWater, at: date("2026-12-28T12:00:00-06:00"))
        XCTAssertEqual(prefs.season(at: date("2027-01-28T12:00:00-06:00")), .openWater)
        XCTAssertEqual(prefs.season(at: date("2027-12-28T12:00:00-06:00")), .ice)
        prefs.choose(.ice, at: date("2027-03-30T12:00:00-05:00"))
        XCTAssertEqual(prefs.season(at: date("2027-04-02T12:00:00-05:00")), .openWater)
    }
    func testIceInHistoryAndThisWintersReport() async throws {
        let records = try IceRecords.bundled()
        XCTAssertGreaterThan(records.iceIn.count, 400)
        let minnewawa = try XCTUnwrap(records.usualIceIn(lake: "01003300", at: morning))
        XCTAssertTrue(MinnesotaTime.calendar.isDate(minnewawa, inSameDayAs: date("2026-11-24T12:00:00-06:00")))
        let catalog = try WaterCatalog.bundled()
        let gills = Set(try SpeciesEvidence.bundled().filter { $0.supported.contains(.bluegill) }.map(\.lakeNumber))
        let lake = try XCTUnwrap(catalog.waters.first { water in
            records.iceIn[water.lakeNumber] != nil && gills.contains(water.lakeNumber) && records.allowsIceTrip(lake: water.lakeNumber)
                && water.iceAccess(from: origin.coordinate, at: morning) != nil
        })
        let reported = date("2026-12-04T12:00:00-06:00")
        let result = try await plan(favorites: [lake.id], iceIn: [lake.lakeNumber: reported])
        XCTAssertEqual(result.iceIn?.reported, reported)
        XCTAssertNotNil(result.iceIn?.usual)
    }

    // MARK: Feeds

    func testTheGridCanStandInForTheHourlyPage() throws {
        func grid(_ weather: String) -> Data {
            Data((#"{"properties":{"updateTime":"2026-12-28T04:07:31+00:00","temperature":{"uom":"wmoUnit:degC","values":[{"validTime":"2026-12-28T04:00:00+00:00/PT3H","value":-10}]},"windSpeed":{"uom":"wmoUnit:km_h-1","values":[{"validTime":"2026-12-28T04:00:00+00:00/PT3H","value":16.09344}]},"probabilityOfPrecipitation":{"uom":"wmoUnit:percent","values":[{"validTime":"2026-12-28T04:00:00+00:00/PT2H","value":40}]}"# + weather + "}}").utf8)
        }
        let url = URL(string: "https://api.weather.gov/test")!, start = date("2026-12-28T04:00:00+00:00")
        let result = try NWSWeatherService.parseGrid(grid(#","weather":{"values":[{"validTime":"2026-12-28T04:00:00+00:00/PT1H","value":[{"weather":null}]},{"validTime":"2026-12-28T05:00:00+00:00/PT2H","value":[{"weather":"freezing_rain"},{"weather":"snow"}]}]}"#), source: url, fetchedAt: start)
        // The third hour has no precipitation chance, so it is left out instead of counting as zero.
        XCTAssertEqual(result.hours.map(\.start), [start, start.addingTimeInterval(3600)])
        XCTAssertEqual(result.hours.map { Int($0.fahrenheit.rounded()) }, [14, 14]); XCTAssertEqual(result.hours.map { Int($0.windMPH.rounded()) }, [10, 10])
        XCTAssertEqual(result.hours.map(\.rainPercent), [40, 40]); XCTAssertEqual(result.hours.map(\.winterStorm), [false, true])
        // A grid that says nothing about the weather must not read as a calm day.
        XCTAssertThrowsError(try NWSWeatherService.parseGrid(grid(""), source: url, fetchedAt: start))
    }

    func testGridDetailLandsOnTheRightHours() throws {
        XCTAssertEqual(NWSWeatherService.interval("2026-12-28T04:00:00+00:00/P1DT6H")?.duration, 30 * 3600)
        XCTAssertEqual(NWSWeatherService.interval("2026-12-28T04:00:00+00:00/P2D")?.duration, 48 * 3600)
        XCTAssertNil(NWSWeatherService.interval("2026-12-28T04:00:00+00:00"))
        let start = date("2026-12-28T04:00:00+00:00")
        let snapshot = ForecastSnapshot(hours: (0..<4).map { i in
            let s = start.addingTimeInterval(Double(i) * 3600)
            return .init(start: s, end: s.addingTimeInterval(3600), fahrenheit: 10, windMPH: 5, rainPercent: 0, summary: "Snow")
        }, updatedAt: start, fetchedAt: start, sourceURL: URL(string: "https://api.weather.gov/test")!)
        let json = #"{"properties":{"windGust":{"uom":"wmoUnit:km_h-1","values":[{"validTime":"2026-12-28T04:00:00+00:00/PT2H","value":32.18688},{"validTime":"2026-12-28T06:00:00+00:00/PT1H","value":16.09344}]},"windChill":{"uom":"wmoUnit:degC","values":[{"validTime":"2026-12-28T04:00:00+00:00/PT4H","value":-20}]},"visibility":{"uom":"wmoUnit:m","values":[{"validTime":"2026-12-28T05:00:00+00:00/PT1H","value":804.672}]},"snowfallAmount":{"uom":"wmoUnit:mm","values":[{"validTime":"2026-12-28T04:00:00+00:00/PT2H","value":50.8}]}}}"#
        let merged = try NWSWeatherService.merge(Data(json.utf8), into: snapshot).hours
        XCTAssertEqual(merged.map { $0.gustMPH.map { Int($0.rounded()) } }, [20, 20, 10, nil])
        XCTAssertEqual(merged[3].windChillF ?? 0, -4, accuracy: 0.01)
        XCTAssertEqual(merged[1].visibilityMiles ?? 0, 0.5, accuracy: 0.01)
        XCTAssertEqual(merged[0].snowInches ?? 0, 1, accuracy: 0.01)
        XCTAssertNil(merged[0].iceInches)
    }
    func testStationHistoryCountsHoursNotReadings() throws {
        let now = date("2026-12-28T12:00:00-06:00")
        // Every ten minutes for three days; the last five hours are above freezing.
        let items = (0..<432).map { i -> String in
            let time = ISO8601DateFormatter().string(from: now.addingTimeInterval(-Double(i) * 600 - 60))
            return #"{"properties":{"timestamp":"\#(time)","temperature":{"unitCode":"wmoUnit:degC","value":\#(i < 30 ? 2 : -8)}}}"#
        }
        let cold = try NWSWeatherService.parseCold(Data(#"{"features":[\#(items.joined(separator: ","))]}"#.utf8), station: "Test", now: now)
        XCTAssertTrue((71...73).contains(cold.hours)); XCTAssertTrue((5...6).contains(cold.hoursAboveFreezing)); XCTAssertTrue(cold.thawed)
        XCTAssertThrowsError(try NWSWeatherService.parseCold(Data(#"{"features":[\#(items.prefix(60).joined(separator: ","))]}"#.utf8), station: "Test", now: now))
    }
    func testIceInFeedAcceptsAnEmptyWinter() throws {
        XCTAssertEqual(try IceInService.parse(Data(#"{"message":"Search returned no results.","status":"ERROR","results":null}"#.utf8), winter: 2026), [:])
        let dates = try IceInService.parse(Data(#"{"results":[{"id":"01003300","ice_in_date":"2025-11-29"},{"id":"01006200","ice_in_date":"2015-12-03"},{"id":"1","ice_in_date":"2025-12-03"}]}"#.utf8), winter: 2025)
        XCTAssertEqual(Array(dates.keys), ["01003300"])
    }
    func testPackingListMatchesFishIceAndShelter() {
        let safety = Set(["float", "picks", "chisel", "tape", "whistle", "cleats", "phone"])
        for species in Species.iceTargets {
            let ids = IcePack.items(species: species, shelter: false, feelsLikeF: 20, reading: nil).map(\.id)
            XCTAssertTrue(safety.isSubset(of: Set(ids))); XCTAssertEqual(Set(ids).count, ids.count)
            XCTAssertFalse(ids.contains("co"))
        }
        XCTAssertEqual(IcePack.augerInches(for: .pike), 8); XCTAssertEqual(IcePack.augerInches(for: .walleye), 6)
        XCTAssertTrue(IcePack.items(species: .perch, shelter: true, feelsLikeF: nil, reading: nil).contains { $0.id == "co" })
        func ids(_ inches: Double) -> Set<String> { Set(IcePack.items(species: .perch, shelter: false, feelsLikeF: nil, reading: .init(waterID: nil, waterName: "", inches: inches, kind: .clear)).map(\.id)) }
        XCTAssertTrue(ids(4).isSuperset(of: ["light-sled", "hand-auger"])); XCTAssertTrue(ids(12).isSuperset(of: ["sled", "power-auger"]))
        XCTAssertTrue(ids(2).isDisjoint(with: ["light-sled", "sled", "hand-auger", "power-auger"]))
    }
    @MainActor func testReadingsPersistAndOnlyTodayCounts() {
        let suite = "ice.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppStore(defaults: defaults)
        store.save(IceReading(waterID: "a", waterName: "A", inches: 9, kind: .clear, measuredAt: .now.addingTimeInterval(-86_400)))
        XCTAssertNil(store.todaysReading(for: "a"))
        store.save(IceReading(waterID: "a", waterName: "A", inches: 3, kind: .clear))
        store.togglePacked("picks"); store.preferences.hasShelter = true; store.preferences.choose(.openWater)
        let restored = AppStore(defaults: defaults)
        XCTAssertEqual(restored.todaysReading(for: "a")?.inches, 3)
        XCTAssertEqual(restored.readings(for: "a").count, 2)
        XCTAssertEqual(restored.packed, ["picks"]); XCTAssertEqual(restored.preferences, store.preferences)
    }

    /// Opt-in: real NWS and DNR answers with a fixed drive time.
    func testRealServicesPlanAnIceTrip() async throws {
        guard ProcessInfo.processInfo.environment["FISH_OR_NOT_NETWORK_TEST"] == "1" else { throw XCTSkip("Opt-in real network smoke test") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date()
        var prefs = Preferences(); prefs.choose(.ice, at: now)
        let result = try await LiveRecommendationEngine(weather: NWSWeatherService(cacheDirectory: directory), routes: IceRoutes(now: now), iceIn: IceInService(cacheDirectory: directory), air: AirHistoryService(cacheDirectory: directory))
            .plan(catalog: WaterCatalog.bundled(), evidence: SpeciesEvidence.bundled(), origin: origin, preferences: prefs, gear: [], now: now)
        XCTAssertEqual(result.season, .ice)
        XCTAssertGreaterThan(result.forecastCount, 0)
        XCTAssertNotNil(result.recentCold)
        if let best = result.best { XCTAssertEqual(best.winter?.detailed, true) }
        print("REAL_ICE_PLAN:", result.best?.ice?.text ?? "no estimate", "thin", result.thinSkipped, result.best?.water.name ?? "none", result.best.map { "\($0.start) \($0.score) \(String(describing: $0.winter))" } ?? "", result.todayBlock.map(\.message) ?? "", result.recentCold.map { "\($0)" } ?? "", result.forecastCount)
    }
}
