import Foundation
import Observation

/// Session → Mac address: where the practice server runs, saved on the device.
@MainActor
@Observable
final class ServerAddressEditor {
    enum Status: Equatable {
        case idle, checking, connected
        case failed(String)
    }

    var text: String
    private(set) var status: Status = .idle

    @ObservationIgnored private let api: PracticeAPI
    @ObservationIgnored private let onConnected: @MainActor () async -> Void

    init(api: PracticeAPI, onConnected: @escaping @MainActor () async -> Void = {}) {
        self.api = api
        self.onConnected = onConnected
        text = Self.display(AppConfig.baseURL)
    }

    var isDefault: Bool { Self.normalize(text) == AppConfig.defaultBaseURL }

    /// Saves the typed address and tries it.
    func saveAndCheck() async {
        guard let url = Self.normalize(text) else {
            status = .failed("That doesn't look like an address. Example: my-mac.local or 192.168.1.20")
            return
        }
        AppConfig.setBaseURL(url == AppConfig.defaultBaseURL ? nil : url)
        text = Self.display(url)
        await check()
    }

    func resetToDefault() async {
        text = Self.display(AppConfig.defaultBaseURL)
        await saveAndCheck()
    }

    func check() async {
        status = .checking
        do {
            try await api.checkConnection()
            status = .connected
            await onConnected()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// "my-mac.local" → http://my-mac.local:8000 ; keeps an explicit scheme or port.
    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(" ") else { return nil }
        if !s.contains("://") { s = "http://" + s }
        guard var parts = URLComponents(string: s), let host = parts.host, !host.isEmpty else { return nil }
        if parts.port == nil { parts.port = 8000 }
        parts.path = ""
        return parts.url
    }

    static func display(_ url: URL) -> String {
        guard let host = url.host else { return url.absoluteString }
        return url.port.map { "\(host):\($0)" } ?? host
    }
}
