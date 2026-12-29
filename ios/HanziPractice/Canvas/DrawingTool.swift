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

    var pkTool: PKTool {
        switch self {
        case .pen: return PKInkingTool(.pen, color: .black, width: 5)
        case .eraser: return PKEraserTool(.vector)   // erases whole strokes
        }
    }
}
