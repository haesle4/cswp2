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
            return "Can't reach the practice server at \(url.absoluteString). Is it running? (\(err.localizedDescription))"
        case .decoding(let err): return "Unexpected response from the server: \(err.localizedDescription)"
        case .invalidResponse: return "Invalid response from the server."
        }
    }
}

/// Small generic JSON-over-HTTP client. Knows nothing about practice; see HTTPPracticeAPI.
final class APIClient: Sendable {
    let baseURL: URL
    private let session: URLSession

    init(baseURL: URL, timeout: TimeInterval = AppConfig.requestTimeout) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    func get<Response: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> Response {
        try await send(makeRequest(path, method: "GET", query: query))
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
        var request = URLRequest(url: components.url!)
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
