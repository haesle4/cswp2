import CoreGraphics
import Foundation

/// One page of the notebook: a numbered question, the learner's writing, and what happened to it.
/// The handwriting itself is stored separately (see NotebookStore), keyed by `id`.
struct NotebookPage: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    /// "1)", "2)", ... continues across the whole notebook.
    let number: Int
    let item: PracticeItem
    let createdAt: Date
    /// The red answer is showing.
    var revealed = false
    /// Where the red answer sits, frozen at the reveal so later writing doesn't move it.
    var answerTop: Double?
    var grade: Grade?
    /// Days until the target word's next review, from the server's reply to the grade.
    var nextReviewDays: Double?

    init(id: UUID = UUID(), number: Int, item: PracticeItem, createdAt: Date = Date()) {
        self.id = id
        self.number = number
        self.item = item
        self.createdAt = createdAt
    }
}

/// Page geometry shared by the session (placing the answer) and the page view (drawing it).
enum PageLayout {
    static let margin: CGFloat = 48
    static let questionTop: CGFloat = 28
    static let minAnswerTop: CGFloat = 170   // leaves room for the question and some writing
    static let answerGap: CGFloat = 28
    static let answerBottomInset: CGFloat = 70

    /// Just below the learner's writing (or below the question if the page is blank).
    static func answerTop(below writing: CGRect?) -> CGFloat {
        max(minAnswerTop, (writing?.maxY ?? 0) + answerGap)
    }

    /// Keeps the answer on the page even if the writing reached the bottom.
    static func clampedAnswerTop(_ top: CGFloat, pageHeight: CGFloat) -> CGFloat {
        min(top, max(minAnswerTop, pageHeight - answerBottomInset))
    }
}
