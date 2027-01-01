import XCTest

/// Smoke test of the core loop. Runs offline with the mock API.
/// To run against the real backend instead, remove "-mockAPI" (backend must be running).
final class PracticeFlowUITests: XCTestCase {
    func testProgressPopoverShowsEveryLevel() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-mockAPI", "-resetNotebook"]
        app.launch()
        app.buttons["toolbar.progress"].tap()
        let hsk1 = app.descendants(matching: .any)["progress.level1"]
        XCTAssertTrue(hsk1.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["progress.level4"].exists)
        XCTAssertTrue(hsk1.label.contains("0 of 500 started"), hsk1.label)
        attach(app, name: "progress")
    }

    func testSessionSettingsSwitchSentenceSource() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-mockAPI", "-resetNotebook"]
        app.launch()
        app.buttons["Session"].tap()
        let qwen = app.segmentedControls["settings.sentenceSource"].buttons["Qwen"]
        XCTAssertTrue(qwen.waitForExistence(timeout: 5))
        XCTAssertTrue(app.segmentedControls["settings.sentenceSource"].buttons["Tatoeba"].isSelected, "Tatoeba is the default")
        qwen.tap()
        XCTAssertTrue(qwen.isSelected)
        let plus = app.segmentedControls["settings.startLevel"].buttons["HSK 5+"]
        plus.tap()
        XCTAssertTrue(plus.isSelected)
        XCTAssertTrue(app.staticTexts["Every sentence is written on your Mac by the local Qwen model."].exists)
        attach(app, name: "session settings")
    }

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

        // Write under the question.
        let page = app.windows.firstMatch
        let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.22))
        let end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.26))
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
        // The red answer sits below the writing (the stroke ends at 26% of the window height).
        XCTAssertGreaterThan(answer.frame.minY, page.frame.height * 0.26)
        // Pinyin goes right under the red answer.
        let pinyin = app.staticTexts["prompt.pinyin"]
        XCTAssertTrue(pinyin.exists)
        XCTAssertEqual(pinyin.label, "Wǒ shì xuésheng.")
        XCTAssertGreaterThanOrEqual(pinyin.frame.minY, answer.frame.maxY)
        attach(app, name: "2-revealed")

        let firstAnswerBottom = pinyin.frame.maxY
        // Grading moves straight on: the next question appears on the same page, below the red answer.
        app.buttons["Good"].tap()
        XCTAssertTrue(app.buttons["Submit"].waitForEnabled(timeout: 5))
        XCTAssertEqual(progress.label, "Today 1 / 3")
        XCTAssertEqual(app.staticTexts["prompt.number"].label, "2)")
        XCTAssertEqual(indicator.label, "Page 1 of 1")
        XCTAssertTrue(app.staticTexts["q1.chinese"].exists, "question 1 keeps its red answer")
        XCTAssertTrue(app.staticTexts["q1.caption"].label.hasSuffix("Good"))
        XCTAssertGreaterThan(app.staticTexts["prompt.number"].frame.minY, firstAnswerBottom)
        attach(app, name: "3-second-question")

        // Finish the day (mock plan = 3 new words); grading the last one carries on with extra practice.
        app.buttons["Submit"].tap()
        app.buttons["Easy"].tap()
        XCTAssertTrue(app.buttons["Submit"].waitForEnabled(timeout: 5))
        XCTAssertEqual(app.staticTexts["prompt.number"].label, "3)")
        app.buttons["Submit"].tap()
        app.buttons["Easy"].tap()
        XCTAssertTrue(app.buttons["Submit"].waitForEnabled(timeout: 5))
        XCTAssertEqual(app.staticTexts["prompt.number"].label, "4)")
        XCTAssertTrue(app.staticTexts["prompt.caption"].label.hasPrefix("Review"), "an extra question, not a new word")
        // Once the plan is done, the counter becomes the tracker.
        let tracker = app.staticTexts["tracker.today"]
        XCTAssertTrue(tracker.waitForExistence(timeout: 5))
        XCTAssertEqual(tracker.label, "Today 0 reviews · 3 new")
        XCTAssertEqual(app.staticTexts["tracker.total"].label, "All time 0 reviews · 3 words")
        XCTAssertFalse(progress.exists)
        XCTAssertFalse(app.staticTexts["prompt.done"].exists, "no 'All done' message")
        attach(app, name: "4-extra-practice")

        // Page 1 was full, so question 4 started page 2. Turn back to page 1 and forward again.
        XCTAssertTrue(waitForLabel(indicator, "Page 2 of 2"), "a full page turns over")
        app.buttons["Previous page"].tap()
        XCTAssertTrue(waitForLabel(indicator, "Page 1 of 2"))
        XCTAssertTrue(app.staticTexts["q2.chinese"].exists)
        app.buttons["Next page"].tap()
        XCTAssertTrue(waitForLabel(indicator, "Page 2 of 2"))

        app.buttons["Session"].tap()
        XCTAssertTrue(app.staticTexts["Study plan"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["data.progressSaved"].label.hasPrefix("Progress copy saved"))
        attach(app, name: "5-session-menu")
        app.buttons["data.export"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 10)
                      || app.collectionViews.cells["Save to Files"].waitForExistence(timeout: 2),
                      "share sheet opens with the backup")
        attach(app, name: "5b-share-sheet")

        // Relaunch: the notebook (questions, answers, handwriting) is still there.
        app.terminate()
        app.launchArguments = ["-mockAPI"]
        app.launch()
        let pageIndicator = app.staticTexts["page.indicator"]
        XCTAssertTrue(waitForLabel(pageIndicator, "Page 2 of 2"), "opens at the last page")
        XCTAssertEqual(app.staticTexts["prompt.number"].label, "4)")
        XCTAssertTrue(app.buttons["Submit"].waitForEnabled(timeout: 5), "the open question can still be answered")
        app.buttons["Previous page"].tap()
        XCTAssertTrue(waitForLabel(pageIndicator, "Page 1 of 2"))
        XCTAssertTrue(app.staticTexts["q3.caption"].label.hasSuffix("Easy"), "grades are kept")
        XCTAssertTrue(app.staticTexts["q1.chinese"].exists)
        XCTAssertTrue(app.buttons["Clear page"].waitForEnabled(timeout: 5), "the page's writing was saved")
        attach(app, name: "6-after-relaunch")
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
