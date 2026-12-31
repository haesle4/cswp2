import Observation
@preconcurrency import PencilKit

/// Hands each page's handwriting to the canvas and takes it back after every stroke.
@MainActor
protocol PageDrawings: AnyObject {
    func drawing(for page: UUID) -> PKDrawing
    func setDrawing(_ drawing: PKDrawing, for page: UUID)
}

/// The learner's notebook: every page from every day, saved after each change.
@MainActor
@Observable
final class Notebook: PageDrawings {
    private(set) var pages: [NotebookPage]

    @ObservationIgnored private let store: NotebookStore
    @ObservationIgnored private var drawings: [UUID: PKDrawing] = [:]

    init(store: NotebookStore) {
        self.store = store
        do {
            pages = try store.loadPages()
        } catch {
            print("Couldn't read the notebook, starting a new one: \(error)")
            pages = []
        }
    }

    func page(_ id: UUID) -> NotebookPage? { pages.first { $0.id == id } }

    /// A new page at the end for this item, numbered after the last one.
    @discardableResult
    func addPage(for item: PracticeItem, at date: Date = Date()) -> NotebookPage {
        let page = NotebookPage(number: (pages.last?.number ?? 0) + 1, item: item, createdAt: date)
        pages.append(page)
        persistPages()
        return page
    }

    func updatePage(_ id: UUID, _ change: (inout NotebookPage) -> Void) {
        guard let i = pages.firstIndex(where: { $0.id == id }) else { return }
        change(&pages[i])
        persistPages()
    }

    // MARK: PageDrawings

    func drawing(for page: UUID) -> PKDrawing {
        if let cached = drawings[page] { return cached }
        let loaded = (try? store.loadDrawing(for: page)).flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
        drawings[page] = loaded
        return loaded
    }

    func setDrawing(_ drawing: PKDrawing, for page: UUID) {
        drawings[page] = drawing
        do {
            try store.saveDrawing(drawing.dataRepresentation(), for: page)
        } catch {
            print("Couldn't save the page's writing: \(error)")
        }
    }

    private func persistPages() {
        do {
            try store.savePages(pages)
        } catch {
            print("Couldn't save the notebook: \(error)")
        }
    }
}
