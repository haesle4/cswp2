import Foundation
import Observation

/// The practice loop: generate → write → submit → reveal → grade, one notebook page per item.
/// The notebook is the record: the loop's state is read from its last page, so it survives relaunch.
/// UI reads `phase` / `today` and calls the methods. It holds no logic itself.
@MainActor
@Observable
final class PracticeSession {
    enum Phase: Equatable {
        case empty                                             // notebook has no pages yet
        case loading
        case prompting(PracticeItem)                           // English shown; user is writing
        case revealed(PracticeItem)                            // Chinese shown; waiting for a grade
        case grading(PracticeItem, Grade)
        case graded(PracticeItem, Grade, nextReviewDays: Double?)
        case doneForToday(DailyStats)
        case failed(String)
    }

    /// What's happening right now, beyond what the last page records.
    enum Activity: Equatable {
        case idle
        case loading
        case grading(Grade)
        case doneForToday(DailyStats)
        case failed(String)
    }

    let notebook: Notebook
    let navigator: PageNavigator
    private(set) var activity: Activity = .idle
    /// Today's plan progress; refreshed from every server response.
    private(set) var today: DailyStats?
    /// Shown next to the grade buttons if saving a grade fails (the answer stays visible).
    private(set) var gradeError: String?

    @ObservationIgnored private let api: PracticeAPI
    @ObservationIgnored private let submissionHandler: SubmissionHandler

    init(api: PracticeAPI, notebook: Notebook, navigator: PageNavigator, submissionHandler: SubmissionHandler) {
        self.api = api
        self.notebook = notebook
        self.navigator = navigator
        self.submissionHandler = submissionHandler
        navigator.show(notebook.pages.count - 1)   // open at the last page
    }

    /// The page being worked on: always the last one.
    var activePage: NotebookPage? { notebook.pages.last }

    /// Pages plus the blank page after them.
    var sheetCount: Int { notebook.pages.count + 1 }

    var isViewingActivePage: Bool {
        activePage != nil && navigator.index == notebook.pages.count - 1
    }

    var phase: Phase {
        switch activity {
        case .loading: return .loading
        case .doneForToday(let stats): return .doneForToday(stats)
        case .failed(let message): return .failed(message)
        case .grading(let grade):
            guard let page = activePage else { return .empty }
            return .grading(page.item, grade)
        case .idle:
            guard let page = activePage else { return .empty }
            if let grade = page.grade { return .graded(page.item, grade, nextReviewDays: page.nextReviewDays) }
            return page.revealed ? .revealed(page.item) : .prompting(page.item)
        }
    }

    var canGenerate: Bool {
        switch activity {
        case .loading, .grading: return false
        default: return true
        }
    }

    var canSubmit: Bool {
        guard isViewingActivePage, case .prompting = phase else { return false }
        return true
    }

    var canGrade: Bool {
        guard isViewingActivePage, case .revealed = phase else { return false }
        return true
    }

    /// Generate is the main action whenever there is nothing to submit or grade.
    var generateIsPrimary: Bool {
        switch phase {
        case .empty, .graded, .doneForToday, .failed: return true
        default: return false
        }
    }

    /// Loads today's progress at launch.
    func start() async {
        await refreshToday()
    }

    func refreshToday() async {
        if let stats = try? await api.fetchToday() { today = stats }
    }

    func turnPage(_ direction: PageTurn) {
        navigator.turn(direction, sheetCount: sheetCount)
    }

    /// Turns to the blank page at the end and fetches the next item onto it.
    /// After "All done", this asks for extra practice.
    func generate() async {
        guard canGenerate else { return }
        let extra: Bool
        if case .doneForToday = activity { extra = true } else { extra = false }
        gradeError = nil
        activity = .loading
        navigator.show(notebook.pages.count)
        do {
            let response = try await api.next(extra: extra)
            today = response.today
            if let item = response.item {
                notebook.addPage(for: item)   // the blank page becomes this item's page
                activity = .idle
            } else {
                activity = .doneForToday(response.today)
            }
        } catch {
            activity = .failed(error.localizedDescription)
        }
    }

    /// Hands the attempt to the SubmissionHandler, then reveals the answer below the writing.
    func submit() async {
        guard canSubmit, let page = activePage else { return }
        let drawing = notebook.drawing(for: page.id)
        let submission = Submission(item: page.item, drawing: drawing, submittedAt: Date())
        do {
            try await submissionHandler.handle(submission)
        } catch {
            print("Submission handler failed: \(error)")   // never block the reveal
        }
        let writing = drawing.strokes.isEmpty ? nil : drawing.bounds
        notebook.updatePage(page.id) {
            $0.revealed = true
            $0.answerTop = PageLayout.answerTop(below: writing)
        }
    }

    /// Sends the FSRS grade for the revealed item and writes it on the page.
    func grade(_ grade: Grade) async {
        guard canGrade, let page = activePage else { return }
        gradeError = nil
        activity = .grading(grade)
        do {
            let response = try await api.submitReview(itemId: page.item.id, grade: grade)
            today = response.today
            notebook.updatePage(page.id) {
                $0.grade = grade
                $0.nextReviewDays = response.cards.first?.intervalDays
            }
        } catch {
            gradeError = error.localizedDescription
        }
        activity = .idle
    }
}
