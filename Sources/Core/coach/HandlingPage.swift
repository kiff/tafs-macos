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

    /// The most rows a page asks for, and tafs cloud's default.
    static let maxLimit = 50
    static let defaultLimit = 30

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

    /// The route for a page: the first with no cursor, then each `next`, escaped as a query value; `limit` kept to 1–50.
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

    /// The count from a conversation read; nil when tafs cloud sends none, or one that isn't a count.
    static func read(_ body: Data) -> HandlingCount? {
        guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let count = object["handling_count"] as? [String: Any],
              let open = count["open"] as? Int, let needYou = count["need_you"] as? Int,
              open >= 0, needYou >= 0, needYou <= open else { return nil }
        return HandlingCount(open: open, needYou: needYou, line: DoorCase.line(count["line"] as? String))
    }
}
