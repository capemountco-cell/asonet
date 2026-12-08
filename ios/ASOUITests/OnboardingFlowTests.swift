import XCTest

/// End-to-end smoke test of first-run navigation. Needs no network.
final class OnboardingFlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testOnboardingSkipReachesEveryTab() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingReset"]
        app.launch()

        let start = app.buttons["getStarted"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()

        XCTAssertTrue(app.textFields["appSearchField"].waitForExistence(timeout: 5))
        let skip = app.buttons["skipOnboarding"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()

        XCTAssertTrue(app.buttons["emptyTrackApp"].waitForExistence(timeout: 10), "Today shows the empty state")
        attach(app, "today-empty")

        for tab in ["Explore", "Settings", "Today"] {
            let button = app.tabBars.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 5), "\(tab) tab exists")
            button.tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 5), "\(tab) screen opened")
        }
        app.tabBars.buttons["Explore"].tap()
        XCTAssertTrue(app.textFields["exploreSearch"].waitForExistence(timeout: 5), "Explore has a labelled search field")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
