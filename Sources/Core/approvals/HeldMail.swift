import Foundation

/// A held mail send as it will leave (kiff/tafs `docs/approvals.md`, the held mail card), as the iPad's `HeldMail`: KIFF's
/// `mail` on the hold, read from the call's own arguments. Every line is KIFF's as sent: To, Cc, Bcc and From whole, the
/// subject on one line, the body with its breaks (HTML shown as written, never rendered), and each file as the taf's own
/// label beside the file it actually sends. Read strictly: a mail that doesn't read is none, and the hold is then only
/// refused (`HeldCall.partlyRead`), never approved here.
struct HeldMail: Decodable, Equatable {
    struct Attachment: Equatable {
        /// The taf's own label for the file: drawn as the taf's, never as a checked file.
        let name: String
        /// The file the mail app actually attaches (`s3key`), as written.
        let file: String
        let size: Int?
    }
    var to: [String] = []
    var cc: [String] = []
    var bcc: [String] = []
    var from: String?
    var subject: String?
    var body = ""
    /// `html` is shown as written, never rendered.
    var html = false
    var attachments: [Attachment] = []
    var reply = false
    var draft = false
    var signature = false

    /// A file as KIFF names it: `name` and `s3key` both required, `size` a count (a number or a string of digits).
    private struct File: Decodable {
        let name: String
        let s3key: String
        let size: Int?
        enum CodingKeys: String, CodingKey { case name, s3key, size }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            s3key = try c.decode(String.self, forKey: .s3key)
            let count: Int?
            if let n = try? c.decodeIfPresent(Int.self, forKey: .size) { count = n }
            else if let s = try c.decodeIfPresent(String.self, forKey: .size) { count = Int(s) ?? -1 }
            else { count = nil }
            if let count, count < 0 { throw DecodingError.dataCorruptedError(forKey: .size, in: c, debugDescription: "a size that isn't a count") }
            size = count
        }
    }

    enum CodingKeys: String, CodingKey { case to, cc, bcc, from, subject, body, format, attachments, reply, draft, signature }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func shown(_ s: String) -> String { HeldArguments.visible(s).trimmingCharacters(in: .whitespacesAndNewlines) }
        func list(_ k: CodingKeys) throws -> [String] { try (c.decodeIfPresent([String].self, forKey: k) ?? []).map(shown) }
        to = try list(.to)
        guard !to.isEmpty, !to.contains(where: \.isEmpty) else {
            throw DecodingError.dataCorruptedError(forKey: .to, in: c, debugDescription: "a mail with no To")
        }
        cc = try list(.cc)
        bcc = try list(.bcc)
        from = try c.decodeIfPresent(String.self, forKey: .from).map(shown)
        // One line: its breaks become spaces before anything else is taken out.
        subject = try c.decodeIfPresent(String.self, forKey: .subject).map {
            shown($0.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " "))
        }
        // The body keeps its line breaks; every other control character becomes a space and direction marks go.
        body = Self.visibleLines(try c.decode(String.self, forKey: .body))
        html = try c.decodeIfPresent(String.self, forKey: .format) == "html"
        attachments = try (c.decodeIfPresent([File].self, forKey: .attachments) ?? []).map {
            guard !shown($0.name).isEmpty, !shown($0.s3key).isEmpty else {
                throw DecodingError.dataCorruptedError(forKey: .attachments, in: c, debugDescription: "a file with no name, or no file")
            }
            return Attachment(name: shown($0.name), file: shown($0.s3key), size: $0.size)
        }
        reply = try c.decodeIfPresent(Bool.self, forKey: .reply) ?? false
        draft = try c.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        signature = try c.decodeIfPresent(Bool.self, forKey: .signature) ?? false
    }

    /// `HeldArguments.visible`, keeping the text's line breaks ("\r\n" and "\r" are one break), as the iPad's `visibleLines`.
    static func visibleLines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map { HeldArguments.visible(String($0)) }.joined(separator: "\n")
    }
}
