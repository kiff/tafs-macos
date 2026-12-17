import Foundation

/// Activity as the record, in tafs cloud's sections (tafs#3572), as Android's ActivitySectionReadTest and the iPhone's: a
/// section read by the taf's tafs cloud id with its rows as served, the next page by the section's own cursor, a 404 read as
/// no section (Activity keeps its case list), each row once across pages, and a cursor already read never read again.
private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

private let cases = #"""
{"kind":"cases","title":"Cases","next":"c2","entries":[
  {"id":"case_1","kind":"case","title":"#41 Anna","subject":"Refund for order 1200","line":"Waiting on you","time":"14:02",
   "day_title":"Today","at":"2026-12-16T13:02:00Z","open":{"screen":"case","taf":"taf_1","case":"case_1"},
   "link":"Answer in Refunds's chat"},
  {"id":"case_2","kind":"case","title":"#40 \u202eBen","time":"Mon","day_title":"Earlier","at":"2026-12-14T09:00:00Z",
   "open":{"screen":"case","taf":"taf_1","case":"case_2"},"subject":7},
  {"kind":"case","title":"no id"}
]}
"""#

let tafActivitySectionsTests: [Test] = [
    Test("a section is read by the taf's tafs cloud id, with its rows as served", awaiting: {
        let transport = CannedTransport([(200, cases)])
        let cloud = CloudClient(transport: transport, session: session)
        guard let section = try await cloud.activitySection("taf 1", kind: "cases") else { throw Failure(description: "a section") }
        try expectEqual(transport.sent.map(\.path), ["/v1/tafs/taf%201/activity/sections/cases"])
        try expectEqual(section.title, "Cases")
        try expectEqual(section.next, "c2")
        try expectEqual(section.entries.count, 2)
        let first = section.entries[0]
        try expectEqual(first.title, "#41 Anna")
        try expectEqual(first.subject, "Refund for order 1200")
        try expectEqual(first.line, "Waiting on you")
        try expectEqual(first.dayTitle, "Today")
        try expectEqual(first.time, "14:02")
        try expect(first.open == ActivitySection.Open(screen: "case", taf: "taf_1", case: "case_1", door: nil), "it opens its case")
        try expectEqual(first.link, "Answer in Refunds's chat")
        try expectEqual(section.entries[1].title, "#40 Ben")
        try expect(section.entries[1].subject == nil, "words that aren't text are left out, never the row")
    }),
    Test("the next page sends the section's own cursor", awaiting: {
        let transport = CannedTransport([(200, #"{"kind":"unknown","title":"Unknown senders","entries":[]}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        let page = try await cloud.activitySection("taf_1", kind: "unknown", cursor: "c+2")
        try expectEqual(page?.title, "Unknown senders")
        try expectEqual(transport.sent.map(\.path), ["/v1/tafs/taf_1/activity/sections/unknown?cursor=c%2B2"])
    }),
    Test("a 404 is no section, so Activity keeps its case list; any other failure is thrown", awaiting: {
        let transport = CannedTransport([(404, #"{"error":"not found"}"#), (500, #"{"error":"boom"}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        let none = try await cloud.activitySection("taf_1", kind: "cases")
        try expect(none == nil, "an older tafs cloud")
        var threw = false
        do { _ = try await cloud.activitySection("taf_1", kind: "cases") } catch { threw = true }
        try expect(threw, "a 500 is a failure, said as such")
    }),
    Test("each row is drawn once, as its newest read has it") {
        let a = ActivitySection.Entry(id: "a", title: "A old", at: "2026-12-16T10:00:00Z")
        let b = ActivitySection.Entry(id: "b", title: "B", at: "2026-12-16T09:00:00Z")
        let aMoved = ActivitySection.Entry(id: "a", title: "A new", at: "2026-12-16T11:00:00Z")
        let c = ActivitySection.Entry(id: "c", title: "C", at: "2026-12-16T08:00:00Z")
        let joined = ActivitySection.join([ActivitySection(kind: "cases", entries: [a, b]), ActivitySection(kind: "cases", entries: [aMoved, c])])
        try expectEqual(joined.map(\.id), ["b", "a", "c"])
        try expectEqual(joined.first { $0.id == "a" }?.title, "A new")
    },
    Test("a cursor already read ends the section's paging") {
        try expectEqual(ActivitySection.nextCursor([ActivitySection(next: "c2")], read: []), "c2")
        try expect(ActivitySection.nextCursor([ActivitySection(next: "c2")], read: ["c2"]) == nil, "a next sent back as given")
        try expect(ActivitySection.nextCursor([ActivitySection(next: nil)], read: []) == nil)
        try expect(ActivitySection.nextCursor([], read: []) == nil)
    },
]
