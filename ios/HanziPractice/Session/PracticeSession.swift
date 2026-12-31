import Foundation
import Observation

/// The practice loop: generate → write → submit → reveal → grade.
/// UI reads `phase` / `today` and calls the methods. It holds no logic itself.
@MainActor
@Observable
final class PracticeSession {
    enum Phase: Equatable {
        case empty                                         // nothing generated yet
        case loading
        case prompting(PracticeItem)                       // English shown; user is writing
        case revealed(PracticeItem)                        // Chinese shown; waiting for a grade
        case grading(PracticeItem, Grade)
        case graded(PracticeItem, Grade, ReviewResponse)   // next review time shown
        case doneForToday(DailyStats)
        case failed(String)
    }

    private(set) var phase: Phase = .empty
    /// Today's plan progress; refreshed from every server response.
    private(set) var today: DailyStats?
    /// Shown under the grade buttons if saving a grade fails (the answer stays visible).
    private(set) var gradeError: String?
    /// "1)", "2)", ... like questions on an assignment. Counts items shown since launch.
    private(set) var questionNumber = 0

    @ObservationIgnored private let api: PracticeAPI
    @ObservationIgnored private let canvas: CanvasController
    @ObservationIgnored private let submissionHandler: SubmissionHandler

    init(api: PracticeAPI, canvas: CanvasController, submissionHandler: SubmissionHandler) {
        self.api = api
        self.canvas = canvas
        self.submissionHandler = submissionHandler
    }

    var currentItem: PracticeItem? {
        switch phase {
        case .prompting(let item), .revealed(let item), .grading(let item, _), .graded(let item, _, _): return item
        default: return nil
        }
    }

    var canGenerate: Bool {
        switch phase {
        case .loading, .grading: return false
        default: return true
        }
    }

    var canSubmit: Bool {
        if case .prompting = phase { return true }
        return false
    }

    var canGrade: Bool {
        if case .revealed = phase { return true }
        return false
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

    /// Clears the page and fetches the next item. After "All done", this asks for extra practice.
    func generate() async {
        guard canGenerate else { return }
        let extra: Bool
        if case .doneForToday = phase { extra = true } else { extra = false }
        canvas.newPage()
        gradeError = nil
        phase = .loading
        do {
            let response = try await api.next(extra: extra)
            today = response.today
            if let item = response.item {
                questionNumber += 1
                phase = .prompting(item)
            } else {
                phase = .doneForToday(response.today)
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Hands the attempt to the SubmissionHandler, then reveals the answer.
    func submit() async {
        guard case .prompting(let item) = phase else { return }
        let submission = Submission(item: item, drawing: canvas.drawing, submittedAt: Date())
        do {
            try await submissionHandler.handle(submission)
        } catch {
            print("Submission handler failed: \(error)")   // never block the reveal
        }
        phase = .revealed(item)
    }

    /// Sends the FSRS grade for the revealed item.
    func grade(_ grade: Grade) async {
        guard case .revealed(let item) = phase else { return }
        gradeError = nil
        phase = .grading(item, grade)
        do {
            let response = try await api.submitReview(itemId: item.id, grade: grade)
            today = response.today
            phase = .graded(item, grade, response)
        } catch {
            gradeError = error.localizedDescription
            phase = .revealed(item)
        }
    }
}
