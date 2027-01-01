import SwiftUI

/// Session menu (top-left): how many new HSK words per day, where to start, and your data.
/// Swap point: add further session parameters as new sections here.
struct SessionSettingsView: View {
    @Bindable var editor: StudySettingsEditor
    let today: DailyStats?
    let backup: DataBackup
    @Bindable var serverAddress: ServerAddressEditor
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
                    ForEach(Array(StudySettings.levels), id: \.self) { Text(StudySettings.levelName($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings.startLevel")
                Text(editor.settings.levelExplanation)
                    .font(.footnote).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Sentences from")
                Picker("Sentences from", selection: $editor.settings.sentenceSource) {
                    ForEach(SentenceSource.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings.sentenceSource")
                Text(editor.settings.sentenceSource.explanation)
                    .font(.footnote).foregroundStyle(.secondary)
            }

            if let today {
                Text("\(today.introduced) of \(today.vocabTotal) words started · reached \(StudySettings.levelName(today.levelReached))")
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
        .safeAreaInset(edge: .bottom, spacing: 0) { dataSection }
        .frame(width: 420)
        .task { await editor.load() }
    }

    /// Where your data is, the server address, and the export button.
    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text("Mac address").font(.headline)
            HStack {
                TextField("my-mac.local", text: $serverAddress.text)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .onSubmit { Task { await serverAddress.saveAndCheck() } }
                    .accessibilityIdentifier("server.address")
                Button("Check") { Task { await serverAddress.saveAndCheck() } }
                    .disabled(serverAddress.status == .checking)
            }
            serverStatus
            Text("Where the practice server runs. The Mac's name (name.local, see System Settings → General → Sharing) keeps working when its IP address changes. The iPad and Mac must be on the same Wi-Fi.")
                .font(.footnote).foregroundStyle(.secondary)
            if !serverAddress.isDefault {
                Button("Use default (\(ServerAddressEditor.display(AppConfig.defaultBaseURL)))") {
                    Task { await serverAddress.resetToDefault() }
                }
                .font(.footnote)
            }
            Divider()
            Text("Your data").font(.headline)
            Text("Your notebook is saved on this iPad. A copy of your study progress from the Mac is saved here too, after every grade.")
                .font(.footnote).foregroundStyle(.secondary)
            Group {
                if let saved = backup.progressSavedAt {
                    Text("Progress copy saved \(saved.formatted(.relative(presentation: .named)))")
                } else {
                    Text("No progress copy yet (the Mac hasn't been reached).")
                }
            }
            .font(.footnote)
            .accessibilityIdentifier("data.progressSaved")
            if let error = backup.progressError {
                Text("Last update failed: \(error)").font(.footnote).foregroundStyle(.orange).lineLimit(2)
            }
            ShareLink(item: BackupFile(backup: backup),
                      preview: SharePreview("Hanzi Practice backup")) {
                Label("Export backup…", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("data.export")
            Text("One file with your notebook (pages and handwriting) and study progress. Save it to Files, AirDrop it, or email it.")
                .font(.footnote).foregroundStyle(.secondary)
            Divider()
            Text("Credits").font(.headline)
            Text("Many practice sentences and their English translations come from Tatoeba (tatoeba.org), written by its volunteers and shared under CC BY 2.0 FR. Tap “Sentence from Tatoeba” under an answer to see the original and who wrote it. Other sentences are written on your Mac by a local AI model.")
                .font(.footnote).foregroundStyle(.secondary)
            Link("Tatoeba license (CC BY 2.0 FR)", destination: URL(string: "https://creativecommons.org/licenses/by/2.0/fr/")!)
                .font(.footnote)
                .accessibilityIdentifier("credits.license")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    @ViewBuilder private var serverStatus: some View {
        switch serverAddress.status {
        case .idle: EmptyView()
        case .checking: ProgressView().controlSize(.small)
        case .connected:
            Label("Connected", systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green)
                .accessibilityIdentifier("server.status")
        case .failed(let message):
            Text(message).font(.footnote).foregroundStyle(.red).lineLimit(3)
                .accessibilityIdentifier("server.status")
        }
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
