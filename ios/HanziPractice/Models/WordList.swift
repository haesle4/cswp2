import Foundation

/// Mirrors `WordList` in backend/app/models.py.
struct WordList: Codable, Equatable, Sendable {
    var words: [String]
}

/// Parses the comma-separated word box. Keep in sync with backend/app/words.py.
enum WordParser {
    /// ASCII comma, full-width comma, enumeration comma, newlines.
    static let separators = CharacterSet(charactersIn: ",，、\n\r")

    /// "学校, 喜欢，朋友" → ["学校", "喜欢", "朋友"]  (trimmed, no blanks, no duplicates)
    static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    static func format(_ words: [String]) -> String {
        words.joined(separator: ", ")
    }
}
