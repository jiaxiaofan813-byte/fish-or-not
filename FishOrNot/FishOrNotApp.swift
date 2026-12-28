import SwiftUI

@main
struct FishOrNotApp: App {
    @State private var store: AppStore
    private let engine: DemoRecommendationEngine
    private let liveEngine: LiveRecommendationEngine
    private let demo: Bool
    private var clock: () -> Date = { Date() }
    private var estimator = IceEstimator.live

    init() {
        #if DEBUG
        let suite = ProcessInfo.processInfo.environment["FISH_OR_NOT_TEST_PROFILE"]
        let scenario = ProcessInfo.processInfo.environment["FISH_OR_NOT_TEST_SCENARIO"] ?? ""
        let todayOnly = scenario == "today"
        demo = scenario == "demo" || todayOnly
        let localStore = AppStore(defaults: suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard)
        if scenario.hasPrefix("live-") { localStore.preferences.choose(.openWater) }
        if scenario.hasPrefix("live-") && scenario != "live-no-origin" {
            localStore.startingPoint = .init(name: "Minneapolis", coordinate: .init(latitude: 44.9778, longitude: -93.2650), kind: .manual)
        }
        if scenario.hasPrefix("ice-") {
            // Fixed to 9 AM in Minnesota so an ice window today does not depend on when the tests run. The network check uses the real clock.
            let morning = MinnesotaTime.calendar.startOfDay(for: .now).addingTimeInterval(9 * 3600)
            if scenario != "ice-network" { clock = { morning } }
            localStore.startingPoint = .init(name: "Minneapolis", coordinate: .init(latitude: 44.9778, longitude: -93.2650), kind: .manual)
            localStore.preferences.choose(.ice)
            liveEngine = scenario == "ice-network" ? .init(weather: NWSWeatherService(), routes: MapKitRouteService.shared, iceIn: IceInService.shared, air: AirHistoryService.shared)
                : .init(weather: TestIceWeather(scenario: scenario, now: morning), routes: TestRoutes(delay: scenario == "ice-slow" ? 1.2 : 0, now: morning), iceIn: nil, air: TestAirHistory(scenario: scenario))
            if scenario != "ice-network" { estimator = .init(air: TestAirHistory(scenario: scenario), iceIn: nil) }
        } else if scenario.hasPrefix("live-") && scenario != "live-network" && scenario != "live-no-origin" {
            liveEngine = .init(weather: TestWeather(fail: scenario == "live-weather-error", noWindow: scenario == "live-no-window"), routes: TestRoutes(delay: scenario == "live-slow" ? 2 : 0))
        } else { liveEngine = .init(weather: NWSWeatherService(), routes: MapKitRouteService.shared, iceIn: IceInService.shared, air: AirHistoryService.shared) }
        engine = DemoRecommendationEngine(windows: todayOnly ? [DemoRecommendationEngine.fixtures[0]] : DemoRecommendationEngine.fixtures)
        _store = State(initialValue: localStore)
        #else
        engine = DemoRecommendationEngine()
        demo = false
        liveEngine = .init(weather: NWSWeatherService(), routes: MapKitRouteService.shared, iceIn: IceInService.shared, air: AirHistoryService.shared)
        _store = State(initialValue: AppStore())
        #endif
    }
    var body: some Scene {
        WindowGroup {
            HomeView(store: store, engine: engine, liveEngine: liveEngine, demo: demo, clock: clock)
                .environment(\.iceEstimator, estimator)
                .tint(Palette.ice)
                .preferredColorScheme(.dark)
        }
    }
}
