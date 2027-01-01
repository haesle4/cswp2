import SwiftUI

/// What the page shows about the tested word once an answer is revealed:
/// the word underlined in the red sentence, and the word, pinyin and meaning in the gray caption.
enum RevealText {
    /// The answer sentence with every occurrence of each tested word underlined.
    /// Underlining doesn't change text widths, so PageLayout's height estimates stay right.
    static func answer(_ item: PracticeItem) -> AttributedString {
        var text = AttributedString(item.chinese)
        for word in item.targets.map(\.word) where !word.isEmpty {
            var from = text.startIndex
            while from < text.endIndex, let range = text[from...].range(of: word) {
                text[range].underlineStyle = .single
                from = range.upperBound
            }
        }
        return text
    }

    /// "明白 míngbai · to understand": the first sense only, so the caption stays on one line.
    static func testedWord(_ target: TargetWord) -> String {
        let sense = target.meaning.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let word = [target.word, target.pinyin].filter { !$0.isEmpty }.joined(separator: " ")
        return sense.isEmpty ? word : "\(word) · \(sense)"
    }

    /// "New word · HSK 1", then after the reveal the tested word, then the grade.
    static func caption(_ item: PracticeItem, revealed: Bool, grade: Grade?) -> String {
        var parts = [item.isNewWord ? "New word" : "Review"]
        if let level = item.targets.first?.level { parts.append("HSK \(level)") }
        if revealed { parts += item.targets.map(testedWord) }
        if let grade { parts.append(grade.title) }
        return parts.joined(separator: " · ")
    }
}
