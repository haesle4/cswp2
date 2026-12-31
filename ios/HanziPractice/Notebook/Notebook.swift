import Observation
@preconcurrency import PencilKit

/// Hands each page's handwriting to the canvas and takes it back after every stroke.
@MainActor
protocol PageDrawings: AnyObject {
    func drawing(for page: UUID) -> PKDrawing
    func setDrawing(_ drawing: PKDrawing, for page: UUID)
}

/// The learner's notebook: every page from every day, saved after each change.
/// Questions stack down a page; a new page starts when the page is full or a new study day begins.
@MainActor
@Observable
final class Notebook: PageDrawings {
    /// Where the next question goes.
    enum Slot: Equatable {
        case below(top: Double)   // on the last page, at this height
        case newPage
    }

    private(set) var pages: [NotebookPage]

    @ObservationIgnored private let store: NotebookStore
    @ObservationIgnored private let dayStartHour: Int
    @ObservationIgnored private var drawings: [UUID: PKDrawing] = [:]

    /// `dayStartHour` matches the backend's study day (config.json → srs.day_start_hour).
    init(store: NotebookStore, dayStartHour: Int = 4) {
        self.store = store
        self.dayStartHour = dayStartHour
        do {
            pages = try store.loadPages()
        } catch {
            print("Couldn't read the notebook, starting a new one: \(error)")
            pages = []
        }
    }

    /// The question being worked on: always the last one.
    var activeEntry: NotebookEntry? { pages.last?.entries.last }

    var nextNumber: Int { (activeEntry?.number ?? 0) + 1 }

    func nextSlot(now: Date = Date(), pageSize: CGSize) -> Slot {
        guard let page = pages.last, let last = page.entries.last,
              studyDay(page.createdAt) == studyDay(now) else { return .newPage }
        let top = PageLayout.nextEntryTop(after: last, writingBottom: writingBottom(on: page.id, below: last.top),
                                          pageWidth: pageSize.width)
        let fits = top + PageLayout.newEntryReserve <= pageSize.height - PageLayout.bottomInset
        return fits ? .below(top: top) : .newPage
    }

    /// Puts the item where `slot` says and returns its entry.
    @discardableResult
    func add(_ item: PracticeItem, at slot: Slot, date: Date = Date()) -> NotebookEntry {
        switch slot {
        case .below(let top) where !pages.isEmpty:
            let entry = NotebookEntry(number: nextNumber, item: item, createdAt: date, top: top)
            pages[pages.count - 1].entries.append(entry)
            persistPages()
            return entry
        default:
            let entry = NotebookEntry(number: nextNumber, item: item, createdAt: date, top: PageLayout.questionTop)
            pages.append(NotebookPage(createdAt: date, entries: [entry]))
            persistPages()
            return entry
        }
    }

    func updateEntry(_ id: UUID, _ change: (inout NotebookEntry) -> Void) {
        for p in pages.indices {
            if let e = pages[p].entries.firstIndex(where: { $0.id == id }) {
                change(&pages[p].entries[e])
                persistPages()
                return
            }
        }
    }

    /// Bottom of the handwriting below `top` on a page (the writing for the question that starts there).
    func writingBottom(on page: UUID, below top: Double) -> CGFloat? {
        let strokes = drawing(for: page).strokes.filter { $0.renderBounds.midY > top }
        return strokes.map(\.renderBounds.maxY).max()
    }

    private func studyDay(_ date: Date) -> Date {
        Calendar.current.startOfDay(for: date.addingTimeInterval(-Double(dayStartHour) * 3600))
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
