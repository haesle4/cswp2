import Foundation
import Observation

/// State for the Session menu: daily new words and start level.
@MainActor
@Observable
final class StudySettingsEditor {
    enum Status: Equatable {
        case idle, loading, saving
        case failed(String)
    }

    var settings = StudySettings(newPerDay: 10, startLevel: 1)
    private(set) var status: Status = .idle

    @ObservationIgnored private let api: PracticeAPI
    @ObservationIgnored private let onSaved: @MainActor () async -> Void

    init(api: PracticeAPI, onSaved: @escaping @MainActor () async -> Void = {}) {
        self.api = api
        self.onSaved = onSaved
    }

    var isBusy: Bool { status == .loading || status == .saving }

    func load() async {
        status = .loading
        do {
            settings = try await api.fetchSettings()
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
            settings = try await api.saveSettings(settings)
            status = .idle
            await onSaved()
            return true
        } catch {
            status = .failed(error.localizedDescription)
            return false
        }
    }
}
