import SwiftUI

/// The notebook, one page filling the screen. Pages slide sideways like a book.
/// Only the page on screen and its two neighbours are built, so a long notebook stays light.
struct NotebookView: View {
    let session: PracticeSession
    let canvas: CanvasController

    var body: some View {
        // The strip reads the session in its own body: values captured by this closure can go stale.
        GeometryReader { geo in
            PageStrip(session: session, canvas: canvas, pageSize: geo.size)
        }
        .background(Color(white: 0.85))
        .clipped()
    }
}

/// Each sheet sits at a fixed spot on a long horizontal strip; the strip slides to the current one.
private struct PageStrip: View {
    let session: PracticeSession
    let canvas: CanvasController
    let pageSize: CGSize

    static let gutter: CGFloat = 24

    private enum Sheet {
        case page(NotebookPage)
        case blank                                    // the empty page after the last one
    }

    private struct Slot: Identifiable {
        let index: Int
        let sheet: Sheet
        var id: String {
            switch sheet {
            case .page(let p): return p.id.uuidString
            case .blank: return "blank"
            }
        }
    }

    var body: some View {
        let pages = session.notebook.pages
        let current = min(session.navigator.index, pages.count)
        let stride = pageSize.width + Self.gutter
        let slots = (max(0, current - 1)...min(pages.count, current + 1))
            .map { Slot(index: $0, sheet: $0 < pages.count ? .page(pages[$0]) : .blank) }

        ZStack(alignment: .topLeading) {
            ForEach(slots) { slot in
                sheetView(slot.sheet, isCurrent: slot.index == current)
                    .frame(width: pageSize.width, height: pageSize.height)
                    .offset(x: CGFloat(slot.index) * stride)
                    .allowsHitTesting(slot.index == current)
            }
        }
        .frame(width: pageSize.width, height: pageSize.height, alignment: .topLeading)
        .offset(x: -CGFloat(current) * stride)
        .animation(.easeInOut(duration: 0.35), value: current)
    }

    @ViewBuilder private func sheetView(_ sheet: Sheet, isCurrent: Bool) -> some View {
        switch sheet {
        case .page(let page):
            ZStack(alignment: .topLeading) {
                CanvasView(controller: canvas, pageID: page.id, isCurrent: isCurrent,
                           onTurn: { session.turnPage($0) })
                AssignmentPage(page: page, pendingGrade: pendingGrade(for: page), isCurrent: isCurrent)
            }
        case .blank:
            BlankPage(session: session, isCurrent: isCurrent)
        }
    }

    private func pendingGrade(for page: NotebookPage) -> Grade? {
        if case .grading(let g) = session.activity, page.id == session.activePage?.id { return g }
        return nil
    }
}
