import SwiftUI

private enum HomeSheet: String, Identifiable {
    case gear, preferences, location, search, iceCheck
    var id: String { rawValue }
}

@MainActor
struct HomeView: View {
    @Bindable var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var sheet: HomeSheet?
    @State private var showWaters = false
    @State private var showResult = false
    @State private var checking = false
    @State private var requestID = UUID()
    @State private var phase: HomeTransitionPhase = .idle
    @State private var hole = CGRect.zero
    @State private var catchSpecies: Species = .walleye
    @State private var plan: TripPlan?
    @State private var assessment: LiveAssessment?
    @State private var progressText = ""
    @State private var errorText: String?
    private let engine: DemoRecommendationEngine
    private let liveEngine: LiveRecommendationEngine
    private let demo: Bool
    private let clock: () -> Date

    init(store: AppStore, engine: DemoRecommendationEngine = DemoRecommendationEngine(), liveEngine: LiveRecommendationEngine? = nil, demo: Bool = false,
         clock: @escaping () -> Date = { Date() }) {
        self.store = store
        self.engine = engine
        self.liveEngine = liveEngine ?? LiveRecommendationEngine(weather: NWSWeatherService(), routes: MapKitRouteService.shared, iceIn: IceInService.shared, air: AirHistoryService.shared)
        self.demo = demo
        self.clock = clock
    }

    private var season: Season { store.preferences.season(at: clock()) }
    private var idle: Bool { sheet == nil && !showWaters && !showResult && !checking && scenePhase == .active }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let wide = geometry.size.height < 500
                ZStack {
                    WinterBackdrop()
                    if !reduceMotion {
                        TimelineView(.animation(minimumInterval: 1 / 30, paused: !idle)) { timeline in
                            Snowfall(time: timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
                        }.ignoresSafeArea()
                    }
                    ScrollView {
                        Group { if wide { landscape(geometry.size) } else { portrait(geometry.size) } }
                            .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scaleEffect(phase.underwater ? 3.4 : 1, anchor: holeAnchor(geometry))
                    .accessibilityHidden(checking)
                    if checking { reveal(geometry) }
                }
                .coordinateSpace(.named("stage"))
            }
            .background(Palette.ink)
            .toolbar(.hidden, for: .navigationBar)
            .task(id: requestID) {
                guard checking else { return }
                await revealPlan(token: requestID)
            }
            .navigationDestination(isPresented: $showResult) {
                if demo { ResultView(plan: plan) { sheet = .preferences }.modifier(RevealArrival(fish: plan?.goToday == true)) }
                else if let assessment {
                    Group {
                        if assessment.season == .ice { IceResultView(assessment: assessment, store: store) { sheet = .preferences } }
                        else { LiveResultView(assessment: assessment, mode: assessment.accessMode) { sheet = .preferences } }
                    }.modifier(RevealArrival(fish: isYes(assessment)))
                }
            }
            .sheet(item: $sheet) { destination in
                switch destination {
                case .search: CustomizeSearchView(store: store)
                case .gear: GearView(store: store)
                case .location: StartingPointView(store: store)
                case .preferences: PreferencesView(store: store)
                case .iceCheck: IceCheckView(store: store, water: nil)
                }
            }
            .fullScreenCover(isPresented: $showWaters) { WatersView(store: store) }
            .onChange(of: store.preferences) {
                if demo { plan = engine.recommend(preferences: store.preferences, gear: store.gear) }
            }
            .onChange(of: scenePhase) {
                if scenePhase == .background { resetTransition() }
                if scenePhase == .active { Haptics.shared.prepare() }
            }
            .onChange(of: showResult) {
                if !showResult { resetTransition() }
            }
            .onDisappear { resetTransition() }
        }
    }

    // MARK: Layout

    private func portrait(_ size: CGSize) -> some View {
        VStack(spacing: 0) {
            brand.padding(.top, 12)
            Text("home.headline")
                .font(.system(size.height < 700 ? .title : .largeTitle, design: .serif, weight: .medium))
                .multilineTextAlignment(.center).padding(.top, size.height * 0.035)
                .shadow(color: Palette.ink.opacity(0.6), radius: 8)
            Spacer(minLength: 20)
            holeButton(width: min(size.width * 0.80, size.height * 0.46, 460)).layoutPriority(1)
            Spacer(minLength: 20)
            controls.frame(maxWidth: 560)
        }
        .padding(.horizontal, 20).padding(.bottom, 8)
    }

    private func landscape(_ size: CGSize) -> some View {
        HStack(spacing: 24) {
            VStack(spacing: 14) {
                brand
                holeButton(width: max(0, min(size.width * 0.42, (size.height - 70) / IceHoleButton.flatten)))
            }.frame(maxWidth: .infinity)
            controls.frame(maxWidth: 400)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
    }

    private var brand: some View {
        Text("brand.name").tracking(3).font(.caption.weight(.black)).foregroundStyle(Palette.ice)
    }

    private func holeButton(width: CGFloat) -> some View {
        IceHoleButton(width: width, phase: phase, running: idle && !reduceMotion) {
            guard !checking else { return }
            errorText = nil
            if !demo && store.startingPoint == nil { sheet = .location } else { beginCheck() }
        }
        .disabled(checking)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stage")) } action: { if phase == .idle { hole = $0 } }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if let errorText {
                VStack(spacing: 10) {
                    Label(errorText, systemImage: "exclamationmark.circle").font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("planningError")
                    Button("Try again") { beginCheck() }.buttonStyle(QuietButtonStyle())
                }
                .frame(maxWidth: .infinity).padding(14)
                .background(Palette.card.opacity(0.94), in: RoundedRectangle(cornerRadius: 20))
            }
            if demo { DemoNotice() } else {
                HStack(spacing: 10) {
                    Button { sheet = .location } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "location.fill").foregroundStyle(Palette.ember)
                            Text(store.startingPoint?.name ?? L10n.text("Choose starting point")).lineLimit(2)
                            Spacer(minLength: 0)
                        }.frame(maxWidth: .infinity)
                    }.accessibilityIdentifier("startingPointButton")
                    Button { sheet = .search } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Customize search").accessibilityIdentifier("customizeSearchButton")
                }
                .buttonStyle(GlassButtonStyle())
                seasonRow
            }
            dock
        }
        .disabled(checking)
    }

    private var seasonRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { seasonPicker; shelterToggle }
            VStack(spacing: 10) { seasonPicker; shelterToggle }
        }
    }

    private var seasonPicker: some View {
        HStack(spacing: 2) {
            ForEach(Season.allCases) { value in
                let selected = season == value
                Button {
                    Haptics.shared.play(.tick)
                    withAnimation(.spring(duration: 0.3)) { store.preferences.choose(value, at: clock()) }
                } label: {
                    Text(value.title)
                        .font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selected ? Palette.ink : Palette.ice)
                        .background { if selected { Capsule().fill(Palette.ice) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("season-" + value.rawValue)
            }
        }
        .padding(3).background(Palette.card.opacity(0.82), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.border))
    }

    @ViewBuilder private var shelterToggle: some View {
        if season == .ice {
            let on = store.preferences.hasShelter
            Button {
                Haptics.shared.play(.tick)
                store.preferences.hasShelter.toggle()
            } label: {
                Label(on ? "Shelter" : "No shelter", systemImage: on ? "tent.fill" : "tent").lineLimit(1)
                    .foregroundStyle(on ? Palette.ember : Palette.ice)
            }
            .buttonStyle(GlassButtonStyle())
            .accessibilityLabel("Fishing shelter")
            .accessibilityValue(on ? Text("Yes") : Text("No"))
            .accessibilityHint("With a shelter, colder and windier days can be a yes.")
            .accessibilityIdentifier("shelterToggle")
        }
    }

    private var dock: some View {
        HStack(alignment: .top, spacing: 4) {
            if season == .ice && !demo { dockButton("Ice check", icon: "ruler", id: "iceCheckButton") { sheet = .iceCheck } }
            dockButton("Lakes", icon: "map", id: "exploreWatersButton") { showWaters = true }
            dockButton("My Gear", icon: "backpack") { sheet = .gear }
            dockButton("Preferences", icon: "gearshape") { sheet = .preferences }
        }
    }

    private func dockButton(_ title: LocalizedStringKey, icon: String, id: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.title3).frame(height: 26)
                Text(title).font(.caption2.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .foregroundStyle(Palette.ice).frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier(id ?? "")
    }

    // MARK: Reveal

    private func holeAnchor(_ geometry: GeometryProxy) -> UnitPoint {
        guard hole.width > 0 else { return .center }
        return .init(x: hole.midX / geometry.size.width, y: hole.midY / geometry.size.height)
    }

    private func reveal(_ geometry: GeometryProxy) -> some View {
        let full = CGSize(width: geometry.size.width, height: geometry.size.height), start = CGSize(width: hole.width * 0.84, height: hole.height * 0.84)
        let open = phase.underwater || reduceMotion
        // Big enough that the ellipse clears every corner from wherever the hole sits.
        let target = CGSize(width: full.width * 3.4, height: full.height * 3.4)
        return ZStack {
            UnderIceView(phase: reduceMotion ? .lineDown : phase, species: catchSpecies, still: reduceMotion)
                .mask {
                    Ellipse().frame(width: open ? target.width : start.width, height: open ? target.height : start.height)
                        .position(x: hole.midX, y: hole.midY)
                }
            VStack(spacing: 14) {
                Spacer()
                Text(progressText).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                    .monospacedDigit().accessibilityIdentifier("planningProgress")
                Button("Cancel") { resetTransition() }
                    .buttonStyle(GlassButtonStyle()).accessibilityIdentifier("cancelPlanningButton")
            }
            .foregroundStyle(.white).padding(.horizontal, 24).padding(.bottom, 28)
            .opacity(phase == .lineDown || reduceMotion ? 1 : 0)
        }
        .transition(.identity)
    }

    @MainActor
    private func play(_ steps: [HomeTransitionStep]) async throws {
        for step in steps {
            let duration = Double(step.milliseconds) / 1000
            let animation: Animation = switch step.phase {
            case .dive: .easeIn(duration: duration)
            case .strike: .spring(duration: duration, bounce: 0.35)
            // The last movement ends a few frames early, so the screen is fully covered before the answer page is built.
            case .haul, .refreeze: .easeIn(duration: duration * 0.85)
            case .approach: .timingCurve(0.3, 0, 0.7, 1, duration: duration)
            default: .easeInOut(duration: duration)
            }
            switch step.phase {
            case .pressed: Haptics.shared.play(.crack)
            case .lineDown: Haptics.shared.play(.line)
            case .approach, .inspect: Haptics.shared.play(.nibble)
            case .strike: Haptics.shared.play(.strike)
            case .turnAway: Haptics.shared.play(.refuse)
            default: break
            }
            withAnimation(animation) { phase = step.phase }
            try await Task.sleep(for: .milliseconds(step.milliseconds))
        }
    }

    @MainActor
    private func revealPlan(token: UUID) async {
        errorText = nil
        progressText = L10n.text("Checking routes and hourly forecasts…")
        // Works while the opening plays, so the animation never adds waiting time.
        let work = Task { try await answer(token: token) }
        var next: (plan: TripPlan?, live: LiveAssessment?)
        do {
            if !reduceMotion { try await play(HomeTransitionStep.reveal) }
            next = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            try Task.checkCancellation()
        } catch {
            work.cancel()
            guard token == requestID else { return }
            if !Task.isCancelled { errorText = (error as? PlanningIssue)?.message ?? L10n.text("The local water records could not be loaded. Please try again.") }
            resetTransition()
            return
        }
        let isFish = demo ? next.plan?.goToday == true : next.live.map(isYes) == true
        do {
            if let species = next.live?.best?.species { catchSpecies = species }
            if !reduceMotion { try await play(HomeTransitionStep.ending(for: isFish ? .fish : .escape)) }
            // A display transition may briefly deactivate the scene without backgrounding it.
            while scenePhase == .inactive { try await Task.sleep(for: .milliseconds(100)) }
            try Task.checkCancellation()
            guard token == requestID, checking, scenePhase == .active else { return }
            plan = next.plan
            assessment = next.live
            // The reveal ends on the colour the answer starts with, so the push itself must not slide.
            if !reduceMotion { UIView.setAnimationsEnabled(false) }
            showResult = true
            Haptics.shared.play(isFish ? .stamp : .refuse)
            if !reduceMotion {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(120))
                    UIView.setAnimationsEnabled(true)
                }
            }
        } catch {
            if token == requestID { resetTransition() }
        }
    }

    @MainActor
    private func answer(token: UUID) async throws -> (plan: TripPlan?, live: LiveAssessment?) {
        if demo { return (engine.recommend(preferences: store.preferences, gear: store.gear), nil) }
        guard let origin = store.startingPoint else { throw PlanningIssue.location }
        if origin.kind == .gps && Date().timeIntervalSince(origin.resolvedAt) > 1800 {
            store.startingPoint = nil
            throw PlanningIssue.location
        }
        let now = clock()
        let measured = Set(store.iceReadings.filter { MinnesotaTime.calendar.isDate($0.measuredAt, inSameDayAs: now) }.compactMap(\.waterID))
            .filter { store.todaysReading(for: $0, at: now).map { $0.verdict != .stayOff } ?? false }
        return (nil, try await liveEngine.plan(catalog: WaterCatalog.bundled(), evidence: SpeciesEvidence.bundled(), origin: origin,
                                               preferences: store.preferences, gear: store.gear, measured: measured, now: now) { value in
            await MainActor.run { if token == requestID && checking { progressText = value } }
        })
    }

    /// Today's own measurement can turn a good forecast into a no, and the fish has to agree with the page that follows.
    private func isYes(_ assessment: LiveAssessment) -> Bool {
        guard assessment.goToday, let best = assessment.best else { return false }
        return assessment.season != .ice || store.todaysReading(for: best.water.id, at: assessment.createdAt)?.verdict != .stayOff
    }

    private func beginCheck() {
        requestID = UUID()
        checking = true
    }

    private func resetTransition() {
        requestID = UUID()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            phase = .idle
            checking = false
            catchSpecies = .walleye
        }
    }
}

/// Controls that sit on the scene: readable over snow, but quieter than the hole.
struct GlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ice)
            .padding(.horizontal, 16).frame(minHeight: 50)
            .background(Palette.card.opacity(configuration.isPressed ? 0.98 : 0.82), in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.border))
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// The one thing to do next on an answer screen.
struct EmberButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(Palette.ink)
            .padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 54)
            .background(Palette.ember.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

#Preview { HomeView(store: AppStore(defaults: UserDefaults(suiteName: "preview")!)) }
