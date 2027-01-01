import Foundation

/// PracticeAPI backed by the FastAPI server in backend/.
struct HTTPPracticeAPI: PracticeAPI {
    let client: APIClient

    func next(extra: Bool) async throws -> NextResponse {
        try await client.get("next", query: extra ? [URLQueryItem(name: "extra", value: "true")] : [],
                             timeout: AppConfig.generateTimeout)
    }

    func submitReview(itemId: String, grade: Grade) async throws -> ReviewResponse {
        try await client.post("reviews", body: ReviewRequest(itemId: itemId, grade: grade.rawValue))
    }

    func fetchToday() async throws -> DailyStats {
        try await client.get("today")
    }

    func fetchSettings() async throws -> StudySettings {
        try await client.get("settings")
    }

    func saveSettings(_ settings: StudySettings) async throws -> StudySettings {
        try await client.put("settings", body: settings)
    }

    func exportProgress() async throws -> Data {
        try await client.getData("export")
    }

    func fetchProgress() async throws -> StudyProgress {
        try await client.get("progress")
    }
}
