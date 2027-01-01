import SwiftUI

/// Practice actions on the left, today's progress on the right.
struct BottomActionBar: View {
    let session: PracticeSession

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Task { await session.generate() }
            } label: {
                Label("Generate", systemImage: "sparkles")
                    .frame(minWidth: 110)
            }
            .buttonStyle(ActionButtonStyle(prominent: session.generateIsPrimary))
            .disabled(!session.canGenerate)

            // After the reveal, the grade buttons take Submit's place (it can't be used then anyway).
            if showsGradeArea {
                gradeArea
            } else {
                Button {
                    Task { await session.submit() }
                } label: {
                    Label("Submit", systemImage: "checkmark")
                        .frame(minWidth: 110)
                }
                .buttonStyle(ActionButtonStyle(prominent: session.canSubmit))
                .disabled(!session.canSubmit)
            }

            Spacer()

            if let today = session.today {
                TodayProgressView(today: today)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 16)
        .frame(height: 64)
        .background(.bar)
    }
}

private extension BottomActionBar {
    var showsGradeArea: Bool {
        guard session.isViewingActivePage else { return false }
        switch session.phase {
        case .revealed, .grading, .graded: return true
        default: return false
        }
    }

    /// Grade buttons after the reveal; the next review time once graded.
    @ViewBuilder var gradeArea: some View {
        switch session.phase {
        case .revealed(let item):
            HStack(spacing: 10) {
                GradeButtons(item: item, enabled: true, selected: nil) { grade in
                    Task { await session.grade(grade) }
                }
                if let error = session.gradeError {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        .help(error)
                        .accessibilityLabel(error)
                }
            }
        case .grading(let item, let grade):
            GradeButtons(item: item, enabled: false, selected: grade) { _ in }
        case .graded(_, let grade, let days):
            let next = days.map { " · next review " + IntervalFormatter.long(days: $0) } ?? ""
            Label("\(grade.title)\(next)", systemImage: "calendar")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("prompt.graded")
        default:
            EmptyView()
        }
    }
}

/// Filled when prominent, bordered otherwise. Lets one button switch emphasis.
private struct ActionButtonStyle: PrimitiveButtonStyle {
    let prominent: Bool
    func makeBody(configuration: Configuration) -> some View {
        if prominent {
            Button(role: configuration.role, action: configuration.trigger) { configuration.label }
                .buttonStyle(.borderedProminent)
        } else {
            Button(role: configuration.role, action: configuration.trigger) { configuration.label }
                .buttonStyle(.bordered)
        }
    }
}

/// "Today 4 / 12" with a thin bar and what's left while today's plan runs; once it's done,
/// the tracker: today's reviews and new words, and the all-time totals.
struct TodayProgressView: View {
    let today: DailyStats

    var body: some View {
        if today.finished {
            tracker
        } else {
            plan
        }
    }

    private var tracker: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                Text(today.trackerToday)
                    .accessibilityIdentifier("tracker.today")
            }
            .font(.headline.monospacedDigit())
            Text(today.trackerAllTime)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("tracker.total")
        }
    }

    private var plan: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text("Today \(today.done) / \(today.total)")
                .font(.headline.monospacedDigit())
                .accessibilityIdentifier("today.progress")
            ProgressView(value: Double(today.done), total: Double(max(today.total, 1)))
                .frame(width: 160)
                .tint(today.finished ? .green : .accentColor)
            Text("\(today.dueRemaining) due · \(today.newRemaining) new left")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("today.remaining")
        }
    }
}
