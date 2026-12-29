import SwiftUI

/// Practice actions. Generate and Submit sit on the left.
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
            .buttonStyle(.bordered)
            .disabled(!session.canGenerate)

            Button {
                Task { await session.submit() }
            } label: {
                Label("Submit", systemImage: "checkmark")
                    .frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!session.canSubmit)

            Spacer()
        }
        .controlSize(.large)
        .padding(.horizontal, 16)
        .frame(height: 64)
        .background(.bar)
    }
}
