import Foundation
import UIKit

/// One question on a page: the numbered prompt, the writing area under it, the red answer, the grade.
struct NotebookEntry: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    /// "1)", "2)", ... continues across the whole notebook.
    let number: Int
    let item: PracticeItem
    let createdAt: Date
    /// Where the question line starts on the page.
    let top: Double
    /// The red answer is showing.
    var revealed = false
    /// Where the red answer sits, frozen at the reveal so later writing doesn't move it.
    var answerTop: Double?
    var grade: Grade?
    /// Days until the target word's next review, from the server's reply to the grade.
    var nextReviewDays: Double?

    init(id: UUID = UUID(), number: Int, item: PracticeItem, createdAt: Date = Date(), top: Double) {
        self.id = id
        self.number = number
        self.item = item
        self.createdAt = createdAt
        self.top = top
    }
}

/// One page of the notebook: questions stacked top to bottom, and one drawing for all the handwriting
/// (stored separately, see NotebookStore, keyed by `id`).
struct NotebookPage: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    var entries: [NotebookEntry]

    init(id: UUID = UUID(), createdAt: Date = Date(), entries: [NotebookEntry] = []) {
        self.id = id
        self.createdAt = createdAt
        self.entries = entries
    }
}

/// Page geometry, shared by the notebook (where the next question goes), the session (where the answer goes)
/// and the page view (drawing it). Text sizes are measured with the same fonts the page uses.
enum PageLayout {
    static let margin: CGFloat = 48
    static let questionTop: CGFloat = 28
    static let numberColumn: CGFloat = 44          // "12)" plus the gap before the question text
    static let captionHeight: CGFloat = 22         // gray "New word · HSK 1" line under the question
    static let minWritingSpace: CGFloat = 100      // the answer never goes closer than this under a question
    static let answerGap: CGFloat = 28             // between the last stroke and the answer
    static let entryGap: CGFloat = 36              // between an answer and the next question
    static let bottomInset: CGFloat = 24

    static let questionFontSize: CGFloat = 26
    static let answerFontSize: CGFloat = 40
    static let pinyinFontSize: CGFloat = 20
    static let pinyinGap: CGFloat = 4               // between the red answer and its pinyin
    static let creditFontSize: CGFloat = 14         // "Sentence from Tatoeba" under a real sentence
    static let creditGap: CGFloat = 2
    static var creditHeight: CGFloat { creditGap + UIFont.systemFont(ofSize: creditFontSize).lineHeight }

    /// Used until the page view reports its real size (portrait 11" iPad).
    static let defaultPageSize = CGSize(width: 834, height: 1060)

    /// Room the next question needs to start on this page: a two-line question, writing space, an answer.
    static var newEntryReserve: CGFloat {
        2 * UIFont.systemFont(ofSize: questionFontSize).lineHeight + captionHeight
            + minWritingSpace + answerGap + UIFont.systemFont(ofSize: answerFontSize).lineHeight
            + pinyinGap + UIFont.systemFont(ofSize: pinyinFontSize).lineHeight + creditHeight
    }

    static func questionText(_ item: PracticeItem) -> String {
        item.isWordOnly ? "Write the word: \(item.english)" : item.english
    }

    /// Height of the question line(s) plus the caption.
    static func questionHeight(_ item: PracticeItem, pageWidth: CGFloat) -> CGFloat {
        textHeight(questionText(item), fontSize: questionFontSize,
                   width: pageWidth - 2 * margin - numberColumn) + captionHeight
    }

    /// The red answer plus its pinyin line(s) and, for a Tatoeba sentence, the credit line.
    static func answerHeight(_ item: PracticeItem, pageWidth: CGFloat) -> CGFloat {
        let width = pageWidth - 2 * margin
        let pinyin = item.pinyin.isEmpty ? 0 : pinyinGap + textHeight(item.pinyin, fontSize: pinyinFontSize, width: width)
        let credit = item.tatoebaURL == nil ? 0 : creditHeight
        return textHeight(item.chinese, fontSize: answerFontSize, width: width) + pinyin + credit
    }

    /// Just below the learner's writing for this question, and at least `minWritingSpace` under the question.
    static func answerTop(for entry: NotebookEntry, writingBottom: CGFloat?, pageWidth: CGFloat) -> CGFloat {
        let underQuestion = entry.top + questionHeight(entry.item, pageWidth: pageWidth) + minWritingSpace
        return max(underQuestion, (writingBottom ?? 0) + answerGap)
    }

    /// Where a question after `entry` would start. An unanswered question keeps room for its answer.
    static func nextEntryTop(after entry: NotebookEntry, writingBottom: CGFloat?, pageWidth: CGFloat) -> CGFloat {
        let answer = entry.answerTop ?? answerTop(for: entry, writingBottom: writingBottom, pageWidth: pageWidth)
        return answer + answerHeight(entry.item, pageWidth: pageWidth) + entryGap
    }

    /// Keeps the answer on the page even if the writing reached the bottom.
    static func clampedAnswerTop(_ top: CGFloat, pageHeight: CGFloat) -> CGFloat {
        min(top, max(questionTop, pageHeight - bottomInset - UIFont.systemFont(ofSize: answerFontSize).lineHeight
                     - pinyinGap - UIFont.systemFont(ofSize: pinyinFontSize).lineHeight - creditHeight))
    }

    private static func textHeight(_ text: String, fontSize: CGFloat, width: CGFloat) -> CGFloat {
        let box = (text as NSString).boundingRect(
            with: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: UIFont.systemFont(ofSize: fontSize)], context: nil)
        return ceil(box.height)
    }
}
