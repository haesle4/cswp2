import SwiftUI

@main
struct HanziPracticeApp: App {
    @State private var container = AppContainer.live()

    var body: some Scene {
        WindowGroup {
            PracticeScreen(container: container)
        }
    }
}
