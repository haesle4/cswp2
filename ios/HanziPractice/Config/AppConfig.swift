import Foundation

enum AppConfig {
    /// Where the backend runs. The Simulator shares the Mac's network, so the Mac's loopback works there.
    /// (127.0.0.1, not "localhost": that tries IPv6 ::1 first, which uvicorn --host 0.0.0.0 refuses.)
    /// A real iPad must use the Mac's LAN address (System Settings → Wi-Fi → Details → IP address).
    /// Override without rebuilding by launching with `-backendURL http://host:port`.
    static var baseURL: URL {
        if let override = UserDefaults.standard.string(forKey: "backendURL"),
           let url = URL(string: override) {
            return url
        }
        #if targetEnvironment(simulator)
        return URL(string: "http://127.0.0.1:8000")!
        #else
        return URL(string: "http://192.168.1.188:8000")!
        #endif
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

    /// Generating can take a few LLM attempts.
    static let requestTimeout: TimeInterval = 90
}
