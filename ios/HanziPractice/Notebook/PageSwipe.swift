import UIKit

/// Two-finger swipes turn pages, so one finger and the Pencil keep writing.
/// Swiping left (fingers moving toward the left edge) goes forward, like a book.
@MainActor
final class PageSwipe: NSObject, UIGestureRecognizerDelegate {
    var onTurn: (PageTurn) -> Void = { _ in }

    func install(on view: UIView) {
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            swipe.numberOfTouchesRequired = 2
            swipe.delegate = self
            view.addGestureRecognizer(swipe)
        }
    }

    @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
        onTurn(swipe.direction == .left ? .forward : .back)
    }

    nonisolated func gestureRecognizer(_ g: UIGestureRecognizer,
                                       shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
