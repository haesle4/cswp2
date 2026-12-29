import Foundation

/// Offline PracticeAPI with canned sentences, for previews and running without the backend.
actor MockPracticeAPI: PracticeAPI {
    private var words: [String] = ["学校", "喜欢", "朋友"]
    private let latency: Duration

    private let bank: [PracticeItem] = [
        PracticeItem(english: "I like going to school.", chinese: "我喜欢去学校。", targetWords: ["学校", "喜欢"]),
        PracticeItem(english: "My friend is a teacher.", chinese: "我的朋友是老师。", targetWords: ["朋友"]),
        PracticeItem(english: "Do you like eating dumplings?", chinese: "你喜欢吃饺子吗？", targetWords: ["喜欢"]),
        PracticeItem(english: "The school is very big.", chinese: "学校很大。", targetWords: ["学校"]),
    ]

    init(latency: Duration = .milliseconds(400)) {
        self.latency = latency
    }

    func nextSentence() async throws -> PracticeItem {
        try await Task.sleep(for: latency)
        let item = bank.randomElement()!
        return PracticeItem(english: item.english, chinese: item.chinese,
                            targetWords: item.targetWords, meta: ["generator": .string("mock")])
    }

    func fetchWords() async throws -> [String] { words }

    func saveWords(_ words: [String]) async throws -> [String] {
        self.words = WordParser.parse(words.joined(separator: ","))
        return self.words
    }
}
