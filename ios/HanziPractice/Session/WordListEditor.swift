import Foundation
import Observation

/// State for the study-word box in the session menu.
@MainActor
@Observable
final class WordListEditor {
    enum Status: Equatable {
        case idle, loading, saving
        case failed(String)
    }

    var text = ""
    private(set) var status: Status = .idle

    @ObservationIgnored private let api: PracticeAPI

    init(api: PracticeAPI) {
        self.api = api
    }

    var wordCount: Int { WordParser.parse(text).count }
    var isBusy: Bool { status == .loading || status == .saving }

    func load() async {
        status = .loading
        do {
            text = WordParser.format(try await api.fetchWords())
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Returns true on success.
    @discardableResult
    func save() async -> Bool {
        status = .saving
        do {
            text = WordParser.format(try await api.saveWords(WordParser.parse(text)))
            status = .idle
            return true
        } catch {
            status = .failed(error.localizedDescription)
            return false
        }
    }
}
