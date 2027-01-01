import Foundation
import Observation

/// The practice loop: generate → write → submit → reveal → grade. Each item is a question in the notebook,
/// stacked below the previous answer. The notebook is the record: the loop's state is read from its last
/// question, so it survives relaunch.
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
    /// Where the next question is going while it loads (and where "All done" or an error shows).
    private(set) var pendingSlot: Notebook.Slot?
    /// The page's size on screen, reported by the page view; decides when a page is full.
    @ObservationIgnored var pageSize = PageLayout.defaultPageSize
    /// Runs in the background after each saved grade (AppContainer uses it to update the progress copy).
    @ObservationIgnored var onGraded: (() async -> Void)?
    /// After a grade is saved, fetch the next question straight away (below the answer).
    @ObservationIgnored var generatesAfterGrading = true

    @ObservationIgnored private let api: PracticeAPI
    @ObservationIgnored private let submissionHandler: SubmissionHandler

    init(api: PracticeAPI, notebook: Notebook, navigator: PageNavigator, submissionHandler: SubmissionHandler) {
        self.api = api
        self.notebook = notebook
        self.navigator = navigator
        self.submissionHandler = submissionHandler
        navigator.show(notebook.pages.count - 1)   // open at the last page
    }

    /// The question being worked on: always the last one.
    var activeEntry: NotebookEntry? { notebook.activeEntry }

    /// Pages plus the blank page after them.
    var sheetCount: Int { notebook.pages.count + 1 }

    /// The page with the newest question is on screen.
    var isViewingActivePage: Bool {
        activeEntry != nil && navigator.index == notebook.pages.count - 1
    }

    var phase: Phase {
        switch activity {
        case .loading: return .loading
        case .doneForToday(let stats): return .doneForToday(stats)
        case .failed(let message): return .failed(message)
        case .grading(let grade):
            guard let entry = activeEntry else { return .empty }
            return .grading(entry.item, grade)
        case .idle:
            guard let entry = activeEntry else { return .empty }
            if let grade = entry.grade { return .graded(entry.item, grade, nextReviewDays: entry.nextReviewDays) }
            return entry.revealed ? .revealed(entry.item) : .prompting(entry.item)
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

    /// Fetches the next item and writes it below the last answer, or at the top of a new page
    /// when this one is full or a new study day has begun. Today's plan comes first; once it's finished the
    /// backend carries on with extra practice (the words most likely to be forgotten), with no stop in between.
    func generate() async {
        guard canGenerate else { return }
        gradeError = nil
        let slot = notebook.nextSlot(pageSize: pageSize)
        pendingSlot = slot
        activity = .loading
        navigator.show(slot == .newPage ? notebook.pages.count : notebook.pages.count - 1)
        do {
            let response = try await api.next(extra: true)
            today = response.today
            if let item = response.item {
                notebook.add(item, at: slot)
                pendingSlot = nil
                activity = .idle
            } else {
                activity = .doneForToday(response.today)   // nothing at all to practice (no words left or started)
            }
        } catch {
            activity = .failed(error.localizedDescription)
        }
    }

    /// Hands the attempt to the SubmissionHandler, then reveals the answer below this question's writing.
    func submit() async {
        guard canSubmit, let entry = activeEntry, let page = notebook.pages.last else { return }
        let submission = Submission(item: entry.item, drawing: notebook.drawing(for: page.id), submittedAt: Date())
        do {
            try await submissionHandler.handle(submission)
        } catch {
            print("Submission handler failed: \(error)")   // never block the reveal
        }
        let answerTop = PageLayout.answerTop(for: entry,
                                             writingBottom: notebook.writingBottom(on: page.id, below: entry.top),
                                             pageWidth: pageSize.width)
        notebook.updateEntry(entry.id) {
            $0.revealed = true
            $0.answerTop = answerTop
        }
    }

    /// Sends the FSRS grade for the revealed item, writes it on the page, then moves on to the next question.
    func grade(_ grade: Grade) async {
        guard canGrade, let entry = activeEntry else { return }
        gradeError = nil
        activity = .grading(grade)
        do {
            let response = try await api.submitReview(itemId: entry.item.id, grade: grade)
            today = response.today
            notebook.updateEntry(entry.id) {
                $0.grade = grade
                $0.nextReviewDays = response.cards.first?.intervalDays
            }
            if let onGraded { Task { await onGraded() } }
        } catch {
            gradeError = error.localizedDescription
            activity = .idle
            return                                  // stay on the grade buttons so it can be retried
        }
        activity = .idle
        if generatesAfterGrading { await generate() }
    }
}
