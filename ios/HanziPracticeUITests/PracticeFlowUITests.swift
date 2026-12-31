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

        let progress = app.staticTexts["today.progress"]
        XCTAssertEqual(progress.label, "Today 0 / 3")

        XCTAssertEqual(app.staticTexts["prompt.number"].label, "1)")

        app.buttons["Submit"].tap()
        let answer = app.staticTexts["prompt.chinese"]
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        // The red answer sits below the user's writing (the stroke ends at 65% of the window height).
        XCTAssertGreaterThan(answer.frame.minY, page.frame.height * 0.65)
        attach(app, name: "2-revealed")

        app.buttons["Good"].tap()
        XCTAssertTrue(app.staticTexts["prompt.graded"].waitForExistence(timeout: 5))
        XCTAssertEqual(progress.label, "Today 1 / 3")
        attach(app, name: "3-graded")

        // Finish the day (mock plan = 3 new words), then see "All done".
        for n in 2...3 {
            app.buttons["Generate"].tap()
            XCTAssertTrue(app.buttons["Submit"].waitForEnabled(timeout: 5))
            XCTAssertEqual(app.staticTexts["prompt.number"].label, "\(n))")
            app.buttons["Submit"].tap()
            app.buttons["Easy"].tap()
            XCTAssertTrue(app.staticTexts["prompt.graded"].waitForExistence(timeout: 5))
        }
        app.buttons["Generate"].tap()
        XCTAssertTrue(app.staticTexts["prompt.done"].waitForExistence(timeout: 5))
        attach(app, name: "4-done")

        app.buttons["Session"].tap()
        XCTAssertTrue(app.staticTexts["Study plan"].waitForExistence(timeout: 5))
        attach(app, name: "5-session-menu")
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}

private extension XCUIElement {
    func waitForEnabled(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if exists && isEnabled { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }
}
