import Foundation

/// Where the notebook lives. Swap point: iCloud, a server, a database. Wire it in AppContainer.
protocol NotebookStore {
    func loadPages() throws -> [NotebookPage]
    func savePages(_ pages: [NotebookPage]) throws
    func loadDrawing(for page: UUID) throws -> Data?
    func saveDrawing(_ data: Data, for page: UUID) throws
}

/// On-device files: `notebook.json` for the pages, `drawings/<page id>.drawing` for the handwriting
/// (PKDrawing's own data format).
struct FileNotebookStore: NotebookStore {
    let directory: URL

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: drawingsDirectory, withIntermediateDirectories: true)
    }

    private var pagesFile: URL { directory.appendingPathComponent("notebook.json") }
    private var drawingsDirectory: URL { directory.appendingPathComponent("drawings", isDirectory: true) }
    private func drawingFile(_ id: UUID) -> URL { drawingsDirectory.appendingPathComponent("\(id.uuidString).drawing") }

    /// A file that can't be read (e.g. an older format) is set aside, not overwritten.
    func loadPages() throws -> [NotebookPage] {
        guard FileManager.default.fileExists(atPath: pagesFile.path) else { return [] }
        do {
            return try Self.decoder.decode([NotebookPage].self, from: Data(contentsOf: pagesFile))
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            try? FileManager.default.moveItem(at: pagesFile,
                                              to: directory.appendingPathComponent("notebook-unreadable-\(stamp).json"))
            throw error
        }
    }

    func savePages(_ pages: [NotebookPage]) throws {
        try Self.encoder.encode(pages).write(to: pagesFile, options: .atomic)
    }

    func loadDrawing(for page: UUID) throws -> Data? {
        let url = drawingFile(page)
        return FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
    }

    func saveDrawing(_ data: Data, for page: UUID) throws {
        try data.write(to: drawingFile(page), options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

/// For previews and tests. Not thread-safe; used from the main actor only.
final class InMemoryNotebookStore: NotebookStore {
    private var pages: [NotebookPage] = []
    private var drawings: [UUID: Data] = [:]

    init(pages: [NotebookPage] = []) { self.pages = pages }

    func loadPages() throws -> [NotebookPage] { pages }
    func savePages(_ pages: [NotebookPage]) throws { self.pages = pages }
    func loadDrawing(for page: UUID) throws -> Data? { drawings[page] }
    func saveDrawing(_ data: Data, for page: UUID) throws { drawings[page] = data }
}
