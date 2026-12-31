import Observation

enum PageTurn { case forward, back }

/// Which sheet of the notebook is on screen. Sheet `pages.count` is the blank page after the last one.
/// The page view animates changes itself (no `withAnimation` here: it flushes pending updates
/// mid-change and some views then missed the new index).
@MainActor
@Observable
final class PageNavigator {
    private(set) var index = 0

    func show(_ target: Int) {
        index = max(0, target)
    }

    /// `sheetCount` includes the blank page at the end.
    func turn(_ direction: PageTurn, sheetCount: Int) {
        switch direction {
        case .forward: if index < sheetCount - 1 { show(index + 1) }
        case .back: if index > 0 { show(index - 1) }
        }
    }
}
