import Foundation

/// PracticeAPI backed by the FastAPI server in backend/.
struct HTTPPracticeAPI: PracticeAPI {
    let client: APIClient

    func nextSentence() async throws -> PracticeItem {
        try await client.get("sentence")
    }

    func fetchWords() async throws -> [String] {
        let list: WordList = try await client.get("words")
        return list.words
    }

    func saveWords(_ words: [String]) async throws -> [String] {
        let list: WordList = try await client.put("words", body: WordList(words: words))
        return list.words
    }
}
