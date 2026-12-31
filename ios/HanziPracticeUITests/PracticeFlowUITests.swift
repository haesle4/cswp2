import XCTest

/// Smoke test of the core loop. Runs offline with the mock API.
/// To run against the real backend instead, remove "-mockAPI" (backend must be running).
final class PracticeFlowUITests: XCTestCase {
    func testGenerateWriteSubmitReveal() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-mockAPI", "-resetNotebook"]
        app.launch()
        let indicator = app.staticTexts["page.indicator"]
        XCTAssertEqual(indicator.label, "New page")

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
        XCTAssertEqual(indicator.label, "Page 1 of 1")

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

        // Generate turns to a fresh page; flipping back shows page 1 as it was left.
        app.buttons["Generate"].tap()
        XCTAssertTrue(app.buttons["Submit"].waitForEnabled(timeout: 5))
        XCTAssertEqual(app.staticTexts["prompt.number"].label, "2)")
        XCTAssertEqual(indicator.label, "Page 2 of 2")
        XCTAssertFalse(app.staticTexts["prompt.chinese"].exists)
        app.buttons["Previous page"].tap()
        XCTAssertTrue(waitForLabel(app.staticTexts["prompt.number"], "1)"))
        XCTAssertTrue(app.staticTexts["prompt.chinese"].exists, "old page keeps its red answer")
        XCTAssertTrue(app.staticTexts["page.caption"].label.hasSuffix("Good"))
        XCTAssertTrue(app.buttons["Clear page"].isEnabled, "old page keeps its writing")
        XCTAssertFalse(app.buttons["Submit"].isEnabled)
        attach(app, name: "4-flipped-back")
        app.buttons["Next page"].tap()
        XCTAssertTrue(waitForLabel(app.staticTexts["prompt.number"], "2)"))
        XCTAssertTrue(app.buttons["Submit"].waitForEnabled(timeout: 5))

        // Finish the day (mock plan = 3 new words), then see "All done" on the blank page.
        app.buttons["Submit"].tap()
        app.buttons["Easy"].tap()
        XCTAssertTrue(app.staticTexts["prompt.graded"].waitForExistence(timeout: 5))
        app.buttons["Generate"].tap()
        XCTAssertTrue(app.buttons["Submit"].waitForEnabled(timeout: 5))
        XCTAssertEqual(app.staticTexts["prompt.number"].label, "3)")
        app.buttons["Submit"].tap()
        app.buttons["Easy"].tap()
        XCTAssertTrue(app.staticTexts["prompt.graded"].waitForExistence(timeout: 5))
        app.buttons["Generate"].tap()
        XCTAssertTrue(app.staticTexts["prompt.done"].waitForExistence(timeout: 5))
        XCTAssertEqual(indicator.label, "New page")
        attach(app, name: "5-done")

        app.buttons["Session"].tap()
        XCTAssertTrue(app.staticTexts["Study plan"].waitForExistence(timeout: 5))
        attach(app, name: "6-session-menu")

        // Relaunch: the notebook (pages, answers, handwriting) is still there.
        app.terminate()
        app.launchArguments = ["-mockAPI"]
        app.launch()
        XCTAssertTrue(waitForLabel(app.staticTexts["page.indicator"], "Page 3 of 3"))
        XCTAssertEqual(app.staticTexts["prompt.number"].label, "3)")
        app.buttons["Previous page"].tap()
        app.buttons["Previous page"].tap()
        XCTAssertTrue(waitForLabel(app.staticTexts["prompt.number"], "1)"))
        XCTAssertTrue(app.staticTexts["prompt.chinese"].exists)
        XCTAssertTrue(app.buttons["Clear page"].waitForEnabled(timeout: 5), "page 1's writing was saved")
        attach(app, name: "7-after-relaunch")
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists && element.label == label { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }

    private func attach(_ app: XCUIApplication, name: String) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))   // let a page turn finish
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
