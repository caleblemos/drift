import XCTest

/// The whole way round on a fresh install: setup, pairing, an answer, sorting on a real driftd, and a fix by hand.
/// scripts/ui-test.sh starts a throwaway driftd and passes its pairing link in.
final class FirstAnswerTests: XCTestCase {
    @MainActor func testFirstAnswer() throws {
        continueAfterFailure = false
        let link = try XCTUnwrap(ProcessInfo.processInfo.environment["DRIFT_LINK"])
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()
        app.buttons["Next"].tap()
        app.buttons["Next"].tap()
        if app.buttons["Not now"].waitForExistence(timeout: 1) { app.buttons["Not now"].tap() } else { app.buttons["Next"].tap() }
        app.buttons["Start tomorrow"].tap()
        for _ in 0..<2 {
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 3) { allow.tap() }
        }
        // The sky wants a rough place.
        let place = springboard.buttons["Allow While Using App"]
        if place.waitForExistence(timeout: 4) { place.tap() }
        XCTAssertTrue(app.buttons["Talk"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Trial run"].exists)
        app.open(try XCTUnwrap(URL(string: link)))
        // The simulator's keychain outlives the app, so from the second run on this is a different server and has to be agreed to.
        if app.alerts["Pair with another server?"].waitForExistence(timeout: 2) { app.alerts.buttons["Pair"].tap() }
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 1), "Pairing was refused")

        app.buttons["Talk"].tap()
        // The simulator has no speech engine, so this also covers falling back to typing.
        app.buttons["Type instead"].tap()
        app.typeText("worked on a bunch of stuff")
        app.buttons["Log it"].tap()
        app.buttons["Half there"].tap()
        app.buttons["Sort of"].tap()
        // Too vague to sort, so it asks. The answer re-sorts the same entry.
        XCTAssertTrue(app.buttons["Answer"].waitForExistence(timeout: 40))
        keep("question")
        app.buttons["Answer"].tap()
        app.buttons["Type instead"].tap()
        app.typeText("Northline onboarding for ten minutes then I scrolled reels")
        app.buttons["Answer"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'reels'")).firstMatch.waitForExistence(timeout: 40))
        keep("result")
        app.buttons["Done"].firstMatch.tap()

        app.buttons["Day"].firstMatch.tap()
        // "Scrolled reels" can only be drift, and it only says so once the server has answered.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'reels' AND label CONTAINS 'Drift'")).firstMatch.waitForExistence(timeout: 30))
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'northline' AND label CONTAINS '10m'")).firstMatch
        XCTAssertTrue(row.exists)
        keep("sorted")

        row.tap()
        app.buttons["Meetings"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'northline' AND label CONTAINS 'Meetings'")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["Stats"].firstMatch.tap()
        // Trial answers stay out of the stats.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'start with day 1'")).firstMatch.waitForExistence(timeout: 5))
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
