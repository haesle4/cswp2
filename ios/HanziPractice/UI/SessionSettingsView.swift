import SwiftUI

/// Session menu (top-left). v1: the study word list.
/// Swap point: add further session parameters as new sections here.
struct SessionSettingsView: View {
    @Bindable var editor: WordListEditor
    @Binding var isPresented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Study words").font(.headline)
            Text("Separate words with commas.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextEditor(text: $editor.text)
                .font(.title3)
                .frame(minHeight: 160)
                .padding(6)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                .disabled(editor.isBusy)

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
            Text("\(editor.wordCount) words").font(.footnote).foregroundStyle(.secondary)
        }
    }
}
