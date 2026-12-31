import Foundation

/// Mirrors `PracticeItem` in backend/app/models.py.
struct PracticeItem: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let english: String
    let chinese: String
    let targetWords: [String]
    let targets: [TargetWord]
    /// Days until the next review for each grade, keyed "1"..."4".
    let gradeIntervals: [String: Double]
    /// Free-form extras from the backend (generator, model, pattern...). New fields land here first.
    let meta: [String: JSONValue]

    enum CodingKeys: String, CodingKey {
        case id, english, chinese, targets, meta
        case targetWords = "target_words"
        case gradeIntervals = "grade_intervals"
    }

    init(id: String = UUID().uuidString, english: String, chinese: String, targetWords: [String],
         targets: [TargetWord] = [], gradeIntervals: [String: Double] = [:], meta: [String: JSONValue] = [:]) {
        self.id = id
        self.english = english
        self.chinese = chinese
        self.targetWords = targetWords
        self.targets = targets
        self.gradeIntervals = gradeIntervals
        self.meta = meta
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        english = try c.decode(String.self, forKey: .english)
        chinese = try c.decode(String.self, forKey: .chinese)
        targetWords = try c.decodeIfPresent([String].self, forKey: .targetWords) ?? []
        targets = try c.decodeIfPresent([TargetWord].self, forKey: .targets) ?? []
        gradeIntervals = try c.decodeIfPresent([String: Double].self, forKey: .gradeIntervals) ?? [:]
        meta = try c.decodeIfPresent([String: JSONValue].self, forKey: .meta) ?? [:]
    }

    func interval(for grade: Grade) -> Double? { gradeIntervals[String(grade.rawValue)] }

    /// The backend couldn't build a sentence from known characters, so this practices the word alone.
    var isWordOnly: Bool { meta["generator"] == .string("word_only") }
    var isNewWord: Bool { targets.first?.isNew ?? false }
}

struct TargetWord: Codable, Equatable, Sendable {
    let word: String
    let pinyin: String
    let meaning: String
    let level: Int
    let isNew: Bool

    enum CodingKeys: String, CodingKey {
        case word, pinyin, meaning, level
        case isNew = "is_new"
    }
}
