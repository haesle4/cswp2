import Foundation

/// Mirrors `PracticeItem` in backend/app/models.py.
struct PracticeItem: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let english: String
    let chinese: String
    let targetWords: [String]
    /// Free-form extras from the backend (generator, model, ...). New fields land here first.
    let meta: [String: JSONValue]

    enum CodingKeys: String, CodingKey {
        case id, english, chinese, meta
        case targetWords = "target_words"
    }

    init(id: String = UUID().uuidString, english: String, chinese: String,
         targetWords: [String], meta: [String: JSONValue] = [:]) {
        self.id = id
        self.english = english
        self.chinese = chinese
        self.targetWords = targetWords
        self.meta = meta
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        english = try c.decode(String.self, forKey: .english)
        chinese = try c.decode(String.self, forKey: .chinese)
        targetWords = try c.decodeIfPresent([String].self, forKey: .targetWords) ?? []
        meta = try c.decodeIfPresent([String: JSONValue].self, forKey: .meta) ?? [:]
    }
}
