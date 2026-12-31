import XCTest
@testable import HanziPractice

final class DecodingTests: XCTestCase {
    func testDecodesNextResponse() throws {
        let json = """
        {"item":{"id":"abc","english":"The school is big.","chinese":"学校很大。","target_words":["学校"],
          "targets":[{"word":"学校","pinyin":"xuéxiào","meaning":"school","level":1,"is_new":true}],
          "grade_intervals":{"1":0.4,"2":1.18,"3":3.17,"4":15.69},
          "meta":{"generator":"llm","attempts":1}},
         "today":{"done":1,"total":10,"due_remaining":2,"new_remaining":7,"new_per_day":10,
                  "level_reached":1,"introduced":5,"vocab_total":3181,"finished":false}}
        """.data(using: .utf8)!
        let r = try JSONDecoder().decode(NextResponse.self, from: json)
        XCTAssertEqual(r.item?.interval(for: .good), 3.17)
        XCTAssertEqual(r.item?.isNewWord, true)
        XCTAssertEqual(r.today.vocabTotal, 3181)
    }

    func testFinishedDayHasNullItem() throws {
        let json = #"{"item":null,"today":{"done":10,"total":10,"due_remaining":0,"new_remaining":0,"new_per_day":10,"level_reached":1,"introduced":10,"vocab_total":3181,"finished":true}}"#
        let r = try JSONDecoder().decode(NextResponse.self, from: json.data(using: .utf8)!)
        XCTAssertNil(r.item)
        XCTAssertTrue(r.today.finished)
    }

    func testWordOnlyFlag() throws {
        let json = #"{"id":"a","english":"to love","chinese":"爱","meta":{"generator":"word_only"}}"#
        let item = try JSONDecoder().decode(PracticeItem.self, from: json.data(using: .utf8)!)
        XCTAssertTrue(item.isWordOnly)
        XCTAssertEqual(item.targets, [])
    }

    func testReviewRequestEncodesSnakeCase() throws {
        let data = try JSONEncoder().encode(ReviewRequest(itemId: "x", grade: 3))
        let dict = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(dict["item_id"] as? String, "x")
    }
}

final class IntervalFormatterTests: XCTestCase {
    func testShort() {
        XCTAssertEqual(IntervalFormatter.short(days: 0.005), "7m")
        XCTAssertEqual(IntervalFormatter.short(days: 0.4), "10h")
        XCTAssertEqual(IntervalFormatter.short(days: 3.17), "3d")
        XCTAssertEqual(IntervalFormatter.short(days: 45), "2mo")
        XCTAssertEqual(IntervalFormatter.short(days: 400), "1.1y")
    }

    func testLong() {
        XCTAssertEqual(IntervalFormatter.long(days: 0.4), "in 10 hours")
        XCTAssertEqual(IntervalFormatter.long(days: 1.18), "tomorrow")
        XCTAssertEqual(IntervalFormatter.long(days: 15.69), "in 16 days")
    }
}

private struct FailingAPI: PracticeAPI {
    func next(extra: Bool) async throws -> NextResponse { throw APIError.server(status: 503, detail: "Ollama is down.") }
    func submitReview(itemId: String, grade: Grade) async throws -> ReviewResponse { throw APIError.invalidResponse }
    func fetchToday() async throws -> DailyStats { throw APIError.invalidResponse }
    func fetchSettings() async throws -> StudySettings { throw APIError.invalidResponse }
    func saveSettings(_ s: StudySettings) async throws -> StudySettings { s }
}

private actor RecordingHandler: SubmissionHandler {
    private(set) var received: [PracticeItem] = []
    func handle(_ submission: Submission) async throws { received.append(submission.item) }
}

@MainActor
final class PracticeSessionTests: XCTestCase {
    private func session(_ api: PracticeAPI = MockPracticeAPI(latency: .zero, newPerDay: 2),
                         handler: SubmissionHandler = NoOpSubmissionHandler()) -> PracticeSession {
        PracticeSession(api: api, canvas: CanvasController(), submissionHandler: handler)
    }

    func testFullLoopGenerateSubmitGrade() async {
        let handler = RecordingHandler()
        let s = session(handler: handler)
        await s.start()
        XCTAssertEqual(s.today?.total, 2)

        await s.generate()
        guard case .prompting(let item) = s.phase else { return XCTFail("expected prompting, got \(s.phase)") }
        XCTAssertFalse(s.canGrade)
        XCTAssertEqual(s.questionNumber, 1)

        await s.submit()
        XCTAssertEqual(s.phase, .revealed(item))
        XCTAssertTrue(s.canGrade)
        let received = await handler.received
        XCTAssertEqual(received, [item])

        await s.grade(.good)
        guard case .graded(_, .good, let result) = s.phase else { return XCTFail("expected graded, got \(s.phase)") }
        XCTAssertEqual(result.cards.first?.intervalDays, 3.2)
        XCTAssertEqual(s.today?.done, 1)
        XCTAssertTrue(s.generateIsPrimary)

        await s.generate()
        XCTAssertEqual(s.questionNumber, 2)
    }

    func testDoneForTodayThenExtra() async {
        let s = session()
        for _ in 0..<2 {
            await s.generate(); await s.submit(); await s.grade(.easy)
        }
        await s.generate()
        guard case .doneForToday(let stats) = s.phase else { return XCTFail("expected done, got \(s.phase)") }
        XCTAssertTrue(stats.finished)

        await s.generate()   // after "done", Generate asks for extra practice
        guard case .prompting(let extra) = s.phase else { return XCTFail("expected extra item, got \(s.phase)") }
        XCTAssertFalse(extra.isNewWord)
    }

    func testCannotGradeBeforeReveal() async {
        let s = session()
        await s.generate()
        await s.grade(.good)
        guard case .prompting = s.phase else { return XCTFail("grade before reveal must be ignored") }
    }

    func testServerErrorShowsDetail() async {
        let s = session(FailingAPI())
        await s.generate()
        XCTAssertEqual(s.phase, .failed("Ollama is down."))
    }
}
