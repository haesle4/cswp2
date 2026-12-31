import Foundation

enum AppConfig {
    /// Where the backend runs. Change it in the app (Session → Mac address) or launch with `-backendURL http://host:port`.
    static var baseURL: URL {
        if let saved = UserDefaults.standard.string(forKey: backendURLKey), let url = URL(string: saved) {
            return url
        }
        return defaultBaseURL
    }

    /// The Simulator shares the Mac's network: use its loopback (127.0.0.1, not "localhost", which tries
    /// IPv6 ::1 first and uvicorn --host 0.0.0.0 refuses that). A real iPad finds the Mac by its Bonjour
    /// name, which stays the same when the Mac's IP address changes (System Settings → General → Sharing →
    /// Local hostname).
    static var defaultBaseURL: URL {
        #if targetEnvironment(simulator)
        return URL(string: "http://127.0.0.1:8000")!
        #else
        return URL(string: "http://Keanes-MacBook-Pro-2.local:8000")!
        #endif
    }

    static let backendURLKey = "backendURL"

    /// Saves the address on the device (nil goes back to the default).
    static func setBaseURL(_ url: URL?) {
        UserDefaults.standard.set(url?.absoluteString, forKey: backendURLKey)
    }

    /// Launch argument `-mockAPI` uses canned sentences instead of the backend.
    static var useMockAPI: Bool {
        ProcessInfo.processInfo.arguments.contains("-mockAPI")
    }

    /// The notebook's folder in the app's Documents. The mock API gets its own, so testing never touches real pages.
    static var notebookDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent(useMockAPI ? "MockNotebook" : "Notebook", isDirectory: true)
    }

    /// The copy of the study progress kept on the iPad (from the Mac's GET /export).
    static var progressDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent(useMockAPI ? "MockProgress" : "Progress", isDirectory: true)
    }

    /// Launch argument `-resetNotebook` deletes the notebook and progress copy first (used by UI tests).
    static var resetNotebook: Bool {
        ProcessInfo.processInfo.arguments.contains("-resetNotebook")
    }

    /// Ordinary calls: fail fast when the Mac can't be reached.
    static let requestTimeout: TimeInterval = 15
    /// Generating can take up to 4 LLM attempts (about 50 s each on a busy Mac).
    static let generateTimeout: TimeInterval = 300
}
