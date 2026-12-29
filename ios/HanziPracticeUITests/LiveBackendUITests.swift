import XCTest

/// End-to-end against the real backend + Ollama. Skipped unless requested:
///   1. start the backend (see README) and set its word list to just 猫:
///        curl -X PUT localhost:8000/words -H 'content-type: application/json' -d '{"words":["猫"]}'
///   2. TEST_RUNNER_LIVE_BACKEND=1 xcodebuild test ... -only-testing:HanziPracticeUITests/LiveBackendUITests
final class LiveBackendUITests: XCTestCase {
    func testRealSentenceUsesStoredWord() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_BACKEND"] == "1", "set LIVE_BACKEND=1 to run")
        let app = XCUIApplication()
        app.launch()

        // The session menu loads the word list from the backend.
        app.buttons["Session"].tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        let loaded = NSPredicate(format: "value CONTAINS '猫'")
        expectation(for: loaded, evaluatedWith: editor)
        waitForExpectations(timeout: 10)
        app.buttons["Cancel"].tap()

        app.buttons["Generate"].tap()
        let english = app.staticTexts["prompt.english"]
        XCTAssertTrue(english.waitForExistence(timeout: 60), "no sentence; error: \(app.staticTexts["prompt.error"].label)")

        app.buttons["Submit"].tap()
        let chinese = app.staticTexts["prompt.chinese"]
        XCTAssertTrue(chinese.waitForExistence(timeout: 5))
        XCTAssertTrue(chinese.label.contains("猫"), "got \(chinese.label)")

        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = "live-revealed \(english.label) | \(chinese.label)"
        a.lifetime = .keepAlways
        add(a)
    }
}
