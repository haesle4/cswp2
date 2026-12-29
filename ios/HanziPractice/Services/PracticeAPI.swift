import Foundation

/// Everything the app needs from the backend.
/// Swap point: add methods here as the backend grows (e.g. submitAttempt, grade).
protocol PracticeAPI: Sendable {
    /// Next practice sentence. Takes no parameters: the backend decides what to practice.
    func nextSentence() async throws -> PracticeItem
    func fetchWords() async throws -> [String]
    /// Saves the study word list and returns it as the backend normalized it.
    func saveWords(_ words: [String]) async throws -> [String]
}
