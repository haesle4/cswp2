import SwiftUI

@main
struct HanziPracticeApp: App {
    /// Built once. (A `@State` initial value would be re-evaluated whenever the App struct is re-created.)
    @MainActor private static let container = AppContainer.live()

    var body: some Scene {
        WindowGroup {
            PracticeScreen(container: Self.container)
        }
    }
}
