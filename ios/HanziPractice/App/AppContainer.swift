import Foundation

/// The single wiring point on the iOS side.
/// To swap an implementation (another backend, a grading SubmissionHandler, ...), change it here.
@MainActor
final class AppContainer {
    let api: PracticeAPI
    let canvas: CanvasController
    let session: PracticeSession
    let settingsEditor: StudySettingsEditor

    init(api: PracticeAPI, submissionHandler: SubmissionHandler) {
        self.api = api
        let canvas = CanvasController()
        let session = PracticeSession(api: api, canvas: canvas, submissionHandler: submissionHandler)
        self.canvas = canvas
        self.session = session
        self.settingsEditor = StudySettingsEditor(api: api, onSaved: { await session.refreshToday() })
    }

    /// The real app. Launch with `-mockAPI` to run without a backend.
    static func live() -> AppContainer {
        let api: PracticeAPI = AppConfig.useMockAPI
            ? MockPracticeAPI()
            : HTTPPracticeAPI(client: APIClient(baseURL: AppConfig.baseURL))
        return AppContainer(api: api, submissionHandler: NoOpSubmissionHandler())
    }

    /// For SwiftUI previews.
    static func preview() -> AppContainer {
        AppContainer(api: MockPracticeAPI(latency: .zero), submissionHandler: NoOpSubmissionHandler())
    }
}
