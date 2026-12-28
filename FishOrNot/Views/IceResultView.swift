import SwiftUI

/// The answer for an ice trip. Weather and the ice estimate can both say no; only a measurement can say the ice meets a minimum.
struct IceResultView: View {
    let assessment: LiveAssessment
    let store: AppStore
    let adjustPreferences: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var launchFailed = false
    @State private var measuring = false
    @State private var packing = false

    private var best: LiveCandidate? { assessment.best }
    private var reading: IceReading? { best.flatMap { store.todaysReading(for: $0.water.id, at: assessment.createdAt) } }
    private var stayOff: Bool { assessment.goToday && reading?.verdict == .stayOff }
    private var tone: Color { stayOff ? Palette.danger : assessment.goToday ? Palette.ember : Palette.ice }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 820
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero(geometry.size)
                    if let best {
                        if wide {
                            HStack(alignment: .top, spacing: 18) {
                                trip(best).frame(maxWidth: .infinity)
                                VStack(spacing: 18) { iceCard(best); actions(best) }.frame(maxWidth: .infinity)
                            }
                        } else if assessment.goToday {
                            iceCard(best)
                            trip(best)
                            actions(best)
                        } else {
                            trip(best)
                            iceCard(best)
                            actions(best)
                        }
                        details(best)
                    }
                    comparison
                    rules
                    Button(action: adjustPreferences) {
                        Label("Adjust preferences", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                    }.buttonStyle(QuietButtonStyle())
                }
                .padding(.horizontal, 20).padding(.bottom, 28)
                .frame(maxWidth: 980).frame(maxWidth: .infinity)
            }
            .background { AnswerBackdrop(tint: tone.opacity(stayOff ? 0.55 : assessment.goToday ? 0.42 : 0.10)) }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if best != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: shareText) { Label("Share plan", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("liveShareButton")
                }
            }
        }
        .alert("Could not open Apple Maps", isPresented: $launchFailed) { Button("OK", role: .cancel) { } }
        .sheet(isPresented: $measuring) { IceCheckView(store: store, water: best?.water, estimate: assessment.goToday ? best?.ice : nil) }
        .sheet(isPresented: $packing) { PackListView(store: store, assessment: assessment, reading: reading) }
    }

    // MARK: Answer

    private var verdict: LocalizedStringKey {
        if stayOff { return "STAY OFF." }
        if assessment.goToday { return "FISH." }
        return best != nil ? "NOT TODAY." : assessment.reachable == 0 ? "NOTHING IN RANGE." : "NOT THIS WEEK."
    }

    @ViewBuilder private func hero(_ size: CGSize) -> some View {
        let fontSize = min(min(size.width, size.height * 1.3) * (assessment.goToday && !stayOff ? 0.30 : 0.18), 150)
        // Wide windows have room for the fish next to the verdict.
        let beside = size.width > size.height * 1.15
        VStack(alignment: .leading, spacing: 10) {
            Text(verdict)
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .minimumScaleFactor(0.4).lineLimit(1)
                .foregroundStyle(tone).shadow(color: Palette.ink.opacity(0.5), radius: 12)
                .accessibilityIdentifier(best == nil ? "liveNoWindow" : "liveDecision")
                .accessibilityAddTraits(.isHeader)
            Group {
                if stayOff, let reading {
                    Text(L10n.text("You measured %@. Walking needs at least %@ of this ice.", IceReading.text(reading.inches), IceReading.text(reading.required(IceGuide.walk))))
                } else if let best, assessment.goToday {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(best.water.name)
                        Text(MinnesotaTime.friendlyWindow(best.start, best.end, now: assessment.createdAt)).foregroundStyle(Palette.ice)
                    }
                } else {
                    Text([assessment.todayBlock?.message, best == nil ? assessment.note : nil].compactMap { $0 }.joined(separator: " ").unbrokenRanges)
                }
            }
            .font(.title3.weight(.semibold)).foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("verdictReason")
            if !beside { swimmer(size, width: min(size.width * 0.72, 420), height: size.height * 0.21).frame(maxWidth: .infinity).padding(.top, 4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
        .overlay(alignment: .trailing) { if beside { swimmer(size, width: size.width * 0.36, height: min(size.height * 0.5, fontSize * 1.5)) } }
    }

    @ViewBuilder private func swimmer(_ size: CGSize, width: CGFloat, height: CGFloat) -> some View {
        if let best, assessment.goToday, !stayOff {
            TimelineView(.animation(paused: reduceMotion || measuring || packing)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                SwimmingFish(species: best.species, width: min(width, height * best.species.iceSprite.aspect), time: reduceMotion ? 0 : time * 0.8, power: 0.10)
                    .offset(x: reduceMotion ? 0 : sin(time * 0.7) * 10, y: reduceMotion ? 0 : cos(time * 0.9) * 5)
            }
            .shadow(color: Palette.ink.opacity(0.6), radius: 16, y: 14)
        }
    }

    // MARK: Ice

    private func iceCard(_ best: LiveCandidate) -> some View {
        let checked = reading != nil, color: Color = reading.map { $0.verdict == .stayOff ? Palette.danger : Palette.ice } ?? Palette.ember
        let title = reading.map { L10n.text("Ice: %@, %@", IceReading.text($0.inches), $0.kind.title.lowercased()) } ?? best.ice?.headline(for: assessment.goToday ? nil : best.start) ?? L10n.text("Ice not checked")
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: checked ? "ruler.fill" : "exclamationmark.triangle.fill").foregroundStyle(color)
                Text(title)
                    .font(.title3.bold()).accessibilityIdentifier("iceStatus")
            }
            if !checked, let ice = best.ice { IceEstimateSummary(estimate: ice) }
            Text(iceAdvice(best.ice)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                if let status = assessment.iceIn {
                    if let reported = status.reported {
                        Label(L10n.text("Reported frozen over on %@", day(reported)), systemImage: "checkmark.seal")
                    } else if let usual = status.usual {
                        Label(L10n.text("Usually freezes over around %@", day(usual)), systemImage: "calendar")
                    }
                }
                if let cold = assessment.recentCold {
                    Label(cold.thawed ? L10n.text("Above freezing for %d of the last %d hours nearby. Test more often.", cold.hoursAboveFreezing, cold.hours)
                          : L10n.text("Mostly below freezing for the last %d hours nearby.", cold.hours),
                          systemImage: cold.thawed ? "thermometer.sun.fill" : "thermometer.snowflake")
                        .foregroundStyle(cold.thawed ? Palette.ember : Palette.muted)
                }
                if best.winter?.thaw == true {
                    Label("It will be above freezing during this trip.", systemImage: "drop.fill").foregroundStyle(Palette.ember)
                }
            }
            .font(.footnote).foregroundStyle(Palette.muted)
            Button { measuring = true } label: {
                Label(checked ? "Measure again" : "Check the ice", systemImage: "ruler").frame(maxWidth: .infinity)
            }
            .buttonStyle(QuietButtonStyle()).accessibilityIdentifier("measureIceButton")
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        .background(Palette.card.opacity(0.95), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(color.opacity(0.55), lineWidth: 1.5))
    }

    private func iceAdvice(_ ice: IceEstimate?) -> String {
        switch reading?.verdict {
        case nil where ice == nil: L10n.text("The ice estimate could not load, so this answer is about the weather only. Drill and measure near shore before you go farther.")
        case nil where ice?.patchy == true && ice?.thawing == false: L10n.text("Some spots may still be under 4 in. Drill and measure near shore, and turn back if you find less.")
        case nil: L10n.text("Drill and measure near shore before you go farther.")
        case .stayOff: L10n.text("Come back when the ice is thicker, or try another lake and measure there.")
        case .keepMoving: L10n.text("Meets the DNR minimum for walking, but not for sitting in one spot for hours. Test again every 150 feet.")
        case .setUp: L10n.text("Meets the DNR minimum for walking and for sitting in one spot for hours. Test again every 150 feet.")
        }
    }

    private func day(_ date: Date) -> String {
        let f = DateFormatter(); f.timeZone = MinnesotaTime.calendar.timeZone; f.setLocalizedDateFormatFromTemplate("MMM d"); return f.string(from: date)
    }

    // MARK: Trip

    private func trip(_ best: LiveCandidate) -> some View {
        SectionCard(title: stayOff ? "Where you measured" : assessment.goToday ? "Today's trip" : "Next good window") {
            VStack(alignment: .leading, spacing: 4) {
                if !assessment.goToday {
                    Text(MinnesotaTime.friendlyWindow(best.start, best.end, now: assessment.createdAt)).font(.title2.bold()).foregroundStyle(Palette.ember)
                }
                Text(best.water.name).font(assessment.goToday ? .title.bold() : .title3.bold()).accessibilityIdentifier("tripLake")
                Text(L10n.text("%@ County · %d min drive", best.water.county, best.route.minutes)).font(.subheadline).foregroundStyle(Palette.muted)
            }
            if let winter = best.winter {
                LazyVGrid(columns: [.init(.adaptive(minimum: 92), spacing: 10)], spacing: 10) {
                    chip("thermometer.snowflake", L10n.temperature(Int(winter.feelsLikeF.rounded())), "Feels like")
                    chip("wind", L10n.wind(Int(winter.gustMPH.rounded())), winter.detailed ? "Gusts" : "Wind")
                    if winter.snowInches >= 0.1 { chip("snowflake", IceReading.text((winter.snowInches * 10).rounded() / 10), "New snow") }
                    else { chip("cloud.snow", "\(Int(best.rainPercent.rounded()))%", "Snow or rain") }
                }
            }
            Divider().overlay(Palette.border)
            FishTargetRow(species: best.species, recommended: true, name: best.species.shortName)
            Text(L10n.text(best.species.iceTactic)).font(.subheadline).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chip(_ icon: String, _ value: String, _ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).foregroundStyle(Palette.ice)
            Text(value).font(.headline).minimumScaleFactor(0.7).lineLimit(1)
            Text(title).font(.caption2).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(12)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private func actions(_ best: LiveCandidate) -> some View {
        let destination = best.water.destination(accessID: best.accessPoint.id, for: best.mode)
        let items = IcePack.items(species: best.species, shelter: assessment.shelter, feelsLikeF: best.winter?.feelsLikeF, reading: reading)
        let done = items.filter { store.packed.contains($0.id) }.count
        return VStack(spacing: 12) {
            if !stayOff {
                Button {
                    guard let destination else { launchFailed = true; return }
                    launchFailed = !WaterNavigation.open(destination, origin: assessment.origin)
                } label: { Label("Navigate in Apple Maps", systemImage: "arrow.triangle.turn.up.right.diamond.fill") }
                    .buttonStyle(EmberButtonStyle()).disabled(destination == nil).accessibilityIdentifier("liveNavigateButton")
            }
            if !stayOff { Button { packing = true } label: {
                HStack {
                    Label("Pack list", systemImage: "checklist")
                    Spacer()
                    Text(verbatim: "\(done)/\(items.count)").foregroundStyle(Palette.muted).monospacedDigit()
                }.frame(maxWidth: .infinity)
            }
            .buttonStyle(QuietButtonStyle()).accessibilityIdentifier("packListButton") }
        }
    }

    // MARK: Fine print

    private func details(_ best: LiveCandidate) -> some View {
        SectionCard(title: "Why this answer") {
            Text(assessment.note).font(.subheadline)
            if best.winter?.detailed == false {
                Text("Gust and visibility details were unavailable, so sustained wind was used instead.").font(.subheadline).foregroundStyle(Palette.ember)
            }
            if let backup = assessment.backup {
                VStack(alignment: .leading, spacing: 4) {
                    Text(backup.score > best.score ? "An even better day" : "Backup option").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.muted)
                    NavigationLink { WaterDetailView(water: backup.water, preferredMode: backup.mode, store: store) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(backup.water.name).font(.headline)
                            Text(MinnesotaTime.friendlyWindow(backup.start, backup.end, now: assessment.createdAt)).font(.subheadline)
                        }
                    }
                }
            }
            NavigationLink("Access details & official source") { WaterDetailView(water: best.water, preferredMode: best.mode, store: store) }
            if let verification = best.accessPoint.verification, verification.reviewOverdue() { AccessRecheckNotice(checkedAt: verification.checkedAt) }
            DisclosureGroup("How the answer works") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Always a no: wind chill at or below -19°F, gusts above 30 mph, visibility under a mile, thunder, sleet, freezing rain or 2 inches of new snow.")
                    Text("Without a shelter, also a no: wind chill below 0°F or gusts above 20 mph.")
                    if best.ice != nil {
                        Text("Also a no: the middle of the ice estimate is under 4 inches. The estimate adds up cold days since freeze-up, with a wide range because snow and lake size change how fast ice grows. It never turns a no into a yes.")
                    }
                    Text("Everything else is scored for comfort. Hours near sunrise and sunset get a small lift. Trips stay within an hour of daylight. This is not a catch prediction.")
                }.font(.caption).padding(.top, 8)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(best.forecast.cached ? L10n.text("Recent cached NOAA/NWS forecast") : L10n.text("NOAA/NWS hourly forecast"))
                    .font(.footnote.weight(.semibold)).accessibilityIdentifier("weatherSource")
                Text(L10n.text("Issued %@ · fetched %@", MinnesotaTime.timestamp(best.forecast.updatedAt), MinnesotaTime.timestamp(best.forecast.fetchedAt)))
                if let county = best.forecast.countyName, let reference = best.forecast.referenceWater {
                    Text(L10n.text("One forecast for %@ County, taken near %@.", county, reference))
                }
                if let cold = assessment.recentCold { Text(L10n.text("Recent temperatures measured at %@.", cold.station)) }
                if best.ice != nil { Link(destination: AirHistoryService.sourceURL) { Text("Past daily temperatures: NOAA Regional Climate Centers (ACIS)").multilineTextAlignment(.leading) } }
                Link("View NWS forecast data", destination: best.forecast.sourceURL)
            }.font(.caption).foregroundStyle(Palette.muted)
        }
    }

    private var comparison: some View {
        SectionCard(title: "What we compared") {
            Text(L10n.text("%d waters evaluated · %d routes found · %d within your drive limit · %d forecasts available", assessment.compared, assessment.routeCount, assessment.reachable, assessment.forecastCount))
                .font(.subheadline).accessibilityIdentifier("comparisonSummary")
            if assessment.hazardousSkipped > 0 {
                Text(L10n.text("%d waters were left out because DNR lists an aeration system or the water moves. Ice there is often thin.", assessment.hazardousSkipped))
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
            if assessment.thinSkipped > 0 {
                Text(L10n.text("%d of them are a no today because the ice is probably too thin.", assessment.thinSkipped)).font(.subheadline).foregroundStyle(Palette.muted)
            }
            if assessment.routeCount < assessment.compared || assessment.forecastCount < assessment.reachable {
                Text("Some routes or forecasts were unavailable. The ranking covers only successfully evaluated waters.")
                    .foregroundStyle(Palette.ember).font(.subheadline)
            }
        }
    }

    private var rules: some View {
        SectionCard(title: "Before you go") {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.text("Walleye and northern pike close on inland waters after %@. Panfish stay open.", day(Species.winterClosing(at: assessment.createdAt).addingTimeInterval(-3600))))
                Text("Some lakes have their own rules, and thin spots can hide under snow. Check both locally.")
                if let records = try? IceRecords.bundled() {
                    Text(L10n.text("The aerated lakes list is from the %@ winter, the latest DNR has published. Newer systems may be missing, so watch for Thin Ice signs.", records.aeratedSeason))
                }
                if assessment.shelter { Text("Shelters left on the ice have a removal deadline in late winter. Overnight ones need reflective strips.") }
            }.font(.subheadline)
            if assessment.shelter { Link("DNR ice shelter rules", destination: URL(string: "https://www.dnr.state.mn.us/fishing/shelter.html")!) }
            Link("Minnesota fishing regulations", destination: URL(string: "https://www.dnr.state.mn.us/fishing/regs.html")!)
            Link("DNR ice thickness guidelines", destination: IceGuide.sourceURL)
        }
    }

    private var shareText: String {
        guard let best else { return assessment.note }
        var lines = ["Fish or Not", L10n.text(stayOff ? "STAY OFF." : assessment.goToday ? "FISH." : "NOT TODAY."), best.water.name, best.accessPoint.name,
                     MinnesotaTime.window(best.start, best.end) + " (" + L10n.text("Minnesota time") + ")", best.species.shortName]
        if let winter = best.winter { lines.append(L10n.text("Feels like %@, gusts to %@", L10n.temperature(Int(winter.feelsLikeF.rounded())), L10n.wind(Int(winter.gustMPH.rounded())))) }
        if stayOff, let reading {
            lines.append(L10n.text("You measured %@. Walking needs at least %@ of this ice.", IceReading.text(reading.inches), IceReading.text(reading.required(IceGuide.walk))))
            return lines.joined(separator: "\n")
        }
        if let ice = best.ice, !ice.thawing, reading == nil { lines.append(L10n.text("Ice estimate from past temperatures: %@. Nobody measured it, so measure near shore before you go farther.", ice.text)) }
        else { lines.append(L10n.text("Weather only. Ice thickness is not checked: measure it near shore before you go farther.")) }
        if best.water.destination(accessID: best.accessPoint.id, for: best.mode) != nil {
            var url = URLComponents(string: "https://maps.apple.com/")!
            url.queryItems = [URLQueryItem(name: "daddr", value: "\(best.accessPoint.latitude),\(best.accessPoint.longitude)"), URLQueryItem(name: "dirflg", value: "d")]
            if let value = url.url { lines.append(value.absoluteString) }
        }
        return lines.joined(separator: "\n")
    }
}

extension Species {
    /// One line on how to start, from DNR's learn-to-ice-fish pages.
    var iceTactic: String {
        switch self {
        case .walleye: "Jig a spoon or minnow close to the bottom. Low light is the best time."
        case .pike: "Set a tip-up with a minnow in 6 to 15 feet of water."
        case .crappie: "Start near the bottom, then work up. Crappies often hang in the middle."
        case .perch: "Keep a small jig moving just off the bottom."
        default: "Fish a tiny jig and wax worm slowly, near the bottom."
        }
    }
}
