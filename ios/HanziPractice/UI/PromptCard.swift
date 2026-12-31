import SwiftUI

/// Floating card over the page: the English prompt, then the Chinese answer and grade buttons.
struct PromptCard: View {
    let session: PracticeSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch session.phase {
            case .empty:
                Text("Tap Generate to start today's practice.")
                    .foregroundStyle(.secondary)
            case .loading:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Writing a sentence…").foregroundStyle(.secondary)
                }
            case .prompting(let item):
                prompt(item)
            case .revealed(let item):
                prompt(item)
                answer(item)
                GradeButtons(item: item, enabled: true, selected: nil) { grade in
                    Task { await session.grade(grade) }
                }
                if let error = session.gradeError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.red)
                }
            case .grading(let item, let grade):
                prompt(item)
                answer(item)
                GradeButtons(item: item, enabled: false, selected: grade) { _ in }
            case .graded(let item, let grade, let result):
                prompt(item)
                answer(item)
                gradedLine(grade, result)
            case .doneForToday(let stats):
                VStack(alignment: .leading, spacing: 6) {
                    Text("All done for today")
                        .font(.title2.weight(.semibold))
                        .accessibilityIdentifier("prompt.done")
                    Text("You practiced \(stats.done) words. Tap Generate for extra practice with the words you're most likely to forget.")
                        .foregroundStyle(.secondary)
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("prompt.error")
            }
        }
        .frame(maxWidth: 640, alignment: .leading)
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .animation(.easeOut(duration: 0.2), value: session.phase)
    }

    @ViewBuilder private func prompt(_ item: PracticeItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption(item))
                .font(.caption.weight(.semibold))
                .foregroundStyle(item.isNewWord ? Color.accentColor : .secondary)
            Text(item.english)
                .font(.title2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("prompt.english")
        }
    }

    private func caption(_ item: PracticeItem) -> String {
        let kind = item.isNewWord ? "New word" : "Review"
        let level = item.targets.first.map { " · HSK \($0.level)" } ?? ""
        return item.isWordOnly ? "\(kind)\(level) · write the word" : "\(kind)\(level)"
    }

    @ViewBuilder private func answer(_ item: PracticeItem) -> some View {
        Divider()
        Text(item.chinese)
            .font(.system(size: 36))
            .textSelection(.enabled)
            .accessibilityIdentifier("prompt.chinese")
            .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func gradedLine(_ grade: Grade, _ result: ReviewResponse) -> some View {
        let next = result.cards.first.map { IntervalFormatter.long(days: $0.intervalDays) } ?? ""
        return Label("\(grade.title) · next review \(next)", systemImage: "calendar")
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("prompt.graded")
    }
}

/// Again / Hard / Good / Easy, each with the interval it would give.
struct GradeButtons: View {
    let item: PracticeItem
    let enabled: Bool
    let selected: Grade?
    let action: (Grade) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Grade.allCases) { grade in
                Button { action(grade) } label: {
                    VStack(spacing: 2) {
                        Text(grade.title).font(.headline)
                        if let days = item.interval(for: grade) {
                            Text(IntervalFormatter.short(days: days))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(tint(grade))
                .opacity(selected == nil || selected == grade ? 1 : 0.4)
                .disabled(!enabled)
                .accessibilityLabel(grade.title)
            }
        }
    }

    private func tint(_ g: Grade) -> Color {
        switch g {
        case .again: return .red
        case .hard: return .orange
        case .good: return .green
        case .easy: return .blue
        }
    }
}

#Preview {
    PromptCard(session: AppContainer.preview().session)
        .padding()
}
