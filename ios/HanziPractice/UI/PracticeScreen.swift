import SwiftUI

/// The notebook page: thin tool strip on top, the page with a floating prompt card,
/// and practice actions at the bottom. Layout only; behavior lives in the container's objects.
struct PracticeScreen: View {
    let container: AppContainer

    var body: some View {
        VStack(spacing: 0) {
            TopToolbar(canvas: container.canvas, settingsEditor: container.settingsEditor,
                       today: container.session.today)
            Divider()
            ZStack(alignment: .topLeading) {
                CanvasView(controller: container.canvas)
                AssignmentPage(session: container.session, canvas: container.canvas)
            }
            Divider()
            BottomActionBar(session: container.session)
        }
        .background(Color.white)
        .task { await container.session.start() }
    }
}

#Preview(traits: .landscapeLeft) {
    PracticeScreen(container: .preview())
}
