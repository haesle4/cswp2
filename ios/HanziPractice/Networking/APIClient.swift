import Foundation

enum APIError: LocalizedError {
    /// The server answered with an error. `detail` is FastAPI's {"detail": "..."} message.
    case server(status: Int, detail: String)
    case unreachable(URL, underlying: Error)
    case decoding(Error)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .server(_, let detail): return detail
        case .unreachable(let url, let err):
            return "Can't reach the practice server at \(url.absoluteString). Is it running, and is this device on the same Wi-Fi? Check Session → Mac address. (\(err.localizedDescription))"
        case .decoding(let err): return "Unexpected response from the server: \(err.localizedDescription)"
        case .invalidResponse: return "Invalid response from the server."
        }
    }
}

/// Small generic JSON-over-HTTP client. Knows nothing about practice; see HTTPPracticeAPI.
final class APIClient: Sendable {
    private let baseURLProvider: @Sendable () -> URL
    private let session: URLSession
    private let timeout: TimeInterval

    /// Read on every request, so a changed server address applies immediately.
    var baseURL: URL { baseURLProvider() }

    convenience init(baseURL: URL, timeout: TimeInterval = AppConfig.requestTimeout) {
        self.init(baseURL: { baseURL }, timeout: timeout)
    }

    init(baseURL: @escaping @Sendable () -> URL, timeout: TimeInterval = AppConfig.requestTimeout) {
        self.baseURLProvider = baseURL
        self.timeout = timeout
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = max(timeout, AppConfig.generateTimeout)   // per-request values below
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    /// `timeout` overrides the client's default for slow calls.
    func get<Response: Decodable>(_ path: String, query: [URLQueryItem] = [],
                                  timeout: TimeInterval? = nil) async throws -> Response {
        var request = makeRequest(path, method: "GET", query: query)
        if let timeout { request.timeoutInterval = timeout }
        return try await send(request)
    }

    /// The response body as-is (for snapshots the app stores without decoding).
    func getData(_ path: String) async throws -> Data {
        try await fetch(makeRequest(path, method: "GET"))
    }

    func put<Body: Encodable, Response: Decodable>(_ path: String, body: Body) async throws -> Response {
        try await send(makeRequest(path, method: "PUT", body: body))
    }

    func post<Body: Encodable, Response: Decodable>(_ path: String, body: Body) async throws -> Response {
        try await send(makeRequest(path, method: "POST", body: body))
    }

    private func makeRequest(_ path: String, method: String, query: [URLQueryItem] = []) -> URLRequest {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func makeRequest<Body: Encodable>(_ path: String, method: String, body: Body) throws -> URLRequest {
        var request = makeRequest(path, method: method)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    private func send<Response: Decodable>(_ request: URLRequest) async throws -> Response {
        let data = try await fetch(request)
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw APIError.decoding(error)
        }
    }

    private func fetch(_ request: URLRequest) async throws -> Data {
        let baseURL = request.url.flatMap { URL(string: "/", relativeTo: $0)?.absoluteURL } ?? self.baseURL
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.unreachable(baseURL, underlying: error)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.detail
                ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw APIError.server(status: http.statusCode, detail: detail)
        }
        return data
    }

    private struct ErrorBody: Decodable { let detail: String }
}
