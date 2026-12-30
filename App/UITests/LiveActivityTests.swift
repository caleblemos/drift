import XCTest

/// Outside the app: nothing until a check-in is waiting, then in the Dynamic Island, held open, and on the Lock Screen.
final class LiveActivityTests: XCTestCase {
    @MainActor func testItShowsUpOnlyWhenACheckInWaits() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let island = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.033))
        // Booked 12 seconds ahead.
        app.launchEnvironment = ["DRIFT_DEMO": "1", "DRIFT_SCREEN": "live", "DRIFT_MOOD": "day"]
        app.launch()
        XCTAssertTrue(app.buttons["Talk"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(1)
        keep("before")
        XCTAssertFalse(springboard.staticTexts["What did you do?"].exists)
        // iOS opens it by itself.
        XCTAssertTrue(springboard.staticTexts["What did you do?"].waitForExistence(timeout: 20))
        keep("arrives")
        sleep(8)
        keep("island")
        island.press(forDuration: 1.2)
        XCTAssertTrue(springboard.staticTexts["What did you do?"].waitForExistence(timeout: 5))
        sleep(1)
        keep("expanded")
        XCUIDevice.shared.press(.home)
        sleep(1)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.001)).press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)))
        // iOS asks once, right on the activity.
        if springboard.buttons["Allow"].waitForExistence(timeout: 3) { springboard.buttons["Allow"].tap() }
        sleep(2)
        keep("lockscreen")
        // A missed one takes its place at once.
        XCUIDevice.shared.press(.home)
        app.launchEnvironment["DRIFT_SCREEN"] = "live-locked"
        app.launch()
        XCTAssertTrue(app.buttons["Talk"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(2)
        island.press(forDuration: 1.2)
        XCTAssertTrue(springboard.staticTexts["Your apps are locked"].waitForExistence(timeout: 5))
        XCTAssertFalse(springboard.staticTexts["What did you do?"].exists)
        sleep(1)
        keep("locked")
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
