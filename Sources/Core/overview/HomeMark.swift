import Foundation

/// Whether anything changed since the Home this window holds: a taf made, renamed or removed on the phone, a card answered
/// there (kiff/tafs `docs/api.md`, `GET /v1/home/changed`). A Mac gets no push, so with its minute's read, while its window is
/// in front, it asks tafs cloud for one small mark, and reads Home again only where the mark is another one than Home's own
/// answer carried, as Windows' `HomeMark`. The mark says that something changed and never what, and is only ever compared.
struct HomeMark: Equatable {
    static let path = "/v1/home/changed"

    /// The mark of the Home this window holds; nil before Home was read, or where Home gave none.
    private(set) var held: String?

    /// Whether there's a mark to compare with. Without one, Home is read as before.
    var asks: Bool { held != nil }

    /// Home was read: its mark is from before its own reads, so what changed during them shows at the next look.
    mutating func took(_ page: Home.Page) { held = page.changed }

    /// Another session's Home isn't this one's.
    mutating func forget() { held = nil }

    /// Whether Home is read again: the mark asked for when `then` was held is another one, and no Home was read since. An
    /// answer that didn't read (a 503 `changed_unread`, another shape, none) isn't the same mark, nor another: nothing is read
    /// on it, and the next minute asks again.
    func moved(then: String?, answer: Data?) -> Bool {
        guard let then, then == held, let read = Self.mark(answer) else { return false }
        return read != held
    }

    /// The mark an answer carries (`{"changed": "…"}`), or none.
    static func mark(_ answer: Data?) -> String? {
        guard let answer, let object = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any],
              let mark = object["changed"] as? String, !mark.isEmpty else { return nil }
        return mark
    }
}

extension CloudClient {
    /// tafs cloud's mark of what changed for this person, as it answers it; read only to compare (`HomeMark`).
    func homeChanged() async throws -> Data { try await read(HomeMark.path) }
}
