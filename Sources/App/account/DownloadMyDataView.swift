import AppKit
import SwiftUI

/// Download my data (kiff/tafs `design/download-my-data-mockup`, frame 1), as the iPhone's `AppModel+DataExport`: the
/// row reads the state, a click starts it with this Mac's device-key proofs for planque's part, a preparing download is
/// read again while the row shows, and Save or Share fetch a fresh one-minute link and stream the .zip to a file (never
/// into memory: it can be hundreds of MB).
@MainActor
final class DataExportModel: ObservableObject {
    /// Whether tafs cloud answered Download my data at all (`GET /v1/me/data-export` not 404); else Export my chats shows.
    @Published private(set) var on = false
    /// The download as tafs cloud keeps it; nil until read.
    @Published private(set) var state: DataExport?
    @Published private(set) var starting = false
    @Published private(set) var fetching = false
    /// Why the last start or fetch didn't happen; nil after one that did.
    @Published private(set) var why: String?
    /// The zip to offer in the share menu now: the menu opens for it, then this is cleared.
    @Published var sharing: [URL]?

    /// How often a preparing download is read again while its row is on screen.
    nonisolated static let poll: UInt64 = 5_000_000_000
    /// This model's own, for tests that can't wait five seconds a read.
    var pollEvery: UInt64 = DataExportModel.poll
    /// The line a refused read put under the row, so a later good read takes only that one away.
    private var refusedLine: String?

    /// The session for the zip: it follows no redirect, so it never leaves the one https link tafs cloud gave.
    nonisolated static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    private let cloud: CloudClient
    /// This Mac's device-key proofs for planque's export reads, the account's too when asked; nil when planque can't be
    /// signed for (the zip's README then says planque's part is missing).
    private let proofs: (_ account: Bool) async -> (mine: String, account: String?)?
    /// Whether this person also gets the account's part (KIFF's `account.export`): set once the account is read.
    var exportsAccount: () -> Bool = { false }
    /// Whether this session only views (KIFF's `approval_mode: view`): it signs nothing for KIFF's export.
    var viewOnly: () -> Bool = { true }
    /// The device key's `KIFF-Device-Signature` for a request, with no prompt (`AccountClient.sign`); nil with no key.
    var signRequest: ((HTTPRequest) throws -> String)?
    /// Where the zip waits for the share menu: inside Export my chats' folder, which every session change removes.
    let folder: URL
    /// How the zip is fetched to a temporary file; tests stand in for it.
    var download: (URL) async throws -> (URL, URLResponse) = { url in
        let (file, response) = try await DataExportModel.session.download(from: url)
        return (file, response)
    }
    /// The session this model belongs to has ended (signed out, or another account): nothing it still fetches is kept.
    private(set) var ended = false

    init(cloud: CloudClient, proofs: @escaping (_ account: Bool) async -> (mine: String, account: String?)?,
         folder: URL = ChatsExport.folder.appendingPathComponent("data", isDirectory: true)) {
        self.cloud = cloud
        self.proofs = proofs
        self.folder = folder
    }

    /// Reads the state. A failed read keeps what was shown. A read tafs cloud refused for the session or the right (401,
    /// 403) is answered: the session ended elsewhere, or the right was taken, so reading again with it says nothing new.
    /// The refusal is its words, if tafs cloud gave any, and its status (a read's GET refuses as `KIFFError.refused`, with
    /// no words; a start's POST as `CloudRefusal`).
    @discardableResult
    func load() async -> (status: Int, words: String?)? {
        guard !ended else { return nil }
        do {
            let read = try await cloud.dataExport()
            guard !ended else { return nil }
            on = read != nil
            state = read
            return nil
        } catch {
            guard !ended else { return nil }
            let refused: (status: Int, words: String?)?
            if case KIFFError.refused(status: let status, code: _) = error { refused = (status, nil) }
            else if let r = error as? CloudRefusal { refused = (r.status, r.words) } else { refused = nil }
            guard let refused, refused.status == 401 || refused.status == 403 else { return nil }
            return refused
        }
    }

    /// The click: planque's proofs signed by the device key, then tafs cloud starts it, or answers the one already
    /// preparing.
    func start(words: Words) async {
        guard !starting, !ended else { return }
        starting = true
        why = nil
        defer { starting = false }
        let signed = await proofs(exportsAccount())
        let kiff = DataExport.kiffExportSignature(admin: exportsAccount(), viewOnly: viewOnly(), sign: signRequest)
        // Signed out while the proofs were made: nothing is started for the person before.
        guard !ended else { return }
        do {
            let started = try await cloud.startDataExport(mine: signed?.mine, account: signed?.account, kiff: kiff)
            guard !ended else { return }
            on = started != nil
            state = started
        } catch {
            guard !ended else { return }
            if let refused = error as? CloudRefusal { why = refused.words ?? words.line(DataExport.refusedKey(status: refused.status)); return }
            if let key = DataExport.startFailedKey(error) { why = words.line(key); return }
            // A timeout or a connection lost midway: the start may have reached tafs cloud. Its state read again says;
            // preparing shows as preparing, and otherwise it didn't reach the server.
            await load()
            guard !ended else { return }
            if state?.status != .preparing { why = words.line("error.offline") }
        }
    }

    /// While the row shows a preparing download, it's read again every few seconds until it's ready or failed. A read
    /// tafs cloud refuses stops it, with the why under the row ("You're signed out. Sign in again."), as on the iPhone,
    /// Linux and Windows; a read that only failed keeps reading.
    func follow(words: Words) async {
        while state?.status == .preparing, !Task.isCancelled, !ended {
            try? await Task.sleep(nanoseconds: pollEvery)
            guard !Task.isCancelled else { return }
            if let refused = await load() {
                let line = refused.words ?? words.line(DataExport.refusedKey(status: refused.status))
                why = line
                refusedLine = line
                return
            }
            // A good read clears the refusal's line, never a start's or a save's (as Android's).
            if let shown = refusedLine, why == shown { why = nil; refusedLine = nil }
        }
    }

    /// The zip at `place`: a fresh link read first (each lasts a minute), then downloaded and moved there. Nothing stays
    /// in a temporary file. False, with the why, when it can't be had now.
    @discardableResult
    func fetch(to place: URL, words: Words) async -> Bool {
        await fetch(toPlace: { _ in place }, words: words) != nil
    }

    /// The same, with the place chosen from the fresh read (Share names the zip for the day of the click it reads).
    /// The place the zip went, or nil.
    func fetch(toPlace placeFor: (DataExport) -> URL, words: Words) async -> URL? {
        guard !fetching, !ended else { return nil }
        fetching = true
        why = nil
        defer { fetching = false }
        // The link comes only from a read made at this click: one that fails says why, and the earlier read's link, which
        // may have run out or be for a session tafs cloud now refuses, is never fetched (as the iPhone, Linux and Windows).
        do {
            let fresh = try await cloud.dataExport()
            guard !ended else { return nil }
            on = fresh != nil
            state = fresh
        } catch {
            guard !ended else { return nil }
            why = words.line(DataExport.tapFailedKey(error))
            if let refused = error as? CloudRefusal, let said = refused.words { why = said }
            return nil
        }
        guard let read = state, let link = read.url else {
            // Made, then gone (24 hours passed, or deleted): no longer kept, never "couldn't be prepared".
            why = words.line(state?.status == DataExport.Status.none ? "export.download_gone" : "export.download_failed")
            return nil
        }
        let place = placeFor(read)
        // The download: a throw (no connection) or anything but 200 (a link run out) is a download that stopped. It was
        // prepared, so never "couldn't be prepared".
        let file: URL
        do {
            let (came, response) = try await download(link)
            // Signed out while it came, or not the zip: it's deleted, never kept or shown after.
            guard !ended, (response as? HTTPURLResponse)?.statusCode == 200 else {
                try? FileManager.default.removeItem(at: came)
                if !ended { why = words.line("export.download_stopped") }
                return nil
            }
            file = came
        } catch {
            if !ended { why = words.line("export.download_stopped") }
            return nil
        }
        // The zip is here: put at its place, or deleted, never left in a temporary file. A failed move is this Mac's.
        do {
            try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: place)
            try FileManager.default.moveItem(at: file, to: place)
            return place
        } catch {
            try? FileManager.default.removeItem(at: file)
            if !ended { why = words.line("export.download_not_saved", ["device": "Mac"]) }
            return nil
        }
    }

    /// Share: the zip into the session's folder, named for the day, then the share menu.
    func share(words: Words) async {
        let folder = self.folder
        if let place = await fetch(toPlace: { folder.appendingPathComponent(DataExport.fileName($0.at)) }, words: words), !ended {
            sharing = [place]
        }
    }

    /// The session ended: nothing more is fetched or shown, and the zip waiting for the share menu goes.
    func end() {
        ended = true
        on = false
        state = nil
        sharing = nil
        ChatsExport.removeFiles(in: folder)
    }
}

/// Refuses every redirect: the download comes from the one link tafs cloud gave, or not at all.
final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// The row, as the iPhone's `DownloadMyDataSection`: its title and what it carries, then its state. A click starts it;
/// it says it's preparing, and the person can leave; ready, it gives its size with Save and Share.
struct DownloadMyDataRow: View {
    @Environment(\.words) private var words
    @ObservedObject var model: DataExportModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: words.line("export.download_row")).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
                Text(verbatim: words.line("export.download_about")).font(.system(size: 13)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .padding(.top, 12)
            state
            if let why = model.why {
                Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("download-why")
            }
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SharePicker(files: $model.sharing))
        .task(id: model.state?.status) { await model.follow(words: words) }
    }

    @ViewBuilder private var state: some View {
        switch model.state?.status ?? DataExport.Status.none {
        case .preparing:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(verbatim: words.line("export.download_preparing")).font(.system(size: 14)).foregroundColor(Theme.dim)
            }
            .accessibilityIdentifier("download-preparing")
            Text(verbatim: words.line("export.download_leave")).font(.system(size: 13)).foregroundColor(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
        case .ready:
            Text(verbatim: words.line("export.download_ready", ["size": Self.size(model.state?.size)]))
                .font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ok)
                .accessibilityIdentifier("download-ready")
            HStack(spacing: 16) {
                Button(words.line("common.save")) { save() }.accessibilityIdentifier("download-save")
                Button(words.line("files.share")) { Task { await model.share(words: words) } }.accessibilityIdentifier("download-share")
                if model.fetching { ProgressView().controlSize(.small) }
            }
            .disabled(model.fetching)
            Text(verbatim: words.line("export.download_kept")).font(.system(size: 13)).foregroundColor(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
        case .failed:
            Text(verbatim: words.line("export.download_failed")).font(.system(size: 13)).foregroundColor(Theme.no)
                .accessibilityIdentifier("download-failed")
            Button(words.line("common.try_again")) { Task { await model.start(words: words) } }.disabled(model.starting)
        case .none:
            Button { Task { await model.start(words: words) } } label: {
                HStack(spacing: 10) {
                    if model.starting { ProgressView().controlSize(.small) }
                    Text(verbatim: words.line("export.download_row")).foregroundColor(Theme.amberText)
                }
            }
            .buttonStyle(.plain)
            .disabled(model.starting)
            .accessibilityIdentifier("download-my-data")
        }
    }

    /// Save: where to, as the person picks, named for the day; then the zip, straight there.
    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = DataExport.fileName(model.state?.at)
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.fetch(to: url, words: words) }
    }

    /// The zip's size as the system writes a file's (e.g. "12.4 MB"); empty when tafs cloud didn't say.
    static func size(_ bytes: Int?) -> String {
        guard let bytes else { return "" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

/// The account's data row: Download my data where tafs cloud offers it, else Export my chats as before, with its line.
struct YourDataRows: View {
    @Environment(\.words) private var words
    @ObservedObject var download: DataExportModel
    @ObservedObject var exportChats: ExportChatsModel

    var body: some View {
        Group {
            if download.on {
                AccountGroup(nil) { DownloadMyDataRow(model: download) }
            } else {
                AccountGroup(nil) { ExportChatsRow(model: exportChats) }
                AccountRow.footer(words.line("export.own_chats_each_taf_coach"))
            }
        }
        .task { await download.load() }
    }
}
