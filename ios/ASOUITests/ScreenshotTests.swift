import XCTest

/// Drives the real app end to end against the live App Store and captures a
/// screenshot of every screen. Screenshots are attached to the test result and,
/// when SCREENSHOT_DIR is set (CI passes TEST_RUNNER_SCREENSHOT_DIR), written as PNGs.
final class ScreenshotTests: XCTestCase {
    private var app: XCUIApplication!
    private var index = 0

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments += ["-uiTestingReset", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    func testTourAllScreens() throws {
        // Onboarding
        let getStarted = app.buttons["Get Started"]
        XCTAssertTrue(getStarted.waitForExistence(timeout: 15), "Landing screen")
        sleep(2) // let the hero animation settle
        shot("onboarding-hero")
        getStarted.tap()

        let cont = app.buttons["Continue"]
        XCTAssertTrue(cont.waitForExistence(timeout: 10), "Country step")
        shot("onboarding-country")
        cont.tap()

        let search = app.textFields["appSearchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "Add app step")
        search.tap()
        search.typeText("Duolingo\n") // Return submits and dismisses the keyboard
        let track = app.buttons["Track"].firstMatch
        XCTAssertTrue(track.waitForExistence(timeout: 60), "Search results")
        sleep(2)
        shot("onboarding-add-app")
        track.tap()

        // Dashboard while the first refresh runs, then after it finishes.
        let card = app.buttons["appCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20), "Dashboard card")
        sleep(3)
        shot("dashboard-refreshing")
        let updated = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Updated'")).firstMatch
        _ = updated.waitForExistence(timeout: 240)
        shot("dashboard")

        // App detail
        card.tap()
        let refresh = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Refresh'")).firstMatch
        _ = refresh.waitForExistence(timeout: 10)
        sleep(1)
        shot("app-detail")
        app.swipeUp()
        sleep(1)
        shot("app-detail-keywords")

        let row = app.buttons["keywordRow"].firstMatch
        if row.waitForExistence(timeout: 5) {
            if !row.isHittable { app.swipeUp() }
            row.tap()
            sleep(2)
            shot("keyword-detail")
            let load = app.buttons["Load top 10 apps"]
            if load.waitForExistence(timeout: 3) {
                load.tap()
                _ = app.staticTexts["TITLE MATCH"].firstMatch.waitForExistence(timeout: 30)
                app.swipeUp()
                sleep(1)
                shot("keyword-detail-serp")
            }
            app.navigationBars.buttons.firstMatch.tap()
            sleep(1)
        }

        app.swipeDown()
        app.swipeDown()
        for section in ["Reviews", "Listing", "Competitors"] {
            let chip = app.buttons[section]
            guard chip.waitForExistence(timeout: 5) else { continue }
            if !chip.isHittable { chip.swipeLeft() }
            chip.tap()
            sleep(section == "Reviews" ? 4 : 2)
            app.swipeUp()
            sleep(1)
            shot("app-\(section.lowercased())")
            app.swipeDown()
            app.swipeDown()
        }

        // Research
        app.tabBars.buttons["Research"].tap()
        let field = app.textFields["researchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        shot("research")
        field.tap()
        field.typeText("habit tr")
        sleep(3)
        shot("research-suggestions") // keyboard stays up, as a user would see it
        field.typeText("acker\n")
        let ring = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'out of 100'")).firstMatch
        _ = ring.waitForExistence(timeout: 90)
        sleep(1)
        shot("keyword-analysis")
        app.swipeUp()
        sleep(1)
        shot("keyword-analysis-results")

        // Optimize
        app.tabBars.buttons["Optimize"].tap()
        sleep(2)
        shot("optimize")
        let autofill = app.buttons["Auto-fill keywords"]
        if autofill.waitForExistence(timeout: 5) {
            autofill.tap()
            sleep(1)
            app.swipeUp()
            sleep(1)
            shot("optimize-coverage")
        }

        // Charts
        app.tabBars.buttons["Charts"].tap()
        let chartRow = app.buttons["chartRow"].firstMatch
        _ = chartRow.waitForExistence(timeout: 40)
        sleep(2)
        shot("charts")
        // Per-category grossing chart (its own 1…100 ranking).
        app.buttons["Grossing"].firstMatch.tap()
        let categoryChip = app.buttons["Books"].firstMatch
        if categoryChip.waitForExistence(timeout: 5) {
            if !categoryChip.isHittable { categoryChip.swipeLeft() }
            if categoryChip.isHittable { categoryChip.tap() }
            _ = chartRow.waitForExistence(timeout: 40)
            sleep(2)
            shot("charts-category-grossing")
        }
        if chartRow.exists {
            chartRow.tap()
            _ = app.buttons["Track as my app"].waitForExistence(timeout: 30)
            sleep(2)
            shot("chart-app-sheet")
            app.buttons["Close"].firstMatch.tap()
            sleep(1)
        }

        // Settings
        app.tabBars.buttons["Apps"].tap()
        let settings = app.buttons["Settings"]
        if settings.waitForExistence(timeout: 5) {
            settings.tap()
            sleep(2)
            shot("settings")
        }
    }

    // MARK: Helpers

    private func shot(_ name: String) {
        index += 1
        let fileName = String(format: "%02d-%@", index, name)
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = fileName
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(fileName).png"))
        }
    }
}
