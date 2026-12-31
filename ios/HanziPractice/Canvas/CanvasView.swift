import PencilKit
import SwiftUI

/// One notebook page's writing surface: a white page with its own strokes and undo history.
struct CanvasView: UIViewRepresentable {
    let controller: CanvasController
    let pageID: UUID
    /// Only the page on screen takes input and drives the toolbar.
    let isCurrent: Bool
    var onTurn: (PageTurn) -> Void = { _ in }

    func makeUIView(context: Context) -> PKCanvasView {
        let view = PageCanvasView()
        view.backgroundColor = .white
        view.isOpaque = true
        view.overrideUserInterfaceStyle = .light   // keep the ink colors on white paper in Dark Mode
        #if targetEnvironment(simulator)
        view.drawingPolicy = .anyInput             // no Pencil in the Simulator: let mouse/touch draw
        #else
        view.drawingPolicy = .default              // follows Settings → Apple Pencil → "Only Draw with Apple Pencil"
        #endif
        view.isScrollEnabled = false               // a single fixed page
        view.drawing = controller.savedDrawing(for: pageID)
        view.delegate = context.coordinator         // after loading, so loading isn't saved back
        context.coordinator.swipe.install(on: view)
        return view
    }

    func updateUIView(_ view: PKCanvasView, context: Context) {
        context.coordinator.swipe.onTurn = onTurn
        view.isUserInteractionEnabled = isCurrent
        if isCurrent {
            // Not during the view update itself: the controller's state drives other views.
            Task { @MainActor [controller] in controller.makeCurrent(view) }
        }
    }

    static func dismantleUIView(_ view: PKCanvasView, coordinator: Coordinator) {
        coordinator.controller.release(view)
    }

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller, pageID: pageID) }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let controller: CanvasController
        let pageID: UUID
        let swipe = MainActor.assumeIsolated { PageSwipe() }

        init(controller: CanvasController, pageID: UUID) {
            self.controller = controller
            self.pageID = pageID
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            MainActor.assumeIsolated { controller.drawingDidChange(in: canvasView, page: pageID) }
        }
    }
}

/// Gives each page its own undo history instead of sharing the window's.
private final class PageCanvasView: PKCanvasView {
    private let pageUndoManager = UndoManager()
    override var undoManager: UndoManager? { pageUndoManager }
}
