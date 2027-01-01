import Foundation
import Observation

/// State for the Progress popover: fetched fresh each time it opens.
@MainActor
@Observable
final class ProgressLoader {
    enum Status: Equatable {
        case idle, loading
        case loaded(StudyProgress)
        case failed(String)
    }

    private(set) var status: Status = .idle
    @ObservationIgnored private let api: PracticeAPI

    init(api: PracticeAPI) {
        self.api = api
    }

    func load() async {
        if case .loaded = status {} else { status = .loading }   // keep showing the last numbers while refreshing
        do {
            status = .loaded(try await api.fetchProgress())
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
}
