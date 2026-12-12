import Foundation

/// Export my chats (kiff/tafs#424), as the iPad's: the person's own chats, trials and notes,
/// for their rights of access and portability, as two files, `tafs-chats.json` and
/// `tafs-chats.txt`.
enum ChatsExport {
    /// Splits tafs cloud's export into its two files, as the iPad's `splitExport`: its
    /// `readable` text, and the rest as JSON. An answer that isn't an object isn't an export.
    static func split(_ data: Data) throws -> (json: Data, text: String) {
        guard var body = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw KIFFError.unreadable }
        let text = body.removeValue(forKey: "readable") as? String ?? ""
        let json = try JSONSerialization.data(withJSONObject: body, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return (json, text)
    }

    /// Where the two files are written: removed at sign-out, so a person's chats never stay
    /// on the Mac after them, and replaced at each export.
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("export", isDirectory: true)

    /// Writes the two files, replacing the last export's.
    static func write(_ export: (json: Data, text: String), in folder: URL = folder) throws -> [URL] {
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let json = folder.appendingPathComponent("tafs-chats.json"), text = folder.appendingPathComponent("tafs-chats.txt")
        try export.json.write(to: json)
        try Data(export.text.utf8).write(to: text)
        return [json, text]
    }

    /// A refused export: tafs cloud's answer, with its own line where it sends one (`line`, else `words`).
    struct Refused: Error, Equatable {
        let status: Int
        let line: String?

        init(status: Int, body: Data) {
            struct Body: Decodable { let line: String?; let words: String? }
            let read = try? JSONDecoder().decode(Body.self, from: body)
            self.status = status
            let said = (read?.line ?? read?.words)?.trimmingCharacters(in: .whitespacesAndNewlines)
            line = said?.isEmpty == false ? said : nil
        }
    }

    /// Why the chats weren't exported, as the person reads it (as Android's `ErrorWords.of` and Windows'): a refusal's own line
    /// as tafs cloud wrote it (it says what happened), else what its status means after "Your chats weren't exported." (a 5xx
    /// is ours, a 401 is a sign-in), and "check your connection" only when no answer came.
    static func why(_ error: Error, words: Words) -> String {
        switch error {
        case let refused as Refused:
            if let line = refused.line { return line }
            return words("export.not_exported", ["why": words(StepRefusal.plainKey(status: refused.status))])
        case KIFFError.unreadable:
            return words("export.not_exported", ["why": words("error.ours")])
        default:
            return words("connect.chats_were_not_exported_check")
        }
    }

    static func removeFiles(in folder: URL = folder) {
        try? FileManager.default.removeItem(at: folder)
    }
}

extension CloudClient {
    /// The person's own chats, as tafs cloud exports them (`GET /v1/me/chats/export`).
    func exportChats() async throws -> (json: Data, text: String) {
        let request = HTTPRequest(method: "GET", path: "/v1/me/chats/export", headers: [
            "Authorization": "Bearer \(session.accessToken)", "Accept": "application/json",
            "Accept-Language": language, "User-Agent": "tafs-macos", "X-Tafs-App": CloudClient.app(),
        ])
        let (status, body) = try await transport.send(request)
        guard (200..<300).contains(status) else { throw ChatsExport.Refused(status: status, body: body) }
        return try ChatsExport.split(body)
    }
}
