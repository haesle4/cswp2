import SwiftUI

/// Session menu (top-left): how many new HSK words per day, and where to start.
/// Swap point: add further session parameters as new sections here.
struct SessionSettingsView: View {
    @Bindable var editor: StudySettingsEditor
    let today: DailyStats?
    @Binding var isPresented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Study plan").font(.headline)

            Stepper(value: $editor.settings.newPerDay, in: StudySettings.newPerDayRange) {
                HStack {
                    Text("New words per day")
                    Spacer()
                    Text("\(editor.settings.newPerDay)").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("settings.newPerDay")

            VStack(alignment: .leading, spacing: 6) {
                Text("Start at HSK level")
                Picker("Start at HSK level", selection: $editor.settings.startLevel) {
                    ForEach(Array(StudySettings.levels), id: \.self) { Text("HSK \($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                Text("New words come from HSK 3.0, most common first. Levels below the start are skipped.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            if let today {
                Text("\(today.introduced) of \(today.vocabTotal) words started · reached HSK \(today.levelReached)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            HStack {
                status
                Spacer()
                Button("Cancel") { isPresented = false }
                Button("Save") {
                    Task {
                        if await editor.save() { isPresented = false }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(editor.isBusy)
            }
        }
        .disabled(editor.status == .loading)
        .padding(20)
        .frame(width: 420)
        .task { await editor.load() }
    }

    @ViewBuilder private var status: some View {
        switch editor.status {
        case .loading, .saving:
            ProgressView()
        case .failed(let message):
            Text(message).font(.footnote).foregroundStyle(.red).lineLimit(3)
        case .idle:
            EmptyView()
        }
    }
}
