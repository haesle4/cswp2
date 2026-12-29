import SwiftUI

/// The notebook page: thin tool strip on top, the page with a floating prompt card,
/// and practice actions at the bottom. Layout only; behavior lives in the container's objects.
struct PracticeScreen: View {
    let container: AppContainer

    var body: some View {
        VStack(spacing: 0) {
            TopToolbar(canvas: container.canvas, wordEditor: container.wordEditor)
            Divider()
            ZStack(alignment: .top) {
                CanvasView(controller: container.canvas)
                PromptCard(phase: container.session.phase)
                    .padding(.top, 16)
                    .padding(.horizontal, 16)
            }
            Divider()
            BottomActionBar(session: container.session)
        }
        .background(Color.white)
    }
}

#Preview(traits: .landscapeLeft) {
    PracticeScreen(container: .preview())
}
