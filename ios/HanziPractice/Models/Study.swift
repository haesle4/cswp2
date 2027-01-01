import Foundation

/// FSRS grade. Raw values match the backend (1=Again ... 4=Easy).
enum Grade: Int, CaseIterable, Identifiable, Codable, Sendable {
    case again = 1, hard, good, easy
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .again: return "Again"
        case .hard: return "Hard"
        case .good: return "Good"
        case .easy: return "Easy"
        }
    }
}

/// Mirrors `DailyStats` in backend/app/models.py.
struct DailyStats: Codable, Equatable, Sendable {
    var done: Int
    var total: Int
    var dueRemaining: Int
    var newRemaining: Int
    var newPerDay: Int
    var levelReached: Int
    var introduced: Int
    var vocabTotal: Int
    var finished: Bool
    /// Tracker counts: cards graded for words seen before, and words tested for the first time.
    var reviewsToday = 0
    var newToday = 0
    var reviewsTotal = 0
    var wordsSeen = 0

    enum CodingKeys: String, CodingKey {
        case done, total, finished, introduced
        case dueRemaining = "due_remaining"
        case newRemaining = "new_remaining"
        case newPerDay = "new_per_day"
        case levelReached = "level_reached"
        case vocabTotal = "vocab_total"
        case reviewsToday = "reviews_today"
        case newToday = "new_today"
        case reviewsTotal = "reviews_total"
        case wordsSeen = "words_seen"
    }
}

extension DailyStats {
    /// Older servers don't send the tracker counts; they show as zero until the server is restarted.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        done = try c.decode(Int.self, forKey: .done)
        total = try c.decode(Int.self, forKey: .total)
        dueRemaining = try c.decode(Int.self, forKey: .dueRemaining)
        newRemaining = try c.decode(Int.self, forKey: .newRemaining)
        newPerDay = try c.decode(Int.self, forKey: .newPerDay)
        levelReached = try c.decode(Int.self, forKey: .levelReached)
        introduced = try c.decode(Int.self, forKey: .introduced)
        vocabTotal = try c.decode(Int.self, forKey: .vocabTotal)
        finished = try c.decode(Bool.self, forKey: .finished)
        reviewsToday = try c.decodeIfPresent(Int.self, forKey: .reviewsToday) ?? 0
        newToday = try c.decodeIfPresent(Int.self, forKey: .newToday) ?? 0
        reviewsTotal = try c.decodeIfPresent(Int.self, forKey: .reviewsTotal) ?? 0
        wordsSeen = try c.decodeIfPresent(Int.self, forKey: .wordsSeen) ?? 0
    }

    /// "Today 24 reviews · 8 new"
    var trackerToday: String {
        "Today \(Self.count(reviewsToday, "review")) · \(newToday.formatted()) new"
    }

    /// "All time 1,240 reviews · 310 words"
    var trackerAllTime: String {
        "All time \(Self.count(reviewsTotal, "review")) · \(Self.count(wordsSeen, "word"))"
    }

    private static func count(_ n: Int, _ noun: String) -> String {
        "\(n.formatted()) \(noun)\(n == 1 ? "" : "s")"
    }
}

/// Mirrors `Progress` in backend/app/models.py: per HSK level, words started and well learned.
struct StudyProgress: Codable, Equatable, Sendable {
    var levels: [LevelProgress]
    /// A word counts as well learned once its next review is at least this many days away.
    var learnedDays: Int

    enum CodingKeys: String, CodingKey {
        case levels
        case learnedDays = "learned_days"
    }
}

struct LevelProgress: Codable, Equatable, Sendable, Identifiable {
    var level: Int
    var total: Int
    var started: Int
    var learned: Int
    /// Below the start level: counted as known, never studied.
    var skipped: Bool

    var id: Int { level }
    var startedFraction: Double { total > 0 ? Double(started) / Double(total) : 0 }
    var learnedFraction: Double { total > 0 ? Double(learned) / Double(total) : 0 }
}

struct NextResponse: Codable, Equatable, Sendable {
    let item: PracticeItem?
    let today: DailyStats
}

struct ReviewRequest: Codable, Sendable {
    let itemId: String
    let grade: Int
    enum CodingKeys: String, CodingKey {
        case grade
        case itemId = "item_id"
    }
}

struct CardState: Codable, Equatable, Sendable {
    let word: String
    let due: String
    let intervalDays: Double
    let stability: Double
    let difficulty: Double
    enum CodingKeys: String, CodingKey {
        case word, due, stability, difficulty
        case intervalDays = "interval_days"
    }
}

struct ReviewResponse: Codable, Equatable, Sendable {
    let cards: [CardState]
    let today: DailyStats
}

/// Mirrors `StudySettings` in backend/app/models.py.
struct StudySettings: Codable, Equatable, Sendable {
    var newPerDay: Int
    var startLevel: Int
    var sentenceSource: SentenceSource = .tatoeba
    enum CodingKeys: String, CodingKey {
        case newPerDay = "new_per_day"
        case startLevel = "start_level"
        case sentenceSource = "sentence_source"
    }
    static let newPerDayRange = 1...50
    /// 5 is "HSK 5+": all of HSK 1–4 counts as known, and new words are HSK 1–4 writing practice.
    static let levels = 1...5
    static func levelName(_ level: Int) -> String { level >= 5 ? "HSK 5+" : "HSK \(level)" }
    var levelExplanation: String {
        startLevel >= 5
            ? "All of HSK 1–4 counts as known, so sentences can use any of it. New words still come from HSK 1–4, most common first, as writing practice."
            : "New words come from HSK 3.0, most common first. Levels below the start are skipped and count as known."
    }
}

extension StudySettings {
    /// Older servers don't send `sentence_source`; they always use Tatoeba first.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        newPerDay = try c.decode(Int.self, forKey: .newPerDay)
        startLevel = try c.decode(Int.self, forKey: .startLevel)
        sentenceSource = try c.decodeIfPresent(SentenceSource.self, forKey: .sentenceSource) ?? .tatoeba
    }
}

/// Where practice sentences come from. Mirrors `SentenceSource` in backend/app/models.py.
enum SentenceSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case tatoeba, qwen
    var id: String { rawValue }
    var label: String {
        switch self {
        case .tatoeba: "Tatoeba"
        case .qwen: "Qwen"
        }
    }
    var explanation: String {
        switch self {
        case .tatoeba: "Real sentences by Tatoeba volunteers, with human translations. When none fits, Qwen writes one."
        case .qwen: "Every sentence is written on your Mac by the local Qwen model."
        }
    }
}

enum IntervalFormatter {
    /// 0.4 → "10h", 3.2 → "3d", 45 → "1mo", 400 → "1y"
    static func short(days: Double) -> String {
        let minutes = days * 24 * 60
        switch minutes {
        case ..<60: return "\(max(1, Int(minutes.rounded())))m"
        case ..<(24 * 60): return "\(Int((minutes / 60).rounded()))h"
        case ..<(30 * 24 * 60): return "\(Int(days.rounded()))d"
        case ..<(365 * 24 * 60): return "\(Int((days / 30).rounded()))mo"
        default: return String(format: days >= 3650 ? "%.0fy" : "%.1fy", days / 365)
        }
    }

    /// "in 10 hours", "tomorrow", "in 3 days"
    static func long(days: Double) -> String {
        let hours = days * 24
        if hours < 1 { return "in \(max(1, Int((hours * 60).rounded()))) minutes" }
        if hours < 20 { return "in \(Int(hours.rounded())) hours" }
        if days < 1.5 { return "tomorrow" }
        if days < 30 { return "in \(Int(days.rounded())) days" }
        if days < 365 { return "in \(Int((days / 30).rounded())) months" }
        return "in \(String(format: "%.1f", days / 365)) years"
    }
}
