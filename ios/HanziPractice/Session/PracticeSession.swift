import Foundation
import Observation

/// The practice loop: generate → write → submit → reveal.
/// UI reads `phase` and calls `generate()` / `submit()`. It holds no logic itself.
@MainActor
@Observable
final class PracticeSession {
    enum Phase: Equatable {
        case empty                      // nothing generated yet
        case loading
        case prompting(PracticeItem)    // English shown; user is writing
        case revealed(PracticeItem)     // Chinese answer shown
        case failed(String)
    }

    private(set) var phase: Phase = .empty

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
        case .prompting(let item), .revealed(let item): return item
        default: return nil
        }
    }

    var canGenerate: Bool { phase != .loading }
    var canSubmit: Bool {
        if case .prompting = phase { return true }
        return false
    }

    /// Clears the page and fetches a new sentence.
    func generate() async {
        guard canGenerate else { return }
        canvas.newPage()
        phase = .loading
        do {
            phase = .prompting(try await api.nextSentence())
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
            // v1: never block the reveal on a submission problem.
            print("Submission handler failed: \(error)")
        }
        phase = .revealed(item)
    }
}
