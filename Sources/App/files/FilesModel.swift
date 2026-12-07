import AppKit
import SwiftUI

/// The account's files on screen, as the iPad's `FilesModel`: read, opened, saved, shared and deleted. Its start is read
/// when it opens. Its bytes are read only when Download asks (straight to where the person picks), or, as the iPad's
/// `FileCopy`, into a private copy while the file is open: for the system's preview of a type with no text start, and
/// for Share. That copy goes when the file closes.
@MainActor
final class FilesModel: ObservableObject {
    enum State: Equatable {
        case loading
        case loaded([DeliveredFile])
        case failed
    }

    /// What an open file draws above its buttons.
    enum PreviewRead: Equatable {
        /// tafs cloud's cleaned start, drawn as plain text.
        case text(FilePreviewText)
        /// The bytes on this Mac, drawn by the system: only for a type that has no text start, as the iPad's `.copy`.
        case copy(URL)
        /// tafs cloud answered a text type with no start: no preview is drawn, and no bytes read. Its details, Download,
        /// Share and Delete stay.
        case noPreview
        /// tafs cloud couldn't be reached for a type that has a text start: the "couldn't reach" line.
        case unreachable
    }

    @Published private(set) var state: State = .loading
    @Published private(set) var previews: [String: PreviewRead] = [:]
    /// What the last Download or Delete now said, by the file it was for.
    @Published private(set) var notes: [String: String] = [:]
    @Published private(set) var deleting: Set<String> = []
    /// The files open now: a start that answers after its file closed isn't kept.
    private var open: Set<String> = []
    /// The open files' private copies, by file: for the system's preview and for Share. Each goes when its file closes.
    private var copies: [String: URL] = [:]
    /// Where the copies are, one folder a file, under this app's own caches: never kept past the file's screen.
    nonisolated static let copiesFolder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("tafs-file-copies", isDirectory: true)

    private let readAll: () async throws -> [DeliveredFile]
    private let readPreview: (String) async throws -> FilePreviewText?
    private let readDownload: (String) async throws -> URL
    private let deleteOne: (String) async throws -> Void
    /// Reads a download URL's bytes, with no token and no redirect (`FileBytes`).
    private let fetch: (URL) async throws -> Data

    init(readAll: @escaping () async throws -> [DeliveredFile], readPreview: @escaping (String) async throws -> FilePreviewText?,
         readDownload: @escaping (String) async throws -> URL, delete: @escaping (String) async throws -> Void,
         fetch: @escaping (URL) async throws -> Data = FileBytes.fetch) {
        self.readAll = readAll
        self.readPreview = readPreview
        self.readDownload = readDownload
        self.deleteOne = delete
        self.fetch = fetch
    }

    convenience init(cloud: CloudClient) {
        self.init(readAll: { try await cloud.allFiles() }, readPreview: { try await cloud.filePreview($0) },
                  readDownload: { try await cloud.fileDownload($0) }, delete: { try await cloud.deleteFile($0) })
    }

    /// The files, newest first; a failed read says so, and keeps nothing it had.
    func load() async {
        do {
            state = .loaded(FilesGrouping.newestFirst(try await readAll()))
        } catch {
            state = .failed
        }
    }

    /// The files of one taf, from what was read.
    func files(taf: String? = nil) -> [DeliveredFile] {
        guard case .loaded(let all) = state else { return [] }
        return all.filter { taf == nil || $0.tafID == taf }
    }

    /// A file's start, once per opening: tafs cloud's when it gives one. A text type it couldn't reach says so; any other
    /// type with no start draws none.
    func preview(_ file: DeliveredFile) async {
        open.insert(file.id)
        guard previews[file.id] == nil else { return }
        let text = FileText.textTypes.contains(file.type.uppercased())
        var read: PreviewRead
        do {
            read = try await readPreview(file.id).map(PreviewRead.text) ?? .noPreview
        } catch {
            read = text ? .unreachable : .noPreview
        }
        // A type with no text start, as the iPad's `readPreview`: its bytes, for the system to draw. A text type's raw
        // bytes are never drawn in its cleaned start's place.
        if read == .noPreview, !text {
            do { read = .copy(try await localCopy(of: file)) } catch { read = .unreachable }
        }
        // Closed while it was read: its start isn't kept.
        guard open.contains(file.id) else { return }
        previews[file.id] = read
    }

    /// The file left the screen: its start isn't kept.
    func close(_ file: DeliveredFile) {
        open.remove(file.id)
        previews[file.id] = nil
        notes[file.id] = nil
        removeCopy(file.id)
    }

    /// The file's own bytes in a private copy while it's open, as the iPad's `localCopy(of:)`: read once, with no token
    /// and no redirect, named as the file is, in a folder of its own.
    func localCopy(of file: DeliveredFile) async throws -> URL {
        if let copy = copies[file.id], FileManager.default.fileExists(atPath: copy.path) { return copy }
        let data = try await fetch(try await readDownload(file.id))
        guard let folder = LocalName.file(file.id, in: Self.copiesFolder, fallback: "file"),
              let copy = LocalName.file(file.name, in: folder) else { throw KIFFError.unreadable }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: copy, options: .atomic)
        // Closed while it was read: no copy is left.
        guard open.contains(file.id) else {
            try? FileManager.default.removeItem(at: folder)
            throw CancellationError()
        }
        copies[file.id] = copy
        return copy
    }

    /// Share: the file itself, from its private copy, read only now. Nil, with the iPad's words, when it couldn't be.
    func shareCopy(of file: DeliveredFile) async -> URL? {
        notes[file.id] = nil
        do {
            return try await localCopy(of: file)
        } catch is CancellationError {
            return nil
        } catch {
            notes[file.id] = Words.app("error.offline")
            return nil
        }
    }

    /// Every private copy, open or not: at launch (what a quit or a crash left) and at sign-out.
    nonisolated static func clearCopies() {
        try? FileManager.default.removeItem(at: copiesFolder)
    }

    private func removeCopy(_ id: String) {
        guard let copy = copies.removeValue(forKey: id) else { return }
        try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
    }

    /// Download: the file's own bytes, read only now, written straight to where the person picked. Nothing else is
    /// written anywhere.
    func download(_ file: DeliveredFile, to destination: URL) async { await download(id: file.id, to: destination) }

    /// The same, by the file's id alone: a run's result kept as a file, from the taf's chat (`TafResultCard`).
    func download(id: String, to destination: URL) async {
        notes[id] = nil
        do {
            let data = try await fetch(try await readDownload(id))
            try data.write(to: destination, options: .atomic)
            notes[id] = Words.app("files.saved")
        } catch {
            // As the iPad says it: a refused or expired download (403), a redirect refused, a URL that isn't https, or
            // no network all read as not reaching the server. Never a bare status.
            notes[id] = Words.app("error.offline")
        }
    }

    /// Delete now, for everyone: gone from the list only once tafs cloud has deleted it.
    func delete(_ file: DeliveredFile) async -> Bool {
        guard deleting.insert(file.id).inserted else { return false }
        defer { deleting.remove(file.id) }
        do {
            try await deleteOne(file.id)
        } catch let refused as CloudRefusal where refused.status == 404 {
            // Already gone (deleted elsewhere, or past its 30 days): it leaves the list as a delete would.
        } catch {
            notes[file.id] = Words.app("error.offline")
            return false
        }
        if case .loaded(let all) = state { state = .loaded(all.filter { $0.id != file.id }) }
        previews[file.id] = nil
        notes[file.id] = nil
        removeCopy(file.id)
        return true
    }
}

/// A download URL's bytes, read with no token, no cookie, no cache and no redirect: the URL alone, as tafs cloud gave it
/// for a minute (`FileDownload.url` checked it is https with no user in it).
enum FileBytes {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func fetch(_ url: URL) async throws -> Data {
        guard FileDownload.url(url.absoluteString) != nil else { throw KIFFError.unreadable }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw KIFFError.refused(status: (response as? HTTPURLResponse)?.statusCode ?? 0, code: "")
        }
        return data
    }
}
