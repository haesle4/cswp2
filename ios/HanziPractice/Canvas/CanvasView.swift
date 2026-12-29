import PencilKit
import SwiftUI

/// SwiftUI wrapper around PKCanvasView: a blank white page.
struct CanvasView: UIViewRepresentable {
    let controller: CanvasController

    func makeUIView(context: Context) -> PKCanvasView {
        let view = PKCanvasView()
        view.backgroundColor = .white
        view.isOpaque = true
        view.overrideUserInterfaceStyle = .light   // keep black ink on white paper in Dark Mode
        #if targetEnvironment(simulator)
        view.drawingPolicy = .anyInput             // no Pencil in the Simulator: let mouse/touch draw
        #else
        view.drawingPolicy = .default              // follows Settings → Apple Pencil → "Only Draw with Apple Pencil"
        #endif
        view.isScrollEnabled = false               // a single fixed page
        view.delegate = context.coordinator
        controller.attach(view)
        return view
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let controller: CanvasController

        init(controller: CanvasController) { self.controller = controller }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            MainActor.assumeIsolated { controller.drawingDidChange() }
        }
    }
}
