import XCTest

/// The tide outside the app: in the Dynamic Island, held open, and on the Lock Screen.
final class LiveActivityTests: XCTestCase {
    @MainActor func testTheTideOutsideTheApp() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["DRIFT_DEMO": "1", "DRIFT_SCREEN": "live", "DRIFT_MOOD": "day"]
        app.launch()
        XCTAssertTrue(app.buttons["Talk"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sleep(2)
        keep("island")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.033)).press(forDuration: 1.2)
        XCTAssertTrue(springboard.staticTexts["Check in"].waitForExistence(timeout: 5))
        sleep(1)
        keep("expanded")
        XCUIDevice.shared.press(.home)
        sleep(1)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.001)).press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8)))
        // iOS asks once, right on the activity.
        if springboard.buttons["Allow"].waitForExistence(timeout: 3) { springboard.buttons["Allow"].tap() }
        sleep(2)
        keep("lockscreen")
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
