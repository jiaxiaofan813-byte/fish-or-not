import Foundation

struct LiveRecommendationEngine: Sendable {
    let weather: any ForecastProviding
    let routes: any RouteProviding
    var iceIn: (any IceInProviding)? = nil
    var air: (any AirHistoryProviding)? = nil

    /// Apply the saved geographic/favorites scope before querying every eligible candidate.
    /// `measured` holds lakes this person measured today and found thick enough to walk on: a tape beats an estimate.
    func plan(catalog: WaterCatalog, evidence: [SpeciesEvidence], origin: StartingPoint,
              preferences: Preferences, gear: [GearItem], measured: Set<String> = [], now: Date = .now,
              progress: @escaping @Sendable (String) async -> Void = { _ in }) async throws -> LiveAssessment {
        let startedAt = Date()
        func evaluationTime() -> Date { now.addingTimeInterval(Date().timeIntervalSince(startedAt)) }
        guard origin.coordinate.valid else { throw PlanningIssue.location }
        let ice = preferences.season(at: now) == .ice
        // Fail closed: without the aerated and moving-water list, no ice trip is suggested at all.
        let records = ice ? try IceRecords.bundled() : nil
        var hazardousSkipped = 0
        let evidenceByID = Dictionary(evidence.map { ($0.lakeNumber, $0) }, uniquingKeysWith: { first, _ in first })
        func inScope(_ water: WaterRecord, _ access: AccessPoint) -> Bool {
            switch preferences.searchScope {
            case .all: return true
            case .radius: return origin.coordinate.distance(to: .init(latitude: access.latitude, longitude: access.longitude)) <= Double(preferences.radiusMiles) * 1609.344
            case .county: return water.county == preferences.scopeCounty
            case .favorites: return preferences.favoriteWaterIDs.contains(water.id)
            }
        }
        let eligible = catalog.waters.compactMap { water -> (WaterRecord, AccessPoint, SpeciesEvidence)? in
            if let records {
                guard let fish = evidenceByID[water.lakeNumber], !Self.iceTargets(fish, preferences: preferences, at: now).isEmpty,
                      let access = water.iceAccess(from: origin.coordinate, at: now), inScope(water, access) else { return nil }
                guard records.allowsIceTrip(lake: water.lakeNumber) else { hazardousSkipped += 1; return nil }
                return (water, access, fish)
            }
            guard let fish = evidenceByID[water.lakeNumber],
                  !fish.supported.filter({
                      (preferences.targetSize == .any || $0.sizeGroup == preferences.targetSize)
                          && (preferences.species == .any || $0 == preferences.species)
                  }).isEmpty,
                  preferences.species == .any || fish.supported.contains(preferences.species),
                  let access = water.accessPoints.filter({ $0.permitsNavigation(for: preferences.access, at: now) })
                    .min(by: { origin.coordinate.distance(to: .init(latitude: $0.latitude, longitude: $0.longitude)) < origin.coordinate.distance(to: .init(latitude: $1.latitude, longitude: $1.longitude)) }) else { return nil }
            guard inScope(water, access) else { return nil }
            return (water, access, fish)
        }.sorted { origin.coordinate.distance(to: .init(latitude: $0.1.latitude, longitude: $0.1.longitude)) < origin.coordinate.distance(to: .init(latitude: $1.1.latitude, longitude: $1.1.longitude)) }
        // Bound external API work for a statewide catalog; coverage is disclosed in the result.
        let selected = Array(eligible.prefix(preferences.compareAllWaters ? 60 : 12))
        var references: [String: CountyWeather.Reference] = [:]
        for (water, access, _) in selected where references[water.county] == nil {
            references[water.county] = .init(name: water.name, point: .init(latitude: access.latitude, longitude: access.longitude))
        }
        let countyWeather = CountyWeather(provider: weather, references: references, winterDetail: ice)
        let reportedIceIn = Task { ice ? await iceIn?.reported(winter: IceRecords.winter(of: now)) ?? [:] : [:] }
        defer { reportedIceIn.cancel() }
        var checked = 0, reachable = 0, forecastCount = 0, successfulRoutes = 0, thinSkipped = 0
        var candidates: [LiveCandidate] = []
        var nearestBlock: (seconds: Double, block: IceBlock, point: GeoPoint)?
        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Evaluation.self) { group in
                var next = 0
                func enqueue() {
                    guard next < selected.count else { return }
                    let item = selected[next]
                    next += 1
                    group.addTask {
                        try Task.checkCancellation()
                        return try await evaluate(item, origin: origin, preferences: preferences, gear: gear, now: now, startedAt: startedAt, countyWeather: countyWeather,
                                                  measured: measured, reportedIceIn: reportedIceIn)
                    }
                }
                for _ in 0..<min(3, selected.count) { enqueue() }
                for try await result in group {
                    try Task.checkCancellation()
                    checked += 1
                    successfulRoutes += result.routes
                    reachable += result.reachable
                    forecastCount += result.forecasts
                    thinSkipped += result.thin ? 1 : 0
                    candidates += result.candidates
                    if let block = result.block, block.seconds < nearestBlock?.seconds ?? .infinity { nearestBlock = block }
                    await progress(L10n.text("Comparing %d of %d waters…", checked, selected.count))
                    enqueue()
                }
            }
        } onCancel: {
            Task { await countyWeather.cancel() }
        }
        try Task.checkCancellation()
        if !selected.isEmpty && successfulRoutes == 0 { throw PlanningIssue.routes }
        if reachable > 0 && forecastCount == 0 { throw PlanningIssue.forecasts }
        let finishedAt = evaluationTime()
        // Network waits count toward departure readiness too; never offer a window that became unreachable while comparing.
        let currentCandidates = candidates.filter {
            $0.start >= finishedAt.addingTimeInterval($0.route.seconds + 900)
                && (-300...21_600).contains(finishedAt.timeIntervalSince($0.forecast.updatedAt))
                && (-300...10_800).contains(finishedAt.timeIntervalSince($0.forecast.fetchedAt))
                && $0.accessPoint.permitsNavigation(for: $0.mode, at: finishedAt)
        }
        // A lake with spots that may be under the walking minimum gives way to one that has probably passed it.
        // One whose estimate could not load gives way to both.
        func rank(_ value: LiveCandidate) -> Int { value.score - (value.ice.map { $0.patchy ? 10 : 0 } ?? 20) }
        let ranked = currentCandidates.sorted { (rank($1), $0.start, $0.route.seconds, $0.water.id) < (rank($0), $1.start, $1.route.seconds, $1.water.id) }
        // The question is about today, so today's best suitable window wins even when a later day scores higher.
        let best = ranked.first { MinnesotaTime.calendar.isDate($0.start, inSameDayAs: finishedAt) } ?? ranked.first
        let backup = best.flatMap { best in
            ranked.first { $0.water.id != best.water.id || !MinnesotaTime.calendar.isDate($0.start, inSameDayAs: best.start) }
        }
        let note: String
        if selected.isEmpty { note = L10n.text("No source-checked waters match this access type and recorded target species.") }
        else if reachable == 0 { note = L10n.text("No evaluated water is within your driving limit. Try a longer drive or a different starting point.") }
        else if best == nil && thinSkipped > 0 { note = L10n.text("No lake in range is likely to have enough ice and good weather in the next five days.") }
        else if best == nil && ice { note = L10n.text("No good window for an ice trip in the next five days of forecasts.") }
        else if best == nil { note = L10n.text("No suitable daylight open-water window was found in the available next-five-day forecasts.") }
        else if ice, best?.ice?.thawing == false { note = L10n.text("Chosen for wind chill, gusts, snow, light and an ice estimate from past temperatures. Nobody has measured this ice for you.") }
        else if ice { note = L10n.text("Chosen for wind chill, gusts, snow and light. The app has not checked the ice.") }
        else { note = L10n.text("Ranked by daylight, wind, rain and air-temperature comfort. This is not a bite or ice-safety forecast.") }
        let goodToday = best.map { MinnesotaTime.calendar.isDate($0.start, inSameDayAs: finishedAt) } ?? false
        let todayBlock = nearestBlock?.block
        let coldPoint = best.map { GeoPoint(latitude: $0.accessPoint.latitude, longitude: $0.accessPoint.longitude) } ?? nearestBlock?.point
        async let cold = ice ? recentCold(near: coldPoint) : nil
        let froze = ice ? iceInStatus(lake: best?.water.lakeNumber, records: records, reported: best == nil ? [:] : await reportedIceIn.value, at: finishedAt) : nil
        return .init(best: best, backup: backup, compared: checked, reachable: reachable, routeCount: successfulRoutes, eligibleCount: eligible.count, forecastCount: forecastCount,
                     catalogCount: catalog.waters.count, origin: origin, accessMode: best?.mode ?? preferences.access, createdAt: finishedAt, note: note, weatherAreaCount: await countyWeather.requestCount,
                     season: ice ? .ice : .openWater, todayBlock: ice && !goodToday && reachable > 0 ? todayBlock ?? .tooLate : nil,
                     recentCold: await cold, iceIn: froze, hazardousSkipped: hazardousSkipped, thinSkipped: thinSkipped, shelter: preferences.hasShelter)
    }

    private func recentCold(near point: GeoPoint?) async -> RecentCold? {
        guard let point else { return nil }
        return await weather.recentCold(near: point)
    }

    private func iceInStatus(lake: String?, records: IceRecords?, reported: [String: Date], at date: Date) -> IceInStatus? {
        guard let lake, let records else { return nil }
        let status = IceInStatus(reported: reported[lake], usual: records.usualIceIn(lake: lake, at: date), years: records.iceIn[lake]?.years ?? 0)
        return status.reported == nil && status.usual == nil ? nil : status
    }

    /// Recorded species that can be planned through the ice on this date, easiest first.
    static func iceTargets(_ fish: SpeciesEvidence, preferences: Preferences, at date: Date) -> [Species] {
        fish.supported.filter { $0.openForIce(at: date) && (preferences.iceSpecies == .any || $0 == preferences.iceSpecies) }
    }

    private struct Evaluation: Sendable {
        var block: (seconds: Double, block: IceBlock, point: GeoPoint)?
        var routes = 0
        var reachable = 0
        var forecasts = 0
        var thin = false
        var candidates: [LiveCandidate] = []
    }

    private func evaluate(_ item: (WaterRecord, AccessPoint, SpeciesEvidence), origin: StartingPoint,
                          preferences: Preferences, gear: [GearItem], now: Date, startedAt: Date, countyWeather: CountyWeather,
                          measured: Set<String>, reportedIceIn: Task<[String: Date], Never>) async throws -> Evaluation {
        let (water, access, fish) = item
        var result = Evaluation()
        func evaluationTime() -> Date { now.addingTimeInterval(Date().timeIntervalSince(startedAt)) }
        let point = GeoPoint(latitude: access.latitude, longitude: access.longitude)
        let route: RouteEstimate
        do { route = try await routes.route(from: origin.coordinate, to: point) }
        catch { try Task.checkCancellation(); return result }
        guard route.seconds.isFinite, (0...86_400).contains(route.seconds), route.distanceMeters.isFinite, route.distanceMeters >= 0, (-300...300).contains(evaluationTime().timeIntervalSince(route.checkedAt)) else { return result }
        result.routes = 1
        guard route.minutes <= preferences.maxDriveMinutes else { return result }
        result.reachable = 1
        let forecast: ForecastSnapshot
        do { forecast = try await countyWeather.forecast(for: water.county) }
        catch { try Task.checkCancellation(); return result }
        guard (-300...21_600).contains(evaluationTime().timeIntervalSince(forecast.updatedAt)),
              (-300...10_800).contains(evaluationTime().timeIntervalSince(forecast.fetchedAt)),
              forecast.hours.contains(where: { $0.end > evaluationTime() }) else { return result }
        result.forecasts = 1
        if preferences.season(at: now) == .ice {
            let mode: Access = access.verification?.supportedAccess.contains(.shore) == true ? .shore : .boat
            let found = IceRules.windows(water: water, access: access, mode: mode, route: route, forecast: forecast,
                                         species: { date in
                                             let open = Self.iceTargets(fish, preferences: preferences, at: date)
                                             return open.isEmpty ? nil : chooseSpecies(open, preferences: Preferences(), gear: gear)
                                         },
                                         evidence: fish, duration: preferences.durationHours, shelter: preferences.hasShelter, gear: gear, now: evaluationTime())
            result.candidates = found.candidates
            result.block = found.today.map { (route.seconds, $0, point) }
            guard let history = await air?.history(near: point, now: now) else { try Task.checkCancellation(); return result }
            let frozeOver = await reportedIceIn.value[water.lakeNumber], calendar = MinnesotaTime.calendar, today = calendar.startOfDay(for: evaluationTime())
            var estimates: [Date: IceEstimate] = [:]
            func estimate(_ date: Date) -> IceEstimate? {
                let day = calendar.startOfDay(for: date)
                if estimates[day] == nil { estimates[day] = .make(history: history, forecast: forecast.hours, on: day, small: water.freezesEarly, frozeOver: frozeOver) }
                return estimates[day]
            }
            result.candidates = found.candidates.compactMap { candidate in
                var candidate = candidate
                candidate.ice = estimate(candidate.start)
                let trusted = measured.contains(water.id) && calendar.startOfDay(for: candidate.start) == today
                return candidate.ice?.tooThin == true && !trusted ? nil : candidate
            }
            // Bad weather passes; thin ice is the reason that matters most, so it is the one to report.
            if let ice = estimate(today), ice.tooThin, !measured.contains(water.id) {
                result.thin = true
                result.block = (route.seconds, .thinIce(ice.lowInches, ice.highInches), point)
            }
            return result
        }
        let species = chooseSpecies(fish.supported.filter { preferences.targetSize == .any || $0.sizeGroup == preferences.targetSize }, preferences: preferences, gear: gear)
        result.candidates = Self.windows(water: water, access: access, route: route, forecast: forecast,
                                   species: species, evidence: fish, duration: preferences.durationHours,
                                   mode: preferences.access, gear: gear, now: evaluationTime())
        return result
    }

    private func chooseSpecies(_ supported: [Species], preferences: Preferences, gear: [GearItem]) -> Species {
        if preferences.species != .any { return preferences.species }
        return supported.sorted { a, b in
            let ownedA = gear.filter { $0.category != .other && $0.target == a }.count
            let ownedB = gear.filter { $0.category != .other && $0.target == b }.count
            if ownedA != ownedB { return ownedA > ownedB }
            if a.approachRank != b.approachRank { return a.approachRank < b.approachRank }
            return a.displayName < b.displayName
        }.first ?? .bluegill
    }

    static func windows(water: WaterRecord, access: AccessPoint, route: RouteEstimate, forecast: ForecastSnapshot,
                        species: Species, evidence: SpeciesEvidence, duration: Int, mode: Access,
                        gear: [GearItem], now: Date) -> [LiveCandidate] {
        guard (1...4).contains(duration) else { return [] }
        let calendar = MinnesotaTime.calendar
        let horizon = calendar.date(byAdding: .day, value: 5, to: calendar.startOfDay(for: now))!
        let arrival = now.addingTimeInterval(route.seconds + 15 * 60)
        let maxWind = mode == .boat ? 15.0 : 22.0
        let hours = forecast.hours
        var results: [LiveCandidate] = []
        for i in hours.indices {
            let first = hours[i]
            let end = first.start.addingTimeInterval(Double(duration) * 3600)
            guard first.start >= arrival, end <= horizon else { continue }
            let window = hours[i...].prefix { $0.start < end }
            guard (window.last?.end ?? .distantPast) >= end, !window.isEmpty,
                  zip(window, window.dropFirst()).allSatisfy({ abs($0.0.end.timeIntervalSince($0.1.start)) < 1 }),
                  Daylight.covers(first.start, end, at: .init(latitude: access.latitude, longitude: access.longitude)),
                  window.allSatisfy({ !$0.excludedWeather && $0.fahrenheit >= 35 && $0.windMPH <= maxWind && $0.rainPercent <= 80 }) else { continue }
            let temp = window.map(\.fahrenheit).reduce(0, +) / Double(window.count)
            let wind = window.map(\.windMPH).max()!
            let rain = window.map(\.rainPercent).max()!
            let score = min(100, max(0, Int((100 - wind * 1.4 - rain * 0.35 - max(0, 45 - temp) * 1.5 - max(0, temp - 80) * 1.5).rounded())))
            guard score >= 65 else { continue }
            results.append(.init(water: water, accessPoint: access, route: route, forecast: forecast,
                                 start: first.start, end: end, score: score, species: species, evidence: evidence,
                                 fahrenheit: temp, windMPH: wind, rainPercent: rain, gear: .make(species: species, inventory: gear)))
        }
        return results
    }
}

/// One request (including an in-flight request or failure) per county per comparison.
/// The nearest selected water supplies the reference location, never an invented NOAA county product.
private actor CountyWeather {
    struct Reference: Sendable {
        let name: String
        let point: GeoPoint
    }
    let provider: any ForecastProviding
    let references: [String: Reference]
    let winterDetail: Bool
    private var pending: [String: Task<ForecastSnapshot, Error>] = [:]
    private var cancelled = false
    var requestCount: Int { pending.count }

    init(provider: any ForecastProviding, references: [String: Reference], winterDetail: Bool) {
        self.winterDetail = winterDetail
        self.provider = provider
        self.references = references
    }

    func forecast(for county: String) async throws -> ForecastSnapshot {
        try Task.checkCancellation()
        guard !cancelled else { throw CancellationError() }
        guard let reference = references[county] else { throw PlanningIssue.forecasts }
        let task: Task<ForecastSnapshot, Error>
        if let existing = pending[county] { task = existing }
        else {
            let provider = self.provider, winterDetail = self.winterDetail
            task = Task {
                var forecast = try await provider.forecast(at: reference.point)
                if winterDetail { forecast = await provider.addingWinterDetail(to: forecast, at: reference.point) }
                try Task.checkCancellation()
                forecast.countyName = county
                forecast.referenceWater = reference.name
                return forecast
            }
            pending[county] = task
        }
        let result = try await task.value
        try Task.checkCancellation()
        return result
    }

    func cancel() {
        cancelled = true
        for task in pending.values { task.cancel() }
    }
}
