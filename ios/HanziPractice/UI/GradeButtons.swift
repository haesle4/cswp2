import SwiftUI

/// Again / Hard / Good / Easy, each with the interval it would give.
struct GradeButtons: View {
    let item: PracticeItem
    let enabled: Bool
    let selected: Grade?
    let action: (Grade) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Grade.allCases) { grade in
                Button { action(grade) } label: {
                    VStack(spacing: 1) {
                        Text(grade.title).font(.subheadline.weight(.semibold))
                        if let days = item.interval(for: grade) {
                            Text(IntervalFormatter.short(days: days))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(minWidth: 64, minHeight: 40)
                }
                .buttonStyle(.bordered)
                .tint(tint(grade))
                .opacity(selected == nil || selected == grade ? 1 : 0.4)
                .disabled(!enabled)
                .accessibilityLabel(grade.title)
            }
        }
        .controlSize(.regular)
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
