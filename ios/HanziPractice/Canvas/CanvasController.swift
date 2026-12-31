import Observation
@preconcurrency import PencilKit

/// Owns the writing surface's state: current tool, undo/redo, clearing.
/// The PKCanvasView registers itself via `attach(_:)`. Nothing else touches PencilKit directly.
@MainActor
@Observable
final class CanvasController {
    var tool: DrawingTool = .pen {
        didSet { canvasView?.tool = tool.pkTool }
    }
    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var isEmpty = true
    /// Bounding box of everything written on the page (nil when empty), in page coordinates.
    private(set) var contentBounds: CGRect?

    @ObservationIgnored private weak var canvasView: PKCanvasView?

    var drawing: PKDrawing { canvasView?.drawing ?? PKDrawing() }

    func attach(_ view: PKCanvasView) {
        canvasView = view
        view.tool = tool.pkTool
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
        setDrawingUndoably(PKDrawing())
    }

    /// Fresh page for a new sentence. Not undoable; also drops the undo history.
    func newPage() {
        guard let view = canvasView else { return }
        view.drawing = PKDrawing()
        view.undoManager?.removeAllActions()
        tool = .pen
        refresh()
    }

    /// Called by CanvasView whenever strokes change.
    func drawingDidChange() {
        refresh()
        // PencilKit may register the stroke's undo action after this callback; check again next turn.
        Task { @MainActor [weak self] in self?.refresh() }
    }

    private func setDrawingUndoably(_ new: PKDrawing) {
        guard let view = canvasView else { return }
        let old = view.drawing
        view.undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated { target.setDrawingUndoably(old) }   // registers the redo
        }
        view.drawing = new
        refresh()
    }

    private func refresh() {
        canUndo = canvasView?.undoManager?.canUndo ?? false
        canRedo = canvasView?.undoManager?.canRedo ?? false
        isEmpty = canvasView?.drawing.strokes.isEmpty ?? true
        contentBounds = isEmpty ? nil : canvasView?.drawing.bounds
    }
}
