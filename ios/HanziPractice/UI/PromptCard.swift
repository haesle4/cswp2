import SwiftUI

/// Floating card over the page: the English prompt, then the Chinese answer after Submit.
struct PromptCard: View {
    let phase: PracticeSession.Phase

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch phase {
            case .empty:
                Text("Tap Generate to get a practice sentence.")
                    .foregroundStyle(.secondary)
            case .loading:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Generating…").foregroundStyle(.secondary)
                }
            case .prompting(let item):
                english(item)
            case .revealed(let item):
                english(item)
                Divider()
                Text(item.chinese)
                    .font(.system(size: 36))
                    .accessibilityIdentifier("prompt.chinese")
                    .textSelection(.enabled)
                    .transition(.opacity.combined(with: .move(edge: .top)))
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
        .animation(.easeOut(duration: 0.2), value: phase)
    }

    private func english(_ item: PracticeItem) -> some View {
        Text(item.english)
            .font(.title2)
            .accessibilityIdentifier("prompt.english")
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview {
    VStack(spacing: 20) {
        PromptCard(phase: .empty)
        PromptCard(phase: .loading)
        PromptCard(phase: .prompting(.init(english: "I like going to school.", chinese: "我喜欢去学校。", targetWords: ["学校"])))
        PromptCard(phase: .revealed(.init(english: "I like going to school.", chinese: "我喜欢去学校。", targetWords: ["学校"])))
        PromptCard(phase: .failed("Can't reach the practice server."))
    }
    .padding()
}
