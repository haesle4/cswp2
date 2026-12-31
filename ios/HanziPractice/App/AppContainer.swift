import Foundation

/// The single wiring point on the iOS side.
/// To swap an implementation (another backend, notebook storage, a grading SubmissionHandler, ...), change it here.
@MainActor
final class AppContainer {
    let api: PracticeAPI
    let notebook: Notebook
    let canvas: CanvasController
    let session: PracticeSession
    let settingsEditor: StudySettingsEditor
    let backup: DataBackup
    let serverAddress: ServerAddressEditor
    let progress: ProgressLoader

    init(api: PracticeAPI, notebookStore: NotebookStore, submissionHandler: SubmissionHandler,
         progressDirectory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Progress-preview")) {
        self.api = api
        let notebook = Notebook(store: notebookStore)
        let session = PracticeSession(api: api, notebook: notebook, navigator: PageNavigator(),
                                      submissionHandler: submissionHandler)
        self.notebook = notebook
        self.canvas = CanvasController(drawings: notebook)
        self.session = session
        self.settingsEditor = StudySettingsEditor(api: api, onSaved: { await session.refreshToday() })
        let backup = DataBackup(api: api, notebook: notebook, directory: progressDirectory)
        self.backup = backup
        self.serverAddress = ServerAddressEditor(api: api, onConnected: {
            await session.refreshToday()
            await backup.refreshProgressCopy()
        })
        self.progress = ProgressLoader(api: api)
        session.onGraded = { await backup.refreshProgressCopy() }
    }

    /// At launch: today's progress, and a fresh copy of the study progress on the iPad.
    func start() async {
        await session.start()
        await backup.refreshProgressCopy()
    }

    /// The real app. Launch with `-mockAPI` to run without a backend (it keeps a separate notebook),
    /// and with `-resetNotebook` to start that notebook over.
    static func live() -> AppContainer {
        let api: PracticeAPI = AppConfig.useMockAPI
            ? MockPracticeAPI()
            : HTTPPracticeAPI(client: APIClient(baseURL: { AppConfig.baseURL }))
        let directory = AppConfig.notebookDirectory
        if AppConfig.resetNotebook {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: AppConfig.progressDirectory)
        }
        return AppContainer(api: api, notebookStore: FileNotebookStore(directory: directory),
                            submissionHandler: NoOpSubmissionHandler(),
                            progressDirectory: AppConfig.progressDirectory)
    }

    /// For SwiftUI previews.
    static func preview() -> AppContainer {
        AppContainer(api: MockPracticeAPI(latency: .zero), notebookStore: InMemoryNotebookStore(),
                     submissionHandler: NoOpSubmissionHandler())
    }
}
