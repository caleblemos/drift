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
        let caption = said("on your phone today").frame
        // The fourth of seven bars, three days ago.
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX + 12, dy: caption.maxY + 110)).tap()
        let day = Calendar.current.date(byAdding: .day, value: -3, to: .now.addingTimeInterval(-4 * 3600))!
        XCTAssertTrue(said("on your phone on \(day.formatted(.dateTime.weekday(.wide)))").waitForExistence(timeout: 3))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "screentime"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
