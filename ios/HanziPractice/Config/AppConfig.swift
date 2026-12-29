import Foundation

enum AppConfig {
    /// Where the backend runs. The Simulator shares the Mac's network, so localhost works there.
    /// A real iPad must use the Mac's LAN address (System Settings → Wi-Fi → Details → IP address).
    /// Override without rebuilding by launching with `-backendURL http://host:port`.
    static var baseURL: URL {
        if let override = UserDefaults.standard.string(forKey: "backendURL"),
           let url = URL(string: override) {
            return url
        }
        #if targetEnvironment(simulator)
        return URL(string: "http://localhost:8000")!
        #else
        return URL(string: "http://192.168.1.188:8000")!
        #endif
    }

    /// Launch argument `-mockAPI` uses canned sentences instead of the backend.
    static var useMockAPI: Bool {
        ProcessInfo.processInfo.arguments.contains("-mockAPI")
    }

    /// Generating can take a few LLM attempts.
    static let requestTimeout: TimeInterval = 90
}
