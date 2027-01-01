import PencilKit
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
        XCTAssertEqual(item.pinyin, "")                  // items saved before pinyin existed still load
    }

    func testTatoebaSentenceLinksToItsSource() throws {
        let json = #"{"id":"a","english":"I have something on.","chinese":"我有一点儿事。","meta":{"generator":"tatoeba","source_id":1234,"source_url":"https://tatoeba.org/en/sentences/show/1234","license":"CC BY 2.0 FR"}}"#
        let item = try JSONDecoder().decode(PracticeItem.self, from: json.data(using: .utf8)!)
        XCTAssertEqual(item.tatoebaURL?.absoluteString, "https://tatoeba.org/en/sentences/show/1234")
        XCTAssertFalse(item.isWordOnly)
        let written = PracticeItem(english: "I like it.", chinese: "我喜欢。", targetWords: ["喜欢"], meta: ["generator": .string("llm")])
        XCTAssertNil(written.tatoebaURL)
        XCTAssertGreaterThan(PageLayout.answerHeight(item, pageWidth: 834),
                             PageLayout.answerHeight(PracticeItem(english: item.english, chinese: item.chinese, targetWords: []), pageWidth: 834))
    }

    func testRevealUnderlinesAndNamesTheTestedWord() throws {
        let json = #"{"id":"a","english":"The car is white, very white.","chinese":"车白，很白。","targets":[{"word":"白","pinyin":"bái","meaning":"white; snowy; pure","level":2,"is_new":true}]}"#
        let item = try JSONDecoder().decode(PracticeItem.self, from: json.data(using: .utf8)!)
        let underlined = RevealText.answer(item).runs
            .filter { $0.underlineStyle != nil }
            .map { String(RevealText.answer(item)[$0.range].characters) }
        XCTAssertEqual(underlined, ["白", "白"], "every occurrence, nothing else")
        XCTAssertEqual(RevealText.caption(item, revealed: false, grade: nil), "New word · HSK 2", "hidden before the reveal")
        XCTAssertEqual(RevealText.caption(item, revealed: true, grade: .good), "New word · HSK 2 · 白 bái · white · Good")
    }

    func testProgressDecodes() throws {
        let json = #"{"levels":[{"level":1,"total":500,"started":120,"learned":30,"skipped":false},{"level":2,"total":772,"started":0,"learned":0,"skipped":false}],"learned_days":21}"#
        let p = try JSONDecoder().decode(StudyProgress.self, from: json.data(using: .utf8)!)
        XCTAssertEqual(p.learnedDays, 21)
        XCTAssertEqual(p.levels[0].startedFraction, 0.24, accuracy: 1e-9)
        XCTAssertEqual(p.levels[0].learnedFraction, 0.06, accuracy: 1e-9)
        XCTAssertEqual(p.levels[1].startedFraction, 0)
    }

    func testHSK5PlusIsTheLastLevel() {
        XCTAssertEqual(StudySettings.levels.upperBound, 5)
        XCTAssertEqual(StudySettings.levelName(5), "HSK 5+")
        XCTAssertEqual(StudySettings.levelName(2), "HSK 2")
        XCTAssertTrue(StudySettings(newPerDay: 3, startLevel: 5).levelExplanation.contains("All of HSK 1–4"))
    }

    func testTrackerCountsDecodeAndDefaultToZero() throws {
        let base = #""done":3,"total":3,"due_remaining":0,"new_remaining":0,"new_per_day":3,"level_reached":1,"introduced":3,"vocab_total":3181,"finished":true"#
        let old = try JSONDecoder().decode(DailyStats.self, from: Data("{\(base)}".utf8))   // a server from before the tracker
        XCTAssertEqual([old.reviewsToday, old.newToday, old.reviewsTotal, old.wordsSeen], [0, 0, 0, 0])
        let new = try JSONDecoder().decode(DailyStats.self, from: Data(
            "{\(base),\"reviews_today\":1,\"new_today\":8,\"reviews_total\":1240,\"words_seen\":310}".utf8))
        XCTAssertEqual(new.trackerToday, "Today 1 review · 8 new")
        XCTAssertEqual(new.trackerAllTime, "All time 1,240 reviews · 310 words")
    }

    func testSentenceSourceRoundTripsAndDefaultsToTatoeba() throws {
        let old = #"{"new_per_day":10,"start_level":2}"#   // a server from before the setting existed
        XCTAssertEqual(try JSONDecoder().decode(StudySettings.self, from: old.data(using: .utf8)!).sentenceSource, .tatoeba)
        let qwen = StudySettings(newPerDay: 5, startLevel: 1, sentenceSource: .qwen)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(qwen)) as? [String: Any]
        XCTAssertEqual(json?["sentence_source"] as? String, "qwen")
        XCTAssertEqual(try JSONDecoder().decode(StudySettings.self, from: JSONEncoder().encode(qwen)), qwen)
    }

    @MainActor
    func testProgressLoaderReportsUnavailableServer() async {
        let loader = ProgressLoader(api: FailingAPI())
        await loader.load()
        guard case .failed = loader.status else { return XCTFail("expected failure, got \(loader.status)") }
        let mock = ProgressLoader(api: MockPracticeAPI(latency: .zero))
        await mock.load()
        guard case .loaded(let p) = mock.status else { return XCTFail("expected progress") }
        XCTAssertEqual(p.levels.map(\.level), [1, 2, 3, 4])
    }

    func testPinyinDecodesAndRoundTrips() throws {
        let json = #"{"id":"a","english":"I like it.","chinese":"我喜欢。","pinyin":"Wǒ xǐhuan."}"#
        let item = try JSONDecoder().decode(PracticeItem.self, from: json.data(using: .utf8)!)
        XCTAssertEqual(item.pinyin, "Wǒ xǐhuan.")
        let again = try JSONDecoder().decode(PracticeItem.self, from: JSONEncoder().encode(item))
        XCTAssertEqual(again, item)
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
    func exportProgress() async throws -> Data { throw APIError.invalidResponse }
}

/// Gives items but can't save grades.
private struct GradeFailsAPI: PracticeAPI {
    let inner = MockPracticeAPI(latency: .zero)
    func next(extra: Bool) async throws -> NextResponse { try await inner.next(extra: extra) }
    func submitReview(itemId: String, grade: Grade) async throws -> ReviewResponse {
        throw APIError.server(status: 500, detail: "Database is locked.")
    }
    func fetchToday() async throws -> DailyStats { try await inner.fetchToday() }
    func fetchSettings() async throws -> StudySettings { try await inner.fetchSettings() }
    func saveSettings(_ s: StudySettings) async throws -> StudySettings { s }
    func exportProgress() async throws -> Data { Data("{}".utf8) }
}

private actor RecordingHandler: SubmissionHandler {
    private(set) var received: [PracticeItem] = []
    func handle(_ submission: Submission) async throws { received.append(submission.item) }
}

@MainActor
final class PracticeSessionTests: XCTestCase {
    private func session(_ api: PracticeAPI = MockPracticeAPI(latency: .zero, newPerDay: 2),
                         store: NotebookStore = InMemoryNotebookStore(),
                         handler: SubmissionHandler = NoOpSubmissionHandler(),
                         pageHeight: CGFloat = PageLayout.defaultPageSize.height) -> PracticeSession {
        let s = PracticeSession(api: api, notebook: Notebook(store: store), navigator: PageNavigator(),
                                submissionHandler: handler)
        s.pageSize = CGSize(width: PageLayout.defaultPageSize.width, height: pageHeight)
        s.generatesAfterGrading = false   // these tests step through by hand; see testGradingMovesOn
        return s
    }

    func testGradingMovesOnToTheNextQuestion() async {
        let s = session()
        s.generatesAfterGrading = true
        await s.generate(); await s.submit()
        await s.grade(.good)
        guard case .prompting = s.phase else { return XCTFail("expected the next question, got \(s.phase)") }
        XCTAssertEqual(s.notebook.pages[0].entries.map(\.number), [1, 2])
        XCTAssertEqual(s.notebook.pages[0].entries[0].grade, .good)

        await s.submit()
        await s.grade(.easy)   // last new word of the day (mock plan = 2): carries straight on with extra practice
        guard case .prompting(let extra) = s.phase else { return XCTFail("expected an extra question, got \(s.phase)") }
        XCTAssertFalse(extra.isNewWord)
        XCTAssertEqual(s.today?.finished, true)
        XCTAssertEqual(s.activeEntry?.number, 3)
    }

    func testFailedGradeDoesNotMoveOn() async {
        let s = session(GradeFailsAPI())
        s.generatesAfterGrading = true
        await s.generate(); await s.submit()
        await s.grade(.good)
        guard case .revealed = s.phase else { return XCTFail("expected to stay revealed, got \(s.phase)") }
        XCTAssertNotNil(s.gradeError)
        XCTAssertEqual(s.notebook.pages[0].entries.count, 1)
    }

    func testFullLoopAndNextQuestionGoesBelowTheAnswer() async {
        let handler = RecordingHandler()
        let s = session(handler: handler)
        await s.start()
        XCTAssertEqual(s.today?.total, 2)
        XCTAssertEqual(s.phase, .empty)

        await s.generate()
        guard case .prompting(let item) = s.phase else { return XCTFail("expected prompting, got \(s.phase)") }
        XCTAssertFalse(s.canGrade)
        XCTAssertEqual(s.activeEntry?.number, 1)
        XCTAssertEqual(s.activeEntry?.top, Double(PageLayout.questionTop))
        XCTAssertEqual(s.navigator.index, 0)

        await s.submit()
        XCTAssertEqual(s.phase, .revealed(item))
        XCTAssertTrue(s.canGrade)
        let received = await handler.received
        XCTAssertEqual(received, [item])
        let first = s.activeEntry!
        XCTAssertGreaterThan(first.answerTop!, first.top + Double(PageLayout.minWritingSpace))

        await s.grade(.good)
        XCTAssertEqual(s.phase, .graded(item, .good, nextReviewDays: 3.2))
        XCTAssertEqual(s.activeEntry?.grade, .good)
        XCTAssertEqual(s.today?.done, 1)
        XCTAssertTrue(s.generateIsPrimary)

        await s.generate()   // same page, below the red answer
        XCTAssertEqual(s.notebook.pages.count, 1)
        XCTAssertEqual(s.notebook.pages[0].entries.map(\.number), [1, 2])
        XCTAssertGreaterThan(s.activeEntry!.top, first.answerTop!)
        XCTAssertEqual(s.navigator.index, 0)
        XCTAssertNil(s.pendingSlot)
    }

    func testFullPageTurnsToANewPage() async {
        let s = session(pageHeight: 520)   // room for one question only
        await s.generate(); await s.submit(); await s.grade(.good)
        await s.generate()
        XCTAssertEqual(s.notebook.pages.map(\.entries.count), [1, 1])
        XCTAssertEqual(s.activeEntry?.number, 2)
        XCTAssertEqual(s.activeEntry?.top, Double(PageLayout.questionTop))
        XCTAssertEqual(s.navigator.index, 1)
    }

    func testNewStudyDayStartsANewPage() {
        let yesterday = Date().addingTimeInterval(-26 * 3600)
        let entry = NotebookEntry(number: 7, item: PracticeItem(english: "a", chinese: "一", targetWords: []),
                                  createdAt: yesterday, top: Double(PageLayout.questionTop))
        let notebook = Notebook(store: InMemoryNotebookStore(pages: [NotebookPage(createdAt: yesterday, entries: [entry])]))
        XCTAssertEqual(notebook.nextSlot(pageSize: PageLayout.defaultPageSize), .newPage)
        notebook.add(PracticeItem(english: "b", chinese: "二", targetWords: []), at: .newPage)
        XCTAssertEqual(notebook.activeEntry?.number, 8, "numbering continues across days")
        guard case .below = notebook.nextSlot(pageSize: PageLayout.defaultPageSize) else {
            return XCTFail("same day, room left: should stack")
        }
    }

    func testAnswerGoesBelowThisQuestionsWritingOnly() async {
        let s = session()
        await s.generate(); await s.submit(); await s.grade(.good)
        await s.generate()
        let page = s.notebook.pages[0].id
        let second = s.activeEntry!
        // A stroke under the second question; the first question's area is above it.
        let y = CGFloat(second.top) + 150
        let stroke = PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: [
            PKStrokePoint(location: CGPoint(x: 100, y: y), timeOffset: 0, size: CGSize(width: 5, height: 5),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
            PKStrokePoint(location: CGPoint(x: 300, y: y + 20), timeOffset: 0.1, size: CGSize(width: 5, height: 5),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
        ], creationDate: Date()))
        s.notebook.setDrawing(PKDrawing(strokes: [stroke]), for: page)
        await s.submit()
        XCTAssertGreaterThan(s.activeEntry!.answerTop!, Double(y + 20))
    }

    func testOldPagesKeepTheirAnswerAndGradeAndCannotBeResubmitted() async {
        let s = session(pageHeight: 520)
        await s.generate(); await s.submit(); await s.grade(.hard)
        await s.generate()
        s.turnPage(.back)
        XCTAssertEqual(s.navigator.index, 0)
        XCTAssertFalse(s.isViewingActivePage)
        XCTAssertFalse(s.canSubmit, "Submit acts on the newest question only")
        XCTAssertTrue(s.notebook.pages[0].entries[0].revealed)
        XCTAssertEqual(s.notebook.pages[0].entries[0].grade, .hard)

        s.turnPage(.forward); s.turnPage(.forward)
        XCTAssertEqual(s.navigator.index, 2, "the blank page after the last one")
        s.turnPage(.forward)
        XCTAssertEqual(s.navigator.index, 2, "can't go past the blank page")
    }

    func testNotebookSurvivesRelaunch() async {
        let store = InMemoryNotebookStore()
        let first = session(store: store)
        await first.generate(); await first.submit(); await first.grade(.good)
        await first.generate(); await first.submit()   // revealed, not graded yet

        let relaunched = session(store: store)
        XCTAssertEqual(relaunched.notebook.pages.first?.entries.map(\.number), [1, 2])
        XCTAssertEqual(relaunched.navigator.index, 0, "opens at the last page")
        guard case .revealed = relaunched.phase else { return XCTFail("expected revealed, got \(relaunched.phase)") }
        XCTAssertTrue(relaunched.canGrade)
    }

    func testAfterThePlanExtraPracticeFollowsWithNoStop() async {
        let s = session()
        for _ in 0..<2 {
            await s.generate(); await s.submit(); await s.grade(.easy)
        }
        for number in 3...4 {   // the plan is finished: every Generate is another extra question
            await s.generate()
            guard case .prompting(let extra) = s.phase else { return XCTFail("expected extra item, got \(s.phase)") }
            XCTAssertFalse(extra.isNewWord)
            XCTAssertEqual(s.activeEntry?.number, number)
            await s.submit(); await s.grade(.good)
        }
        XCTAssertEqual(s.today?.finished, true)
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
        XCTAssertTrue(s.notebook.pages.isEmpty)
    }
}

final class NotebookStoreTests: XCTestCase {
    func testFileStoreRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileNotebookStore(directory: dir)
        XCTAssertEqual(try store.loadPages(), [])

        var entry = NotebookEntry(number: 1, item: PracticeItem(english: "Hello.", chinese: "你好。", targetWords: ["你好"],
                                                                meta: ["generator": .string("llm")]),
                                  createdAt: Date(timeIntervalSince1970: 1_800_000_000), top: 28)   // whole seconds: ISO 8601 in the file
        entry.revealed = true
        entry.answerTop = 212
        entry.grade = .good
        let page = NotebookPage(createdAt: Date(timeIntervalSince1970: 1_800_000_000), entries: [entry])
        try store.savePages([page])
        try store.saveDrawing(Data([1, 2, 3]), for: page.id)

        let reopened = FileNotebookStore(directory: dir)
        let loaded = try reopened.loadPages()
        XCTAssertEqual(loaded.map(\.id), [page.id])
        XCTAssertEqual(loaded.first?.entries, [entry])
        XCTAssertEqual(try reopened.loadDrawing(for: page.id), Data([1, 2, 3]))
        XCTAssertNil(try reopened.loadDrawing(for: UUID()))
    }

    func testUnreadableFileIsSetAsideNotOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = FileNotebookStore(directory: dir)
        try Data("[{\"old\":true}]".utf8).write(to: dir.appendingPathComponent("notebook.json"))
        XCTAssertThrowsError(try store.loadPages())
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("notebook-unreadable-") })
        XCTAssertEqual(try store.loadPages(), [])
    }
}

final class PageLayoutTests: XCTestCase {
    private let item = PracticeItem(english: "I am a student.", chinese: "我是学生。", targetWords: [])

    func testAnswerGoesBelowWritingAndQuestion() {
        let entry = NotebookEntry(number: 1, item: item, top: 28)
        let width = PageLayout.defaultPageSize.width
        let bare = PageLayout.answerTop(for: entry, writingBottom: nil, pageWidth: width)
        XCTAssertGreaterThan(bare, 28 + PageLayout.minWritingSpace)
        XCTAssertEqual(PageLayout.answerTop(for: entry, writingBottom: 600, pageWidth: width), 600 + PageLayout.answerGap)
        XCTAssertGreaterThan(PageLayout.nextEntryTop(after: entry, writingBottom: 600, pageWidth: width),
                             600 + PageLayout.answerGap + 40)
    }

    func testLongQuestionsAreTaller() {
        let long = PracticeItem(english: String(repeating: "This is a rather long sentence. ", count: 4),
                                chinese: "", targetWords: [])
        XCTAssertGreaterThan(PageLayout.questionHeight(long, pageWidth: 834),
                             PageLayout.questionHeight(item, pageWidth: 834))
    }

    func testPinyinMakesTheAnswerTaller() {
        let withPinyin = PracticeItem(english: "I am a student.", chinese: "我是学生。", pinyin: "Wǒ shì xuésheng.",
                                      targetWords: [])
        XCTAssertGreaterThan(PageLayout.answerHeight(withPinyin, pageWidth: 834),
                             PageLayout.answerHeight(item, pageWidth: 834) + PageLayout.pinyinFontSize)
    }

    func testAnswerStaysOnPage() {
        XCTAssertLessThan(PageLayout.clampedAnswerTop(2000, pageHeight: 900), 900)
    }
}

/// Answers /export once, then acts like the Mac went offline.
private actor FlakyExportAPI: PracticeAPI {
    private var calls = 0
    func next(extra: Bool) async throws -> NextResponse { throw APIError.invalidResponse }
    func submitReview(itemId: String, grade: Grade) async throws -> ReviewResponse { throw APIError.invalidResponse }
    func fetchToday() async throws -> DailyStats { throw APIError.invalidResponse }
    func fetchSettings() async throws -> StudySettings { throw APIError.invalidResponse }
    func saveSettings(_ s: StudySettings) async throws -> StudySettings { s }
    func exportProgress() async throws -> Data {
        calls += 1
        if calls == 1 { return Data(#"{"format":"hanzi-practice-progress","cards":[{"word":"我"}]}"#.utf8) }
        throw APIError.server(status: 503, detail: "Mac is off")
    }
}

@MainActor
final class DataBackupTests: XCTestCase {
    private func tempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func decode(_ data: Data) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    func testBackupHasNotebookHandwritingAndProgress() async throws {
        let notebook = Notebook(store: InMemoryNotebookStore())
        let entry = notebook.add(PracticeItem(english: "I am a student.", chinese: "我是学生。", targetWords: ["我"]),
                                 at: .newPage)
        let page = notebook.pages[0].id
        let point = PKStrokePoint(location: CGPoint(x: 100, y: 200), timeOffset: 0, size: CGSize(width: 5, height: 5),
                                  opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        notebook.setDrawing(PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .blue),
                                                         path: PKStrokePath(controlPoints: [point, point], creationDate: Date()))]),
                            for: page)
        let api = MockPracticeAPI(latency: .zero)
        let backup = DataBackup(api: api, notebook: notebook, directory: tempDir())

        let json = try decode(try await backup.makeBackup())
        XCTAssertEqual(json["format"] as? String, "hanzi-practice-backup")
        XCTAssertEqual(json["progressSource"] as? String, "server")
        XCTAssertEqual((json["progress"] as? [String: Any])?["format"] as? String, "hanzi-practice-progress")
        let nb = json["notebook"] as! [String: Any]
        let pages = nb["pages"] as! [[String: Any]]
        let entries = pages[0]["entries"] as! [[String: Any]]
        XCTAssertEqual(entries[0]["number"] as? Int, entry.number)
        let drawing = (nb["drawings"] as! [String: String])[page.uuidString]!
        XCTAssertEqual(try PKDrawing(data: Data(base64Encoded: drawing)!).strokes.count, 1)
        XCTAssertNotNil(backup.progressSavedAt, "exporting also refreshes the copy on the iPad")
    }

    func testMacOfflineUsesTheCopyOnTheIPad() async throws {
        let dir = tempDir()
        let backup = DataBackup(api: FlakyExportAPI(), notebook: Notebook(store: InMemoryNotebookStore()), directory: dir)
        await backup.refreshProgressCopy()                    // Mac answers: copy saved
        XCTAssertNotNil(backup.savedProgress)
        let json = try decode(try await backup.makeBackup())  // Mac is off now
        XCTAssertEqual(json["progressSource"] as? String, "copy on iPad")
        XCTAssertEqual(((json["progress"] as? [String: Any])?["cards"] as? [[String: Any]])?.first?["word"] as? String, "我")
        XCTAssertEqual(backup.progressError, "Mac is off")
        XCTAssertNotNil(DataBackup(api: FlakyExportAPI(), notebook: Notebook(store: InMemoryNotebookStore()),
                                   directory: dir).progressSavedAt, "the copy's date survives relaunch")
    }

    func testBackupFileName() async throws {
        let backup = DataBackup(api: MockPracticeAPI(latency: .zero), notebook: Notebook(store: InMemoryNotebookStore()),
                                directory: tempDir())
        let url = try await backup.writeBackupFile()
        XCTAssertTrue(url.lastPathComponent.hasPrefix("HanziPractice-backup-"))
        XCTAssertEqual(url.pathExtension, "json")
        XCTAssertNoThrow(try decode(try Data(contentsOf: url)))
    }

    func testGradingUpdatesTheProgressCopy() async throws {
        let notebook = Notebook(store: InMemoryNotebookStore())
        let api = MockPracticeAPI(latency: .zero)
        let session = PracticeSession(api: api, notebook: notebook, navigator: PageNavigator(),
                                      submissionHandler: NoOpSubmissionHandler())
        let backup = DataBackup(api: api, notebook: notebook, directory: tempDir())
        session.generatesAfterGrading = false
        let saved = expectation(description: "progress copy saved after grading")
        session.onGraded = { await backup.refreshProgressCopy(); saved.fulfill() }
        await session.generate(); await session.submit(); await session.grade(.good)
        await fulfillment(of: [saved], timeout: 5)
        let copy = try decode(backup.savedProgress!)
        XCTAssertEqual((copy["cards"] as? [[String: Any]])?.count, 1)
    }
}

@MainActor
final class ServerAddressTests: XCTestCase {
    override func tearDown() {
        AppConfig.setBaseURL(nil)
        super.tearDown()
    }

    func testNormalizeAddsSchemeAndPort() {
        XCTAssertEqual(ServerAddressEditor.normalize("my-mac.local")?.absoluteString, "http://my-mac.local:8000")
        XCTAssertEqual(ServerAddressEditor.normalize(" 192.168.4.24 ")?.absoluteString, "http://192.168.4.24:8000")
        XCTAssertEqual(ServerAddressEditor.normalize("http://10.0.0.5:9000/docs")?.absoluteString, "http://10.0.0.5:9000")
        XCTAssertNil(ServerAddressEditor.normalize(""))
        XCTAssertNil(ServerAddressEditor.normalize("my mac"))
    }

    func testSaveAppliesImmediatelyAndChecks() async {
        let editor = ServerAddressEditor(api: MockPracticeAPI(latency: .zero))
        editor.text = "other-mac.local"
        await editor.saveAndCheck()
        XCTAssertEqual(AppConfig.baseURL.absoluteString, "http://other-mac.local:8000")
        XCTAssertEqual(editor.status, .connected)
        XCTAssertFalse(editor.isDefault)
        let client = APIClient(baseURL: { AppConfig.baseURL })
        XCTAssertEqual(client.baseURL.host, "other-mac.local", "the client reads the address per request")

        await editor.resetToDefault()
        XCTAssertEqual(AppConfig.baseURL, AppConfig.defaultBaseURL)
        XCTAssertTrue(editor.isDefault)
    }

    func testUnreachableServerShowsWhy() async {
        let editor = ServerAddressEditor(api: FailingAPI())
        await editor.saveAndCheck()
        guard case .failed = editor.status else { return XCTFail("expected failure, got \(editor.status)") }
    }
}
