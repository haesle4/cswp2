import XCTest

/// End-to-end against the real backend + Ollama. Skipped unless requested:
///   1. start the backend (see README)
///   2. TEST_RUNNER_LIVE_BACKEND=1 xcodebuild test ... -only-testing:HanziPracticeUITests/LiveBackendUITests
/// Note: this grades one real word in the backend's database.
final class LiveBackendUITests: XCTestCase {
    func testGenerateSubmitGradeAgainstRealBackend() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_BACKEND"] == "1", "set LIVE_BACKEND=1 to run")
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["today.progress"].waitForExistence(timeout: 10))
        app.buttons["Generate"].tap()
        let english = app.staticTexts["prompt.english"]
        let done = app.staticTexts["prompt.done"]
        let appeared = english.waitForExistence(timeout: 120) || done.exists
        XCTAssertTrue(appeared, "no sentence; error: \(app.staticTexts["prompt.error"].label)")
        try XCTSkipIf(done.exists, "today's plan is already finished")

        app.buttons["Submit"].tap()
        XCTAssertTrue(app.staticTexts["prompt.chinese"].waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "live-revealed \(english.label) | \(app.staticTexts["prompt.chinese"].label)"
        shot.lifetime = .keepAlways
        add(shot)

        let number = app.staticTexts["prompt.number"].label.dropLast()   // "1)" → "1"
        app.buttons["Good"].tap()   // then the next question loads by itself
        // Once the next question is the active one, the graded question answers to its q<number> id.
        let moved = app.staticTexts["q\(number).chinese"].waitForExistence(timeout: 300)
        XCTAssertTrue(moved || app.staticTexts["prompt.done"].exists, "no next question after grading")
    }
}
