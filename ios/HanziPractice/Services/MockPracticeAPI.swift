import Foundation

/// Offline PracticeAPI with a tiny deck, for previews, tests and running without the backend.
/// Behaves like the real planner in miniature: N new words per day, then "done", then extra
/// practice (a new word after every 3 reviews, while the deck lasts).
actor MockPracticeAPI: PracticeAPI {
    private struct Entry { let word: String; let english: String; let chinese: String; let pinyin: String }
    private let deck: [Entry] = [
        Entry(word: "我", english: "I am a student.", chinese: "我是学生。", pinyin: "Wǒ shì xuésheng."),
        Entry(word: "喜欢", english: "Do you like eating dumplings?", chinese: "你喜欢吃饺子吗？", pinyin: "Nǐ xǐhuan chī jiǎozi ma?"),
        Entry(word: "学校", english: "The school is very big.", chinese: "学校很大。", pinyin: "Xuéxiào hěn dà."),
        Entry(word: "朋友", english: "My friend is a teacher.", chinese: "我的朋友是老师。", pinyin: "Wǒ de péngyou shì lǎoshī."),
        Entry(word: "明天", english: "I will go to Beijing tomorrow.", chinese: "明天我去北京。", pinyin: "Míngtiān wǒ qù Běijīng."),
    ]
    private var settings = StudySettings(newPerDay: 3, startLevel: 1)
    private var started: [String] = []
    private var items: [String: Entry] = [:]
    private var graded: Set<String> = []
    private var reviews = 0
    private var reviewsSinceNew = 0
    private let latency: Duration

    init(latency: Duration = .milliseconds(300), newPerDay: Int = 3) {
        self.latency = latency
        self.settings.newPerDay = newPerDay
    }

    private var today: DailyStats {
        let newLeft = max(0, min(settings.newPerDay, deck.count) - started.count)
        return DailyStats(done: started.count, total: started.count + newLeft, dueRemaining: 0,
                          newRemaining: newLeft, newPerDay: settings.newPerDay, levelReached: 1,
                          introduced: started.count, vocabTotal: 3181, finished: newLeft == 0,
                          reviewsToday: reviews, newToday: started.count,
                          reviewsTotal: reviews, wordsSeen: started.count)
    }

    func next(extra: Bool) async throws -> NextResponse {
        try await Task.sleep(for: latency)
        let entry: Entry
        let isNew: Bool
        let fresh = deck.first(where: { !started.contains($0.word) })
        if let fresh, !today.finished || (extra && reviewsSinceNew >= 3) {
            entry = fresh; isNew = true
        } else if extra, let any = deck.filter({ started.contains($0.word) }).randomElement() {
            entry = any; isNew = false
        } else {
            return NextResponse(item: nil, today: today)
        }
        let item = PracticeItem(
            english: entry.english, chinese: entry.chinese, pinyin: entry.pinyin, targetWords: [entry.word],
            targets: [TargetWord(word: entry.word, pinyin: "", meaning: "", level: 1, isNew: isNew)],
            gradeIntervals: ["1": 0.4, "2": 1.2, "3": 3.2, "4": 15.7],
            meta: ["generator": .string("mock")])
        items[item.id] = entry
        return NextResponse(item: item, today: today)
    }

    func submitReview(itemId: String, grade: Grade) async throws -> ReviewResponse {
        guard let entry = items[itemId] else { throw APIError.server(status: 404, detail: "Unknown practice item.") }
        guard !graded.contains(itemId) else { throw APIError.server(status: 409, detail: "This sentence was already graded.") }
        graded.insert(itemId)
        if started.contains(entry.word) {
            reviews += 1; reviewsSinceNew += 1
        } else {
            started.append(entry.word); reviewsSinceNew = 0
        }
        let days = [0.4, 1.2, 3.2, 15.7][grade.rawValue - 1]
        return ReviewResponse(cards: [CardState(word: entry.word, due: "", intervalDays: days,
                                                stability: days, difficulty: 5)], today: today)
    }

    func fetchToday() async throws -> DailyStats { today }
    func fetchSettings() async throws -> StudySettings { settings }

    func saveSettings(_ settings: StudySettings) async throws -> StudySettings {
        self.settings = settings
        return settings
    }

    /// Real HSK 3.0 level sizes; everything in the mock deck counts as HSK 1.
    func fetchProgress() async throws -> StudyProgress {
        let learned = started.filter { word in graded.contains { items[$0]?.word == word } }.count / 2
        return StudyProgress(levels: [
            LevelProgress(level: 1, total: 500, started: started.count, learned: learned, skipped: false),
            LevelProgress(level: 2, total: 772, started: 0, learned: 0, skipped: false),
            LevelProgress(level: 3, total: 973, started: 0, learned: 0, skipped: false),
            LevelProgress(level: 4, total: 1000, started: 0, learned: 0, skipped: false),
        ], learnedDays: 21)
    }

    /// Same shape as the backend's GET /export, in miniature.
    func exportProgress() async throws -> Data {
        let snapshot: [String: Any] = [
            "format": "hanzi-practice-progress", "version": 1,
            "exported_at": ISO8601DateFormatter().string(from: Date()),
            "settings": ["new_per_day": settings.newPerDay, "start_level": settings.startLevel,
                         "sentence_source": settings.sentenceSource.rawValue],
            "cards": started.map { ["word": $0, "level": 1] },
            "reviews": graded.compactMap { items[$0].map { ["word": $0.word] } },
            "items": items.map { id, entry in ["item": ["id": id, "chinese": entry.chinese], "graded": graded.contains(id)] },
        ]
        return try JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys])
    }
}
