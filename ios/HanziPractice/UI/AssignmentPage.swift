import SwiftUI

/// The page reads like an assignment: a numbered question printed in black at the top,
/// the learner's blue handwriting below it, and the answer in red under the writing.
/// This overlay never takes touches, so the Pencil always reaches the canvas underneath.
struct AssignmentPage: View {
    let session: PracticeSession
    let canvas: CanvasController

    /// Where the red answer goes: frozen when the answer is revealed, so writing more doesn't move it.
    @State private var answerTop: CGFloat?

    static let margin: CGFloat = 48
    static let questionTop: CGFloat = 28
    static let minAnswerTop: CGFloat = 170   // leaves room for the question and some writing
    static let answerGap: CGFloat = 28
    static let answerRed = Color(red: 0.84, green: 0.10, blue: 0.12)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                question
                    .padding(.top, Self.questionTop)
                    .padding(.horizontal, Self.margin)

                if let item = revealedItem {
                    Text(item.chinese)
                        .font(.system(size: 40))
                        .foregroundStyle(Self.answerRed)
                        .accessibilityIdentifier("prompt.chinese")
                        .padding(.horizontal, Self.margin)
                        .offset(y: clampedAnswerTop(pageHeight: geo.size.height))
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: session.phase)
        .onChange(of: isRevealed) { _, revealed in
            answerTop = revealed ? anchorBelowWriting() : nil
        }
    }

    // MARK: Question line

    @ViewBuilder private var question: some View {
        switch session.phase {
        case .empty:
            note("Tap Generate to start today's practice.")
        case .loading:
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                number(session.questionNumber + 1)
                ProgressView()
            }
        case .prompting(let item), .revealed(let item), .grading(let item, _), .graded(let item, _, _):
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    number(session.questionNumber)
                    Text(item.isWordOnly ? "Write the word: \(item.english)" : item.english)
                        .font(.system(size: 26))
                        .foregroundStyle(.black)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("prompt.english")
                }
                Text(caption(item))
                    .font(.caption)
                    .foregroundStyle(.gray)
                    .padding(.leading, 44)
            }
        case .doneForToday(let stats):
            VStack(alignment: .leading, spacing: 6) {
                Text("All done for today")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.black)
                    .accessibilityIdentifier("prompt.done")
                note("You practiced \(stats.done) words. Tap Generate for extra practice with the words you're most likely to forget.")
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .accessibilityIdentifier("prompt.error")
        }
    }

    private func number(_ n: Int) -> some View {
        Text("\(n))")
            .font(.system(size: 26, weight: .semibold).monospacedDigit())
            .foregroundStyle(.black)
            .frame(minWidth: 32, alignment: .leading)
            .accessibilityIdentifier("prompt.number")
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 20)).foregroundStyle(.gray)
    }

    private func caption(_ item: PracticeItem) -> String {
        let kind = item.isNewWord ? "New word" : "Review"
        return item.targets.first.map { "\(kind) · HSK \($0.level)" } ?? kind
    }

    // MARK: Answer placement

    private var revealedItem: PracticeItem? {
        switch session.phase {
        case .revealed(let item), .grading(let item, _), .graded(let item, _, _): return item
        default: return nil
        }
    }

    private var isRevealed: Bool { revealedItem != nil }

    private func anchorBelowWriting() -> CGFloat {
        let bottomOfWriting = canvas.contentBounds?.maxY ?? 0
        return max(Self.minAnswerTop, bottomOfWriting + Self.answerGap)
    }

    private func clampedAnswerTop(pageHeight: CGFloat) -> CGFloat {
        min(answerTop ?? anchorBelowWriting(), max(Self.minAnswerTop, pageHeight - 70))
    }
}
