import Foundation

/// The running list's full page (the owner's yes on its redraw, without search): tafs cloud's groups, Needs you first,
/// then Today, This week and Earlier, read one page at a time as the person scrolls. tafs cloud decides the groups and
/// their titles, in the person's language, so the apps never compute a day or a week and can't group an item apart.
struct HandlingPage: Equatable {
    /// A group, as tafs cloud names it; one it names that this app doesn't know keeps its own title.
    enum Group: Equatable {
        case needYou, today, thisWeek, earlier
        case other(String)

        init(_ word: String) {
            switch word {
            case "need_you": self = .needYou
            case "today": self = .today
            case "this_week": self = .thisWeek
            case "earlier": self = .earlier
            default: self = .other(word)
            }
        }
    }

    /// One group as drawn: its title, tafs cloud's, and its rows, newest first.
    struct Section: Equatable {
        let group: Group
        let title: String
        let rows: [Handling.Row]
    }

    let sections: [Section]
    /// The next page's cursor; nil on the last page.
    let next: String?

    /// The most rows a page asks for, and tafs cloud's default: every list pages at 20 (tafs cloud serves 1–20).
    static let maxLimit = 20
    static let defaultLimit = 20

    /// tafs cloud's page, read leniently: a group with no title or no row it can draw isn't drawn, and a row is read as the
    /// chat's rows are (`Handling.Served`). Nil for a body that isn't a page.
    static func read(_ body: Data) -> HandlingPage? {
        guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let groups = object["groups"] as? [[String: Any]] else { return nil }
        var sections: [Section] = []
        for group in groups {
            guard let word = group["group"] as? String, let title = DoorCase.line(group["title"] as? String),
                  let items = group["items"] as? [Any],
                  let data = try? JSONSerialization.data(withJSONObject: items),
                  let served = try? JSONDecoder().decode([Handling.Served].self, from: data) else { continue }
            let rows = served.compactMap(\.row)
            if !rows.isEmpty { sections.append(Section(group: Group(word), title: title, rows: rows)) }
        }
        let next = (object["next"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return HandlingPage(sections: sections, next: next)
    }

    /// The route for a page: the first with no cursor, then each `next`, escaped as a query value; `limit` kept to 1–20.
    static func path(taf: String, cursor: String?, limit: Int = defaultLimit) -> String {
        let limit = min(max(limit, 1), maxLimit)
        let at = cursor.map { "cursor=\(KindPicks.escapedQuery($0))&" } ?? ""
        return "/v1/tafs/\(CloudClient.escaped(taf))/handling?\(at)limit=\(limit)"
    }

    /// This page with `later` after it: a group that goes on continues in place, and an item already shown isn't drawn
    /// twice (the first place it showed stays). The cursor is the later page's.
    func appending(_ later: HandlingPage) -> HandlingPage {
        var shown = Set(sections.flatMap { $0.rows.map(\.item) })
        var all = sections
        for section in later.sections {
            let rows = section.rows.filter { shown.insert($0.item).inserted }
            guard !rows.isEmpty else { continue }
            if let last = all.last, last.group == section.group {
                all[all.count - 1] = Section(group: last.group, title: last.title, rows: last.rows + rows)
            } else {
                all.append(Section(group: section.group, title: section.title, rows: rows))
            }
        }
        return HandlingPage(sections: all, next: later.next)
    }
}

/// The chat's count for its one line ("Handling 11 · 2 need you"): tafs cloud's `handling_count`, so the line never
/// depends on the rows the chat holds.
struct HandlingCount: Equatable {
    let open: Int
    let needYou: Int
    /// The line as tafs cloud writes it whole ("Handling 11 · 2 need you"), plurals and the join done once for every app;
    /// nil when it sends none.
    var line: String? = nil

    /// The count from a conversation read; nil when tafs cloud sends none, or one that isn't a count. Read with the
    /// decoder, not JSONSerialization, so a `true` is never a count of one on any platform.
    static func read(_ body: Data) -> HandlingCount? {
        struct Body: Decodable {
            let count: Lenient?
            enum CodingKeys: String, CodingKey { case count = "handling_count" }
        }
        return ((try? JSONDecoder().decode(Body.self, from: body))?.count)?.value
    }

    /// `handling_count` read leniently: whole numbers only, need-you no more than open; else nil, never a failed read.
    struct Lenient: Decodable {
        let value: HandlingCount?
        enum CodingKeys: String, CodingKey { case open, needYou = "need_you", line }
        init(from decoder: Decoder) throws {
            guard let c = try? decoder.container(keyedBy: CodingKeys.self),
                  let open = try? c.decode(Int.self, forKey: .open), let needYou = try? c.decode(Int.self, forKey: .needYou),
                  open >= 0, needYou >= 0, needYou <= open else { value = nil; return }
            value = HandlingCount(open: open, needYou: needYou,
                                  line: DoorCase.line((try? c.decodeIfPresent(String.self, forKey: .line)) ?? nil))
        }
    }
}

extension CloudClient {
    /// One page of a taf's running list (`GET /v1/tafs/{id}/handling`): the first with no cursor, then each `next`. A body
    /// that isn't a page is unreadable, never an empty list.
    func handlingPage(_ taf: String, cursor: String? = nil) async throws -> HandlingPage {
        let body = try await read(HandlingPage.path(taf: taf, cursor: cursor), saying: true)
        guard let page = HandlingPage.read(body) else { throw KIFFError.unreadable }
        return page
    }
}

/// The full page as the person scrolls it: the first page, then each next one joined in place (`appending`). A page that
/// can't be read says why with Try again, the first or a later one, and keeps what was shown; a read already under way
/// isn't asked twice.
struct HandlingPaging: Equatable {
    private(set) var page: HandlingPage?
    /// Why the last read failed, in the shared words; nil after a read that worked.
    private(set) var problem: String?
    private(set) var loading = false

    /// Whether a next page is there to ask for: the last read gave a cursor, and none is under way.
    var canGoOn: Bool { !loading && (page == nil || page?.next != nil) }

    /// The cursor the next read asks with: none for the first page. Nil when there's nothing to ask (`canGoOn`).
    mutating func begin() -> String?? {
        guard canGoOn else { return nil }
        loading = true
        return .some(page?.next)
    }

    mutating func finish(_ read: Result<HandlingPage, Error>, why: (Error) -> String) {
        loading = false
        switch read {
        case .success(let later):
            page = page.map { $0.appending(later) } ?? later
            problem = nil
        case .failure(let error):
            problem = why(error)
        }
    }

    static func == (a: HandlingPaging, b: HandlingPaging) -> Bool {
        a.page == b.page && a.problem == b.problem && a.loading == b.loading
    }
}
