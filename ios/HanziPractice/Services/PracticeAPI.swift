import Foundation

/// Everything the app needs from the backend.
/// Swap point: add methods here as the backend grows.
protocol PracticeAPI: Sendable {
    /// Next practice item, or `item == nil` when today's plan is finished.
    /// `extra: true` asks for extra practice after the plan is done.
    func next(extra: Bool) async throws -> NextResponse
    func submitReview(itemId: String, grade: Grade) async throws -> ReviewResponse
    func fetchToday() async throws -> DailyStats
    func fetchSettings() async throws -> StudySettings
    func saveSettings(_ settings: StudySettings) async throws -> StudySettings
    /// All study progress (settings, FSRS cards, reviews, items) as the server's JSON, kept as-is for backups.
    func exportProgress() async throws -> Data
    /// Per HSK level: words started and well learned (the Progress button).
    func fetchProgress() async throws -> StudyProgress
}

extension PracticeAPI {
    /// Backends without progress (test doubles) report it as unavailable.
    func fetchProgress() async throws -> StudyProgress {
        throw APIError.server(status: 501, detail: "Progress isn't available from this server.")
    }

    /// Throws if the server can't be reached (used by Session → Mac address → Check).
    func checkConnection() async throws {
        _ = try await fetchToday()
    }
}
