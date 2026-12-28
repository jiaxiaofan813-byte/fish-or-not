import XCTest

final class IceUITests: XCTestCase {
    @MainActor private func launch(_ scenario: String, chinese: Bool = false, arguments: [String] = [], profile: String = "ui-ice.\(UUID().uuidString)") -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["FISH_OR_NOT_TEST_PROFILE"] = profile
        app.launchEnvironment["FISH_OR_NOT_TEST_SCENARIO"] = scenario
        app.launchArguments = ["-AppleLanguages", chinese ? "(zh-Hans)" : "(en)", "-AppleLocale", chinese ? "zh_CN" : "en_US"] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["fishButton"].waitForExistence(timeout: 10))
        return app
    }
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 8) {
        for _ in 0..<swipes where !(element.exists && element.isHittable) { app.swipeUp() }
    }
    @MainActor private func ask(_ app: XCUIApplication, expecting id: String = "liveDecision") -> String {
        app.buttons["fishButton"].tap()
        let verdict = app.staticTexts[id]
        XCTAssertTrue(verdict.waitForExistence(timeout: 15))
        return verdict.label
    }

    @MainActor func testMeasuredIceOverridesAGoodDay() {
        let app = launch("ice-good")
        capture("Ice home")
        XCTAssertEqual(ask(app), "FISH.")
        XCTAssertTrue(app.staticTexts["iceStatus"].label.hasPrefix("Ice estimate: "), app.staticTexts["iceStatus"].label)
        capture("Fish answer")
        reveal(app.buttons["measureIceButton"], in: app); app.buttons["measureIceButton"].tap()
        XCTAssertTrue(app.staticTexts["iceVerdict"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["saveIceReading"].isEnabled)
        capture("Estimate on the ice check")
        for _ in 0..<6 { app.buttons["iceThicker"].tap() }
        XCTAssertEqual(app.staticTexts["iceVerdict"].label, "STAY OFF.")
        capture("Three inches")
        reveal(app.buttons["saveIceReading"], in: app); app.buttons["saveIceReading"].tap()
        app.buttons["doneIceCheck"].tap()
        XCTAssertTrue(app.staticTexts["liveDecision"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["liveDecision"].label, "STAY OFF.")
        XCTAssertFalse(app.buttons["liveNavigateButton"].exists)
        capture("Stay off answer")
        reveal(app.buttons["measureIceButton"], in: app); app.buttons["measureIceButton"].tap()
        XCTAssertTrue(app.buttons["iceThicker"].waitForExistence(timeout: 5))
        for _ in 0..<6 { app.buttons["iceThicker"].tap() }
        XCTAssertEqual(app.staticTexts["iceVerdict"].label, "MEETS THE MINIMUM.")
        // Six inches of white ice counts as three inches of clear ice.
        app.segmentedControls.buttons["White ice"].tap()
        XCTAssertEqual(app.staticTexts["iceVerdict"].label, "STAY OFF.")
        capture("White ice counts half")
        app.segmentedControls.buttons["Clear ice"].tap()
        reveal(app.buttons["saveIceReading"], in: app); app.buttons["saveIceReading"].tap()
        app.buttons["doneIceCheck"].tap()
        XCTAssertEqual(app.staticTexts["liveDecision"].label, "FISH.")
        reveal(app.buttons["liveNavigateButton"], in: app)
        XCTAssertTrue(app.buttons["liveNavigateButton"].isEnabled)
        capture("Measured answer with actions")
    }

    @MainActor func testPackListTicksAreKept() {
        let app = launch("ice-good")
        _ = ask(app)
        reveal(app.buttons["packListButton"], in: app); app.buttons["packListButton"].tap()
        let picks = app.buttons["pack-picks"]
        XCTAssertTrue(picks.waitForExistence(timeout: 5)); picks.tap()
        XCTAssertTrue(picks.isSelected)
        XCTAssertFalse(app.buttons["pack-co"].exists)
        capture("Pack list")
        app.buttons["donePacking"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["shelterToggle"].tap()
        _ = ask(app)
        reveal(app.buttons["packListButton"], in: app); app.buttons["packListButton"].tap()
        XCTAssertTrue(app.buttons["pack-picks"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["pack-picks"].isSelected)
        let detector = app.buttons["pack-co"]
        reveal(detector, in: app); XCTAssertTrue(detector.exists)
        capture("Pack list with shelter")
    }

    @MainActor func testDangerousColdSaysNotTodayAndWhy() {
        let app = launch("ice-cold")
        XCTAssertEqual(ask(app), "NOT TODAY.")
        XCTAssertTrue(app.staticTexts["verdictReason"].label.contains("Wind chill"), app.staticTexts["verdictReason"].label)
        XCTAssertTrue(app.staticTexts["tripLake"].exists)
        capture("Not today")
        reveal(app.staticTexts["comparisonSummary"], in: app)
        capture("Why and comparison")
    }

    @MainActor func testThinIceIsANoOnACalmDay() {
        let app = launch("ice-thin")
        XCTAssertEqual(ask(app), "NOT TODAY.")
        XCTAssertTrue(app.staticTexts["verdictReason"].label.contains("too thin"), app.staticTexts["verdictReason"].label)
        XCTAssertTrue(app.staticTexts["tripLake"].exists)
        capture("Thin ice answer")
        reveal(app.staticTexts["iceEstimateSource"], in: app)
        capture("Thin ice estimate")
    }

    @MainActor func testChineseThinIceAndLakePage() {
        let app = launch("ice-thin", chinese: true)
        XCTAssertEqual(ask(app), "今天先不钓。")
        capture("Chinese thin ice answer")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["exploreWatersButton"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("27003100\n")
        let lake = app.buttons["water-mn-27003100"]
        XCTAssertTrue(lake.waitForExistence(timeout: 5)); lake.tap()
        XCTAssertTrue(app.staticTexts["lakeIceEstimate"].waitForExistence(timeout: 5))
        reveal(app.staticTexts["lakeIceEstimate"], in: app)
        capture("Chinese lake estimate")
    }

    @MainActor func testAWeekOfGalesHasNoWindow() {
        let app = launch("ice-storm")
        XCTAssertEqual(ask(app, expecting: "liveNoWindow"), "NOT THIS WEEK.")
        XCTAssertFalse(app.buttons["liveNavigateButton"].exists)
        XCTAssertFalse(app.buttons["packListButton"].exists)
        capture("Not this week")
    }

    @MainActor func testChineseIceTrip() {
        let app = launch("ice-thaw", chinese: true)
        capture("Chinese ice home")
        XCTAssertEqual(ask(app), "钓！")
        capture("Chinese fish answer")
        reveal(app.buttons["measureIceButton"], in: app); app.buttons["measureIceButton"].tap()
        XCTAssertTrue(app.buttons["iceThicker"].waitForExistence(timeout: 5))
        for _ in 0..<9 { app.buttons["iceThicker"].tap() }
        XCTAssertEqual(app.staticTexts["iceVerdict"].label, "能走，别久坐。")
        capture("Chinese ice check")
        app.buttons["doneIceCheck"].tap()
        reveal(app.buttons["packListButton"], in: app)
        capture("Chinese trip")
        app.buttons["packListButton"].tap()
        XCTAssertTrue(app.buttons["pack-picks"].waitForExistence(timeout: 5))
        capture("Chinese pack list")
    }

    @MainActor func testSeasonSwitchAndQuickIceCheck() {
        let app = launch("ice-good")
        app.buttons["iceCheckButton"].tap()
        XCTAssertTrue(app.staticTexts["iceVerdict"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["saveIceReading"].exists)
        app.buttons["doneIceCheck"].tap()
        app.buttons["season-openWater"].tap()
        XCTAssertTrue(app.buttons["season-openWater"].isSelected)
        XCTAssertFalse(app.buttons["shelterToggle"].exists)
        XCTAssertFalse(app.buttons["iceCheckButton"].exists)
        capture("Open water home")
    }

    @MainActor func testAeratedLakeWarnsOnItsPage() {
        let app = launch("ice-good")
        app.buttons["exploreWatersButton"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("02000300\n")
        let lake = app.buttons["water-mn-02000300"]
        XCTAssertTrue(lake.waitForExistence(timeout: 5)); lake.tap()
        XCTAssertTrue(app.staticTexts["aeratedWarning"].waitForExistence(timeout: 5) || app.descendants(matching: .any)["aeratedWarning"].exists)
        capture("Aerated lake")
    }

    @MainActor func testLargeTextKeepsTheMainControlsReachable() {
        let app = launch("ice-good", arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        capture("Large text home")
        XCTAssertTrue(app.buttons["fishButton"].isHittable)
        reveal(app.buttons["Preferences"], in: app); XCTAssertTrue(app.buttons["Preferences"].isHittable)
        capture("Large text controls")
        XCTAssertEqual(ask(app), "FISH.")
        capture("Large text answer")
        reveal(app.buttons["measureIceButton"], in: app); app.buttons["measureIceButton"].tap()
        XCTAssertTrue(app.staticTexts["iceVerdict"].waitForExistence(timeout: 5))
        capture("Large text ice check")
    }

    /// Runs on any device; made for looking at iPad and phone landscape layouts.
    @MainActor func testRotatedLayouts() {
        let app = launch("ice-good")
        capture("Portrait home")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["fishButton"].isHittable)
        capture("Landscape home")
        XCTAssertEqual(ask(app), "FISH.")
        capture("Landscape answer")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.staticTexts["liveDecision"].waitForExistence(timeout: 5))
        capture("Portrait answer")
        reveal(app.buttons["measureIceButton"], in: app); app.buttons["measureIceButton"].tap()
        XCTAssertTrue(app.buttons["iceThicker"].waitForExistence(timeout: 5))
        for _ in 0..<14 { app.buttons["iceThicker"].tap() }
        capture("Portrait ice check")
        XCUIDevice.shared.orientation = .landscapeLeft
        capture("Landscape ice check")
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor func testRealNetworkIceTrip() {
        let app = launch("ice-network")
        app.buttons["fishButton"].tap()
        let done = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.staticTexts["liveDecision"].exists || app.staticTexts["liveNoWindow"].exists || app.staticTexts["planningError"].exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 120), .completed)
        XCTAssertFalse(app.staticTexts["planningError"].exists)
        capture("Real ice answer")
        app.swipeUp(); capture("Real ice answer 2")
        app.swipeUp(); capture("Real ice answer 3")
        let summary = app.staticTexts["comparisonSummary"]
        reveal(summary, in: app)
        print("REAL_ICE: \(summary.label)")
        capture("Real ice comparison")
    }

    @MainActor private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 0.7)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
