import XCTest

/// Stats shows today's Screen Time, and another day once its bar is tapped.
final class ScreenTimeTests: XCTestCase {
    @MainActor func testTappingADayShowsIt() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["DRIFT_DEMO": "1", "DRIFT_SCREEN": "stats", "DRIFT_SCROLL": "screen"]
        app.launch()
        let said = { (words: String) in app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch }
        XCTAssertTrue(said("on your phone today").waitForExistence(timeout: 10))
        sleep(1)
        let day = Calendar.current.date(byAdding: .day, value: -3, to: .now.addingTimeInterval(-4 * 3600))!
        app.buttons[day.formatted(.dateTime.weekday(.wide).month().day())].firstMatch.tap()
        XCTAssertTrue(said("on your phone on \(day.formatted(.dateTime.weekday(.wide)))").waitForExistence(timeout: 3))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "screentime"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
