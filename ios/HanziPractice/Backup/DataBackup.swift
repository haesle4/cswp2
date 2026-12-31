import CoreTransferable
import Foundation
import Observation
import UniformTypeIdentifiers

/// Keeps a copy of the study progress on the iPad, and builds backup files.
///
/// - Progress copy: the Mac's study progress (settings, FSRS cards, every review, every item) is fetched
///   after each grade and at launch, and saved to `Documents/Progress/progress.json`.
/// - Export: one JSON file with the notebook (pages + handwriting) and that progress, for the share sheet.
///
/// Swap point: a different backup format or destination (iCloud, a server) goes here.
@MainActor
@Observable
final class DataBackup {
    /// When the progress copy on this iPad was last updated.
    private(set) var progressSavedAt: Date?
    /// Why the last update failed (e.g. the Mac is off). The previous copy is kept.
    private(set) var progressError: String?

    @ObservationIgnored let progressFile: URL
    @ObservationIgnored private let api: PracticeAPI
    @ObservationIgnored private let notebook: Notebook

    init(api: PracticeAPI, notebook: Notebook, directory: URL) {
        self.api = api
        self.notebook = notebook
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        progressFile = directory.appendingPathComponent("progress.json")
        progressSavedAt = (try? FileManager.default.attributesOfItem(atPath: progressFile.path))?[.modificationDate] as? Date
    }

    /// Fetches the latest progress from the server and saves it. Returns it, or nil if the server can't be reached.
    @discardableResult
    func refreshProgressCopy() async -> Data? {
        do {
            let data = try await api.exportProgress()
            _ = try JSONSerialization.jsonObject(with: data)   // never replace a good copy with junk
            try data.write(to: progressFile, options: .atomic)
            progressSavedAt = Date()
            progressError = nil
            return data
        } catch {
            progressError = error.localizedDescription
            return nil
        }
    }

    var savedProgress: Data? { try? Data(contentsOf: progressFile) }

    /// The backup's contents. Uses fresh progress from the server if it answers, otherwise the copy on the iPad.
    func makeBackup(now: Date = Date()) async throws -> Data {
        let fresh = await refreshProgressCopy()
        let progressData = fresh ?? savedProgress
        let progress = try progressData.map { try JSONDecoder().decode(JSONValue.self, from: $0) }

        var drawings: [String: String] = [:]
        for page in notebook.pages {
            let drawing = notebook.drawing(for: page.id)
            if !drawing.strokes.isEmpty { drawings[page.id.uuidString] = drawing.dataRepresentation().base64EncodedString() }
        }

        let backup = Backup(
            exportedAt: now,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
            notebook: .init(pages: notebook.pages, drawings: drawings),
            progress: progress,
            progressSource: fresh != nil ? "server" : (progressData != nil ? "copy on iPad" : "unavailable"),
            progressSavedAt: progressSavedAt)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }

    /// Writes the backup to a temporary file named like `HanziPractice-backup-2026-12-30-1712.json`.
    func writeBackupFile(now: Date = Date()) async throws -> URL {
        let data = try await makeBackup(now: now)
        let stamp = now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)",
                                            timeZone: .current, calendar: .current))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("HanziPractice-backup-\(stamp).json")
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// The backup file's layout. `format`/`version` let a future import recognise it.
struct Backup: Encodable {
    var format = "hanzi-practice-backup"
    var version = 1
    let exportedAt: Date
    let appVersion: String
    let notebook: NotebookPart
    /// The server's GET /export snapshot: settings, cards, reviews, items.
    let progress: JSONValue?
    /// "server" (fetched just now), "copy on iPad" (the Mac didn't answer), or "unavailable".
    let progressSource: String
    let progressSavedAt: Date?

    struct NotebookPart: Encodable {
        let pages: [NotebookPage]
        /// Page id → the page's handwriting (PencilKit's PKDrawing data, base64).
        let drawings: [String: String]
    }
}

/// Lets ShareLink build the backup file only when the user actually shares it.
struct BackupFile: Transferable {
    let backup: DataBackup

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            SentTransferredFile(try await file.backup.writeBackupFile())
        }
    }
}
