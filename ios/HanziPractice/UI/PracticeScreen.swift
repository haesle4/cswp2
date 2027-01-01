import SwiftUI

/// Thin tool strip on top, the notebook in the middle, practice actions at the bottom.
/// Layout only; behavior lives in the container's objects.
struct PracticeScreen: View {
    let container: AppContainer

    var body: some View {
        VStack(spacing: 0) {
            TopToolbar(canvas: container.canvas, session: container.session,
                       settingsEditor: container.settingsEditor, backup: container.backup,
                       serverAddress: container.serverAddress, progress: container.progress)
            Divider()
            NotebookView(session: container.session, canvas: container.canvas)
            Divider()
            BottomActionBar(session: container.session)
        }
        .background(Color.white)
        .task { await container.start() }
    }
}

#Preview(traits: .landscapeLeft) {
    PracticeScreen(container: .preview())
}
