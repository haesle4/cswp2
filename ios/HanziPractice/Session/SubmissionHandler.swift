import Foundation
import PencilKit

/// One handwritten attempt at a practice item.
struct Submission {
    let item: PracticeItem
    /// The strokes the user wrote. Can be rendered to an image with `drawing.image(from:scale:)`.
    let drawing: PKDrawing
    let submittedAt: Date
}

/// What happens to an attempt when the user taps Submit.
/// Swap point: e.g. upload the drawing to the backend, run handwriting recognition,
/// record grades for FSRS. Wire the new handler in AppContainer.
protocol SubmissionHandler: Sendable {
    func handle(_ submission: Submission) async throws
}

/// v1: submit only reveals the answer locally.
struct NoOpSubmissionHandler: SubmissionHandler {
    func handle(_ submission: Submission) async throws {}
}
