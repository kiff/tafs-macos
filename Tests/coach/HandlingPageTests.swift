import Foundation

/// tafs cloud's full page for the running list (`GET /v1/tafs/{id}/handling`), as the owner said yes to it: Needs you first,
/// then Today, This week and Earlier, one page at a time.
private let page = #"""
{"groups":[
 {"group":"need_you","title":"Needs you","items":[{"item":"c_42","kind":"case","state":"waiting_on_you","line":"Needs you","since":"2026-12-15T08:05:00Z","door":"Email"}]},
 {"group":"today","title":"Today","items":[{"item":"c_44","kind":"case","state":"working","line":"Working on it","since":"2026-12-15T10:30:00Z","door":"Email"},
                                           {"item":"r_7","kind":"run","state":"working","line":"Working on it","since":"2026-12-15T07:00:00Z"}]},
 {"group":"this_week","title":"This week","items":[{"item":"c_37","kind":"case","state":"working","line":"Working on it","since":"2026-12-13T11:02:00Z","door":"Email"}]}],
 "next":"k_2"}
"""#

/// `value`, or a failure when it's nil.
private func require<T>(_ value: T?) throws -> T {
    guard let value else { throw KIFFError.unreadable }
    return value
}

let coachHandlingPageTests: [Test] = [
    Test("the page reads tafs cloud's groups in order, with their titles and rows, and the next page's cursor") {
        let read = try require(HandlingPage.read(Data(page.utf8)))
        try expectEqual(read.sections.map(\.group), [.needYou, .today, .thisWeek])
        try expectEqual(read.sections.map(\.title), ["Needs you", "Today", "This week"])
        try expectEqual(read.sections.map { $0.rows.map(\.item) }, [["c_42"], ["c_44", "r_7"], ["c_37"]])
        try expectEqual(read.sections[1].rows[1].kind, .run)
        try expectEqual(read.next, "k_2")
        try expect(HandlingPage.read(Data(#"{"groups":[]}"#.utf8))?.next == nil, "the last page has no cursor")
    },
    Test("read leniently: a group with no title or no rows isn't drawn, an unknown group keeps its own title, a bad row is left out") {
        let body = #"{"groups":[{"group":"today","title":"","items":[{"item":"a","kind":"case","line":"x"}]},{"group":"soon","title":"Soon","items":[{"item":"b","kind":"case","line":"x"},{"kind":"case","line":"no id"}]},{"group":"earlier","title":"Earlier","items":[]}]}"#
        let read = try require(HandlingPage.read(Data(body.utf8)))
        try expectEqual(read.sections.map(\.title), ["Soon"])
        try expectEqual(read.sections[0].group, .other("soon"))
        try expectEqual(read.sections[0].rows.map(\.item), ["b"])
        try expect(HandlingPage.read(Data("[]".utf8)) == nil, "not tafs cloud's page")
    },
    Test("the next page is asked with its cursor escaped and a limit from 1 to 50") {
        try expectEqual(HandlingPage.path(taf: "t_1", cursor: nil), "/v1/tafs/t_1/handling?limit=30")
        try expectEqual(HandlingPage.path(taf: "t_1", cursor: "a+b/c=", limit: 80), "/v1/tafs/t_1/handling?cursor=a%2Bb%2Fc%3D&limit=50")
        try expectEqual(HandlingPage.path(taf: "t/1", cursor: nil, limit: 0), "/v1/tafs/t%2F1/handling?limit=1")
    },
    Test("a later page joins the one shown: the same group continues, an item already shown isn't drawn twice") {
        let first = try require(HandlingPage.read(Data(page.utf8)))
        let more = try require(HandlingPage.read(Data(#"{"groups":[{"group":"this_week","title":"This week","items":[{"item":"c_37","kind":"case","line":"x"},{"item":"c_31","kind":"case","line":"Waiting for them"}]},{"group":"earlier","title":"Earlier","items":[{"item":"c_12","kind":"case","line":"x"}]}]}"#.utf8)))
        let both = first.appending(more)
        try expectEqual(both.sections.map(\.title), ["Needs you", "Today", "This week", "Earlier"])
        try expectEqual(both.sections[2].rows.map(\.item), ["c_37", "c_31"])
        try expect(both.next == nil, "the later page's cursor, none past the last")
    },
    Test("a row opens what tafs cloud names: a case, or a run on Activity; an open it doesn't send, or another taf's, opens nothing") {
        let body = #"{"groups":[{"group":"today","title":"Today","items":[{"item":"c_1","kind":"case","line":"x","open":{"screen":"case","taf":"t_1","case":"c_1"}},{"item":"r_1","kind":"run","line":"x","open":{"screen":"activity","taf":"t_1","run":"r_1"}},{"item":"c_2","kind":"case","line":"x","open":{"screen":"settings","taf":"t_1"}},{"item":"c_3","kind":"case","line":"x"}]}]}"#
        let rows = try require(HandlingPage.read(Data(body.utf8))).sections[0].rows
        try expectEqual(rows.map(\.open), [.caseItem(taf: "t_1", id: "c_1"), .run(taf: "t_1", id: "r_1"), nil, nil])
        try expectEqual(rows[0].open?.opens(in: "t_1"), true)
        try expectEqual(rows[0].open?.opens(in: "t_9"), false)
    },
    Test("the chat's count: open and need-you from handling_count, nil when tafs cloud sends none") {
        try expectEqual(HandlingCount.read(Data(#"{"handling_count":{"open":11,"need_you":2}}"#.utf8)), HandlingCount(open: 11, needYou: 2))
        try expectEqual(HandlingCount.read(Data(#"{"handling_count":{"open":11,"need_you":2,"line":"Handling 11 · 2 need you"}}"#.utf8))?.line,
                        "Handling 11 · 2 need you")
        try expect(HandlingCount.read(Data(#"{"handling":[]}"#.utf8)) == nil, "none sent")
        try expect(HandlingCount.read(Data(#"{"handling_count":{"open":-1,"need_you":2}}"#.utf8)) == nil, "not a count")
        try expect(HandlingCount.read(Data(#"{"handling_count":{"open":1,"need_you":2}}"#.utf8)) == nil, "more need you than open")
    },
]
