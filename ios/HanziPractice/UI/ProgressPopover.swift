import SwiftUI

/// The Progress button's popover: one bar per HSK level, words started and well learned.
struct ProgressPopover: View {
    let loader: ProgressLoader

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Progress").font(.headline)
            switch loader.status {
            case .idle, .loading:
                ProgressView("Loading…").frame(maxWidth: .infinity, minHeight: 120)
            case .failed(let message):
                Text("Couldn't load progress: \(message)")
                    .font(.footnote).foregroundStyle(.orange)
                    .accessibilityIdentifier("progress.error")
                Button("Try again") { Task { await loader.load() } }.font(.footnote)
            case .loaded(let progress):
                ForEach(progress.levels) { LevelRow(level: $0) }
                Legend(learnedDays: progress.learnedDays)
            }
        }
        .padding(20)
        .frame(width: 360)
        .task { await loader.load() }
    }
}

private struct LevelRow: View {
    let level: LevelProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text("HSK \(level.level)").font(.subheadline.weight(.semibold))
                Spacer()
                if level.skipped {
                    Text("Skipped · counted as known").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("\(level.started) of \(level.total) started").font(.footnote.monospacedDigit())
                }
            }
            if !level.skipped {
                LevelBar(started: level.startedFraction, learned: level.learnedFraction)
                Text("\(level.learned) well learned").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("progress.level\(level.level)")
    }
}

/// Track = the whole level; light fill = started; strong fill = well learned.
private struct LevelBar: View {
    let started: Double
    let learned: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(Color.accentColor.opacity(0.35)).frame(width: width(started, geo.size.width))
                Capsule().fill(Color.accentColor).frame(width: width(learned, geo.size.width))
            }
        }
        .frame(height: 10)
    }

    /// A started level always shows a sliver, so early progress is visible.
    private func width(_ fraction: Double, _ full: CGFloat) -> CGFloat {
        fraction <= 0 ? 0 : max(full * fraction, 6)
    }
}

private struct Legend: View {
    let learnedDays: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 14) {
                swatch(Color.accentColor, "Well learned")
                swatch(Color.accentColor.opacity(0.35), "Started")
            }
            Text("Well learned: the next review is at least \(learnedDays) days away.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.top, 2)
    }

    private func swatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ProgressPopover(loader: ProgressLoader(api: MockPracticeAPI(latency: .zero)))
}
