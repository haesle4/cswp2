import SwiftUI

/// A page reads like an assignment: a numbered question printed in black at the top,
/// the learner's blue handwriting below it, and the answer in red under the writing.
/// This overlay never takes touches, so the Pencil always reaches the canvas underneath.
struct AssignmentPage: View {
    let page: NotebookPage
    /// A grade being sent for this page right now.
    var pendingGrade: Grade?
    /// Pages beside the visible one are built for the page-turn animation but hidden from VoiceOver.
    var isCurrent = true

    static let answerRed = Color(red: 0.84, green: 0.10, blue: 0.12)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                question
                    .padding(.top, PageLayout.questionTop)
                    .padding(.horizontal, PageLayout.margin)

                if page.revealed {
                    Text(page.item.chinese)
                        .font(.system(size: 40))
                        .foregroundStyle(Self.answerRed)
                        .accessibilityIdentifier(id("prompt.chinese"))
                        .padding(.horizontal, PageLayout.margin)
                        .offset(y: PageLayout.clampedAnswerTop(page.answerTop ?? PageLayout.minAnswerTop,
                                                               pageHeight: geo.size.height))
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(!isCurrent)
        .animation(.easeOut(duration: 0.2), value: page.revealed)
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                QuestionNumber(n: page.number, identifier: id("prompt.number"))
                Text(page.item.isWordOnly ? "Write the word: \(page.item.english)" : page.item.english)
                    .font(.system(size: 26))
                    .foregroundStyle(.black)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(id("prompt.english"))
            }
            Text(caption)
                .font(.caption)
                .foregroundStyle(.gray)
                .padding(.leading, 44)
                .accessibilityIdentifier(id("page.caption"))
        }
    }

    /// Only the visible page answers to the usual ids (UI tests look elements up by them).
    private func id(_ name: String) -> String { isCurrent ? name : "neighbor.\(name)" }

    /// "New word · HSK 1 · Dec 30 · Good"
    private var caption: String {
        var parts = [page.item.isNewWord ? "New word" : "Review"]
        if let level = page.item.targets.first?.level { parts.append("HSK \(level)") }
        parts.append(page.createdAt.formatted(.dateTime.month(.abbreviated).day()))
        if let grade = page.grade ?? pendingGrade { parts.append(grade.title) }
        return parts.joined(separator: " · ")
    }
}

/// "1)", "2)", ... in the margin.
struct QuestionNumber: View {
    let n: Int
    var color: Color = .black
    var identifier = "prompt.number"

    var body: some View {
        Text("\(n))")
            .font(.system(size: 26, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .frame(minWidth: 32, alignment: .leading)
            .accessibilityIdentifier(identifier)
    }
}

/// The empty page after the last one: where the next question appears, or today's status.
struct BlankPage: View {
    let session: PracticeSession
    var isCurrent = true
    @State private var swipe = PageSwipe()

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            SwipeSurface(swipe: swipe)
            content
                .padding(.top, PageLayout.questionTop)
                .padding(.horizontal, PageLayout.margin)
                .allowsHitTesting(false)
                .accessibilityHidden(!isCurrent)
        }
        .onAppear { swipe.onTurn = { session.turnPage($0) } }
    }

    private var nextNumber: Int { (session.notebook.pages.last?.number ?? 0) + 1 }

    @ViewBuilder private var content: some View {
        switch session.activity {
        case .loading:
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                QuestionNumber(n: nextNumber, identifier: isCurrent ? "prompt.number" : "neighbor.prompt.number")
                ProgressView()
            }
        case .doneForToday(let stats):
            VStack(alignment: .leading, spacing: 6) {
                Text("All done for today")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.black)
                    .accessibilityIdentifier(isCurrent ? "prompt.done" : "neighbor.prompt.done")
                note("You practiced \(stats.done) words. Tap Generate for extra practice with the words you're most likely to forget.")
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .accessibilityIdentifier("prompt.error")
        case .idle, .grading:
            if session.notebook.pages.isEmpty {
                note("Tap Generate to start today's practice.")
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    QuestionNumber(n: nextNumber, color: .gray.opacity(0.5), identifier: "blank.number")
                    note("Tap Generate for the next question.")
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 20)).foregroundStyle(.gray)
    }
}

/// A blank surface that only listens for two-finger page swipes.
private struct SwipeSurface: UIViewRepresentable {
    let swipe: PageSwipe

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        swipe.install(on: view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
