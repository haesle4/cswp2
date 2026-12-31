import Observation
@preconcurrency import PencilKit

/// Owns the writing tools and the undo/redo/clear state of the page on screen.
/// Each notebook page has its own PKCanvasView; the visible one registers itself via `makeCurrent`.
/// Nothing else touches PencilKit directly.
@MainActor
@Observable
final class CanvasController {
    var tool: DrawingTool = .pen {
        didSet { canvasView?.tool = tool.pkTool }
    }
    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var isEmpty = true

    @ObservationIgnored private let drawings: PageDrawings
    @ObservationIgnored private weak var canvasView: PKCanvasView?

    init(drawings: PageDrawings) {
        self.drawings = drawings
    }

    /// What a page's canvas starts with.
    func savedDrawing(for page: UUID) -> PKDrawing { drawings.drawing(for: page) }

    /// The toolbar now acts on this canvas.
    func makeCurrent(_ view: PKCanvasView) {
        guard canvasView !== view else { return }
        canvasView = view
        view.tool = tool.pkTool
        refresh()
    }

    /// A page's canvas went away (page turned far enough to be unloaded).
    func release(_ view: PKCanvasView) {
        guard canvasView === view else { return }
        canvasView = nil
        refresh()
    }

    func undo() {
        canvasView?.undoManager?.undo()
        refresh()
    }

    func redo() {
        canvasView?.undoManager?.redo()
        refresh()
    }

    /// "Clear page" button. Undoable.
    func clear() {
        guard let view = canvasView, !view.drawing.strokes.isEmpty else { return }
        setDrawingUndoably(PKDrawing(), on: view)
    }

    /// Called by a page's canvas whenever its strokes change: saves them, refreshes the toolbar.
    func drawingDidChange(in view: PKCanvasView, page: UUID) {
        drawings.setDrawing(view.drawing, for: page)
        guard view === canvasView else { return }
        refresh()
        // PencilKit may register the stroke's undo action after this callback; check again next turn.
        Task { @MainActor [weak self] in self?.refresh() }
    }

    private func setDrawingUndoably(_ new: PKDrawing, on view: PKCanvasView) {
        let old = view.drawing
        view.undoManager?.registerUndo(withTarget: self) { [weak view] target in
            MainActor.assumeIsolated {
                if let view { target.setDrawingUndoably(old, on: view) }   // registers the redo
            }
        }
        view.drawing = new
        refresh()
    }

    private func refresh() {
        canUndo = canvasView?.undoManager?.canUndo ?? false
        canRedo = canvasView?.undoManager?.canRedo ?? false
        isEmpty = canvasView?.drawing.strokes.isEmpty ?? true
    }
}
