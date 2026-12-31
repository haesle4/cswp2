import PencilKit
import UIKit

/// Writing tools in the top toolbar.
/// Swap point: add a case (highlighter, lasso, colors...) and its PKTool mapping here,
/// then add it to `toolbarTools`.
enum DrawingTool: String, CaseIterable, Identifiable {
    case pen
    case eraser

    var id: String { rawValue }

    static let toolbarTools: [DrawingTool] = [.pen, .eraser]

    var title: String {
        switch self {
        case .pen: return "Pen"
        case .eraser: return "Eraser"
        }
    }

    var systemImage: String {
        switch self {
        case .pen: return "pencil.tip"
        case .eraser: return "eraser"
        }
    }

    /// The learner writes in blue; the prompt is black and the answer red (see UI/AssignmentPage.swift).
    static let inkBlue = UIColor(red: 0.10, green: 0.28, blue: 0.80, alpha: 1)

    var pkTool: PKTool {
        switch self {
        case .pen: return PKInkingTool(.pen, color: Self.inkBlue, width: 5)
        case .eraser: return PKEraserTool(.vector)   // erases whole strokes
        }
    }
}
