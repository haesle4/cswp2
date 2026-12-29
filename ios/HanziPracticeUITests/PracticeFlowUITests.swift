import XCTest

/// Smoke test of the core loop. Runs offline with the mock API.
/// To run against the real backend instead, remove "-mockAPI" (backend must be running).
final class PracticeFlowUITests: XCTestCase {
    func testGenerateWriteSubmitReveal() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-mockAPI"]
        app.launch()

        app.buttons["Generate"].tap()
        let english = app.staticTexts["prompt.english"]
        XCTAssertTrue(english.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["prompt.chinese"].exists, "answer must stay hidden until Submit")

        // Draw a stroke in the middle of the page.
        let page = app.windows.firstMatch
        let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
        let end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.65))
        start.press(forDuration: 0.05, thenDragTo: end)
        let undo = app.buttons["Undo"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: undo)
        waitForExpectations(timeout: 5)   // drawing a stroke enables Undo

        // Undo removes the stroke, Redo brings it back.
        undo.tap()
        XCTAssertTrue(app.buttons["Redo"].isEnabled)
        app.buttons["Redo"].tap()
        XCTAssertTrue(app.buttons["Clear page"].isEnabled)
        attach(app, name: "1-prompting")

        app.buttons["Submit"].tap()
        XCTAssertTrue(app.staticTexts["prompt.chinese"].waitForExistence(timeout: 5))
        attach(app, name: "2-revealed")

        app.buttons["Session"].tap()
        XCTAssertTrue(app.staticTexts["Study words"].waitForExistence(timeout: 5))
        attach(app, name: "3-session-menu")
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
