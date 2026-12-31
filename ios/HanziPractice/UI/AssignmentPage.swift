import SwiftUI

/// A page reads like an assignment: numbered questions printed in black, each followed by the learner's
/// blue handwriting and the answer in red under the writing, then the next question.
/// This overlay never takes touches, so the Pencil always reaches the canvas underneath.
struct AssignmentPage: View {
    let page: NotebookPage
    let session: PracticeSession
    /// The page with the newest question (where the next one may go).
    let isLastPage: Bool

    static let answerRed = Color(red: 0.84, green: 0.10, blue: 0.12)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Text(page.createdAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.caption)
                    .foregroundStyle(.gray)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("page.date")

                ForEach(page.entries) { entry in
                    EntryView(entry: entry, isActive: entry.id == session.activeEntry?.id,
                              pendingGrade: pendingGrade(for: entry), pageHeight: geo.size.height)
                }

                if isLastPage, case .below(let top) = session.pendingSlot {
                    PendingLine(session: session)
                        .padding(.horizontal, PageLayout.margin)
                        .offset(y: top)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .allowsHitTesting(false)
    }

    private func pendingGrade(for entry: NotebookEntry) -> Grade? {
        if case .grading(let g) = session.activity, entry.id == session.activeEntry?.id { return g }
        return nil
    }
}

/// One question: number and prompt, caption, and the red answer once revealed.
private struct EntryView: View {
    let entry: NotebookEntry
    /// The newest question answers to the `prompt.*` ids; older ones to `q<number>.*` (UI tests use these).
    let isActive: Bool
    let pendingGrade: Grade?
    let pageHeight: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    QuestionNumber(n: entry.number, identifier: id("number"))
                    Text(PageLayout.questionText(entry.item))
                        .font(.system(size: PageLayout.questionFontSize))
                        .foregroundStyle(.black)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(id("english"))
                }
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.gray)
                    .padding(.leading, PageLayout.numberColumn)
                    .accessibilityIdentifier(id("caption"))
            }
            .padding(.horizontal, PageLayout.margin)
            .offset(y: entry.top)

            if entry.revealed {
                VStack(alignment: .leading, spacing: PageLayout.pinyinGap) {
                    Text(entry.item.chinese)
                        .font(.system(size: PageLayout.answerFontSize))
                        .foregroundStyle(AssignmentPage.answerRed)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(id("chinese"))
                    if !entry.item.pinyin.isEmpty {
                        Text(entry.item.pinyin)
                            .font(.system(size: PageLayout.pinyinFontSize))
                            .foregroundStyle(AssignmentPage.answerRed.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier(id("pinyin"))
                    }
                    if let source = entry.item.tatoebaURL {
                        Link("Sentence from Tatoeba", destination: source)
                            .font(.system(size: PageLayout.creditFontSize))
                            .foregroundStyle(.secondary)
                            .padding(.top, PageLayout.creditGap - PageLayout.pinyinGap)
                            .accessibilityIdentifier(id("credit"))
                    }
                }
                .padding(.horizontal, PageLayout.margin)
                    .offset(y: PageLayout.clampedAnswerTop(entry.answerTop ?? entry.top, pageHeight: pageHeight))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: entry.revealed)
    }

    private func id(_ part: String) -> String { isActive ? "prompt.\(part)" : "q\(entry.number).\(part)" }

    /// "New word · HSK 1 · Good"
    private var caption: String {
        var parts = [entry.item.isNewWord ? "New word" : "Review"]
        if let level = entry.item.targets.first?.level { parts.append("HSK \(level)") }
        if let grade = entry.grade ?? pendingGrade { parts.append(grade.title) }
        return parts.joined(separator: " · ")
    }
}

/// Where the next question is about to go: its number with a spinner, "All done", or an error.
struct PendingLine: View {
    let session: PracticeSession

    var body: some View {
        switch session.activity {
        case .doneForToday(let stats):
            VStack(alignment: .leading, spacing: 6) {
                Text("All done for today")
                    .font(.system(size: PageLayout.questionFontSize, weight: .semibold))
                    .foregroundStyle(.black)
                    .accessibilityIdentifier("prompt.done")
                Text("You practiced \(stats.done) words. Tap Generate for extra practice with the words you're most likely to forget.")
                    .font(.system(size: 20))
                    .foregroundStyle(.gray)
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .accessibilityIdentifier("prompt.error")
        default:
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                QuestionNumber(n: session.notebook.nextNumber, identifier: "prompt.pending")
                ProgressView()
            }
        }
    }
}

/// "1)", "2)", ... in the margin.
struct QuestionNumber: View {
    let n: Int
    var color: Color = .black
    var identifier = "prompt.number"

    var body: some View {
        Text("\(n))")
            .font(.system(size: PageLayout.questionFontSize, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .frame(minWidth: 32, alignment: .leading)
            .accessibilityIdentifier(identifier)
    }
}

/// The empty page after the last one: where a new page's first question appears.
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

    @ViewBuilder private var content: some View {
        if session.pendingSlot == .newPage, session.activity != .idle {
            PendingLine(session: session)
        } else if session.notebook.pages.isEmpty {
            note("Tap Generate to start today's practice.")
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                QuestionNumber(n: session.notebook.nextNumber, color: .gray.opacity(0.5), identifier: "blank.number")
                note("New questions go below the last answer. This page is used when that one is full.")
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
