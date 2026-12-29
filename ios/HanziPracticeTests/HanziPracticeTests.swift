import XCTest
@testable import HanziPractice

final class WordParserTests: XCTestCase {
    func testMixedSeparatorsTrimAndDedupe() {
        XCTAssertEqual(WordParser.parse("学校, 喜欢，朋友、学校\n 老师 ,,"), ["学校", "喜欢", "朋友", "老师"])
    }

    func testEmpty() {
        XCTAssertEqual(WordParser.parse("  , ，"), [])
    }
}

final class PracticeItemDecodingTests: XCTestCase {
    func testDecodesBackendJSON() throws {
        let json = """
        {"id":"abc","english":"The school is big.","chinese":"学校很大。","target_words":["学校"],
         "meta":{"generator":"llm","model":"ollama:qwen2.5","attempts":1}}
        """.data(using: .utf8)!
        let item = try JSONDecoder().decode(PracticeItem.self, from: json)
        XCTAssertEqual(item.chinese, "学校很大。")
        XCTAssertEqual(item.targetWords, ["学校"])
        XCTAssertEqual(item.meta["attempts"], .number(1))
    }

    func testToleratesMissingOptionalFields() throws {
        let json = #"{"id":"abc","english":"Hi.","chinese":"你好。"}"#.data(using: .utf8)!
        let item = try JSONDecoder().decode(PracticeItem.self, from: json)
        XCTAssertEqual(item.targetWords, [])
        XCTAssertEqual(item.meta, [:])
    }
}

private struct FailingAPI: PracticeAPI {
    func nextSentence() async throws -> PracticeItem { throw APIError.server(status: 409, detail: "The word list is empty.") }
    func fetchWords() async throws -> [String] { [] }
    func saveWords(_ words: [String]) async throws -> [String] { words }
}

private actor RecordingHandler: SubmissionHandler {
    private(set) var received: [PracticeItem] = []
    func handle(_ submission: Submission) async throws { received.append(submission.item) }
}

@MainActor
final class PracticeSessionTests: XCTestCase {
    func testGenerateThenSubmitReveals() async {
        let handler = RecordingHandler()
        let session = PracticeSession(api: MockPracticeAPI(latency: .zero), canvas: CanvasController(),
                                      submissionHandler: handler)
        XCTAssertEqual(session.phase, .empty)
        XCTAssertFalse(session.canSubmit)

        await session.generate()
        guard case .prompting(let item) = session.phase else { return XCTFail("expected prompting, got \(session.phase)") }
        XCTAssertTrue(session.canSubmit)

        await session.submit()
        XCTAssertEqual(session.phase, .revealed(item))
        XCTAssertFalse(session.canSubmit)
        let received = await handler.received
        XCTAssertEqual(received, [item])
    }

    func testSubmitIgnoredBeforeGenerate() async {
        let session = PracticeSession(api: MockPracticeAPI(latency: .zero), canvas: CanvasController(),
                                      submissionHandler: NoOpSubmissionHandler())
        await session.submit()
        XCTAssertEqual(session.phase, .empty)
    }

    func testServerErrorShowsDetail() async {
        let session = PracticeSession(api: FailingAPI(), canvas: CanvasController(),
                                      submissionHandler: NoOpSubmissionHandler())
        await session.generate()
        XCTAssertEqual(session.phase, .failed("The word list is empty."))
    }
}
