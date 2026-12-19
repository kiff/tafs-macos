import AppKit
import Foundation
import SwiftUI

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let strings = URL(fileURLWithPath: ".shared/app/strings")

/// Coach with its tools still to give.
private let setupWithTools = #"{"setup":{"id":"taf-coach","name":"Coach"},"tools":{"state":"to_give","coach_tools_step":{"title":"Give Coach its tools","row":"Coach's tools are waiting for you · Give them","groups":[{"name":"Watch your tafs","line":"See your tafs and their runs.","tools":[{"name":"See your tafs","does":"Read each taf.","why":"It reads your account."}]}],"details":"Each tool and its limits","ask":"Give them now?"},"connect":{"body":{},"lines":["See your tafs"]},"card":{"body":{},"card_title":"Coach's Cards","cards":[{"title":"Watching","lines":["Up to 500 a day"]}]}}}"#

/// A chat that connected Stripe, then asked again for it with the taf's Card, and a hand-over.
private let shapeThread = #"""
{"working":false,"items":[
  {"type":"message","message":{"id":"m1","at":"2026-11-20T09:00:00Z","from":"owner","text":"Refund my Stripe customers","session":"s1"}},
  {"type":"card","card":{"key":"s1#a1","session":"s1","at":"2026-11-20T09:01:00Z","answer":{"state":"answered","words":"Approved","answer":"approved"},"component":{"id":"a1","type":"approval","title":"Connect Stripe","grant":"g_stripe","waits":"owner"}}},
  {"type":"card","card":{"key":"s1#a2","session":"s1","at":"2026-11-20T09:02:00Z","component":{"id":"a2","type":"approval","title":"Approve the refunds Card","text":"Refunds may refund up to €100 each.","grant":"g_stripe","draft":"drf_s1","signs":{"card":true},"waits":"owner"}}},
  {"type":"card","card":{"key":"s1#d","session":"s1","at":"2026-11-20T09:03:00Z","component":{"id":"d","type":"drive","text":"Open your refunds","waits":"owner"}}}
]}
"""#

private let stripeGrants = #"""
[{"id":"g_stripe","status":"connected","vendor":"Stripe","request":{"server":"mcp.stripe.com","agent":"a","tools":[{"tool":"create_refund","name":"stripe__create_refund","title":"Refund a payment"}]}}]
"""#

@MainActor
private func shaped() async throws -> (CoachModel, CannedTransport) {
    let transport = CannedTransport([(200, setupWithTools), (200, noChats), (200, shapeThread)])
    let grants = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(stripeGrants.utf8))
    let draft = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(approvalDraftAnswer.utf8))
    var asked: [String] = []
    let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in },
                           grants: { grants }, drafts: { id in asked.append(id); return draft })
    await model.load()
    await model.readNamed()
    try expectEqual(asked, ["drf_s1"])
    return (model, transport)
}

let coachShapeMacTests: [Test] = [
    Test("a pick is shown with KIFF's preview and signed with its digest; the card waits for it; another version or a refusal drops it", awaiting: { @MainActor in
        var asked: [[String: String]] = []
        var answer: () throws -> AccountClient.Draft = { throw KIFFError.unreadable }
        let model = CoachModel(cloud: CloudClient(transport: CannedTransport([]), session: session), sleep: { _ in },
                               grants: { [] }, drafts: { _ in throw KIFFError.unreadable },
                               previews: { _, kinds in asked.append(kinds); return try answer() })
        func draft(_ json: String) throws -> AccountClient.Draft { try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8)) }
        // The draft the card drew: KIFF serves read, or the class and stricter, for wiki.page.
        let drawn = try draft(#"{"id":"d1","agent_id":"a","status":"draft","version":"v2","cards":[{"id":"c1","lines":["Read a page"],"grants":[{"action":"wiki.page","tool_class":"irreversible","kind_floor":"read","kind_choices":["read","irreversible","delete"]}]}]}"#)
        answer = { try draft(#"{"id":"d1","agent_id":"a","status":"draft","version":"v2","cards":[{"id":"c1","kinds_said":"sha256:ab","lines":["You said Read a page only reads."]}]}"#) }
        try expect(model.kindsToSign("d1", version: "v2", drawn: drawn) == nil, "no pick: the confirm as it always was")
        model.pickKinds(["wiki.page": .read], draft: drawn)
        try expect(model.kindsWaiting("d1", version: "v2"), "before KIFF's lines: the card waits, nothing signed")
        for _ in 0..<200 where model.kindPreviews["d1@v2"] == nil { await Task.yield() }
        try expectEqual(asked, [["wiki.page": "read"]])
        try expectEqual(model.kindsToSign("d1", version: "v2", drawn: drawn), KindPicks(kinds: ["wiki.page": "read"], kindsSaid: ["c1": "sha256:ab"]))
        try expect(!model.kindsWaiting("d1", version: "v2"), "the preview came")
        // A confirm that didn't go through: read again.
        await model.readKindsAgain("d1", version: "v2")
        try expectEqual(asked.count, 2)
        // Taken back: nothing sent.
        model.pickKinds([:], draft: drawn)
        try expect(model.kindsToSign("d1", version: "v2", drawn: drawn) == nil, "taken back")
        // Another version: the Card changed, asked again.
        answer = { try draft(#"{"id":"d1","agent_id":"a","status":"draft","version":"v3"}"#) }
        model.pickKinds(["wiki.page": .read], draft: drawn)
        for _ in 0..<200 where model.kindPicks["d1@v2"] != nil { await Task.yield() }
        try expect(model.kindsToSign("d1", version: "v2", drawn: drawn) == nil, "another version drops it")
        // A refusal: dropped, with why.
        answer = { throw KIFFError.refused(status: 403, code: "kind_below_floor") }
        model.pickKinds(["wiki.page": .read], draft: drawn)
        for _ in 0..<200 where model.kindPickWhy["d1@v2"] == nil { await Task.yield() }
        try expect(model.kindsToSign("d1", version: "v2", drawn: drawn) == nil && model.kindPickWhy["d1@v2"] != nil, "refused: dropped with why")
        // Signed out: every pick goes.
        // A pick KIFF doesn't serve is never kept; one it stopped serving in the draft read now is never signed.
        model.pickKinds(["wiki.page": .write], draft: drawn)
        try expect(model.kindPicks["d1@v2"] == nil, "write isn't served on a read floor: not kept")
        model.pickKinds(["wiki.page": .read, "other.tool": .read], draft: drawn)
        try expectEqual(model.kindPicks["d1@v2"], ["wiki.page": .read])
        let reread = try draft(#"{"id":"d1","agent_id":"a","status":"draft","version":"v2","cards":[{"id":"c1","lines":["Read a page"],"grants":[{"action":"wiki.page","tool_class":"irreversible","kind_floor":"irreversible","kind_choices":["irreversible","delete"]}]}]}"#)
        try expect(model.kindsToSign("d1", version: "v2", drawn: reread) == nil, "no longer served: not signed")
        try expect(model.kindsToSign("d1", version: "v2", drawn: nil) == nil, "no draft read: nothing signed")
        // At the confirm, any pick the draft read now doesn't serve drops them all with their preview: nothing is signed,
        // neither the rest nor the plain draft, since neither was shown.
        try expect(!model.dropsUnservedPicks("d1", version: "v2", drawn: drawn), "all still served: nothing dropped")
        try expect(model.dropsUnservedPicks("d1", version: "v2", drawn: reread), "one no longer served: dropped")
        try expect(model.kindPicks["d1@v2"] == nil && model.kindPreviews["d1@v2"] == nil, "the picks and their preview go")
        model.pickKinds(["wiki.page": .read], draft: drawn)
        try expect(model.dropsUnservedPicks("d1", version: "v2", drawn: nil), "no draft read: dropped, never signed")
        // Some dropped: two picks, one still served. Never a subset signed under the full set's preview: both go.
        let two = try draft(#"{"id":"d1","agent_id":"a","status":"draft","version":"v2","cards":[{"id":"c1","lines":["Read a page"],"grants":[{"action":"wiki.page","tool_class":"irreversible","kind_floor":"read","kind_choices":["read","irreversible","delete"]},{"action":"wiki.edit","tool_class":"delete","kind_floor":"irreversible","kind_choices":["irreversible","delete"]}]}]}"#)
        model.pickKinds(["wiki.page": .read, "wiki.edit": .irreversible], draft: two)
        try expectEqual(model.kindPicks["d1@v2"], ["wiki.page": .read, "wiki.edit": .irreversible])
        let one = try draft(#"{"id":"d1","agent_id":"a","status":"draft","version":"v2","cards":[{"id":"c1","lines":["Read a page"],"grants":[{"action":"wiki.page","tool_class":"irreversible","kind_floor":"read","kind_choices":["read","irreversible","delete"]},{"action":"wiki.edit","tool_class":"delete","kind_floor":"delete","kind_choices":["delete"]}]}]}"#)
        try expect(model.dropsUnservedPicks("d1", version: "v2", drawn: one), "one of two no longer served: dropped")
        try expect(model.kindPicks["d1@v2"] == nil && model.kindsToSign("d1", version: "v2", drawn: one) == nil, "neither pick signed")
        model.pickKinds(["wiki.page": .read], draft: drawn)
        model.signedOut()
        try expect(model.kindPicks.isEmpty && model.kindPreviews.isEmpty, "gone at sign-out")
        // The card draws KIFF's preview with the pick, and Approve waits for it before the security key is asked.
        let card = try String(contentsOfFile: "Sources/App/coach/SetupApprovalCard.swift", encoding: .utf8)
        try expect(card.contains("let shown = model.kindPreviews[picksKey] ?? draft"), "KIFF's lines with the pick are drawn")
        let coach = try String(contentsOfFile: "Sources/App/coach/CoachView.swift", encoding: .utf8)
        try expect(coach.contains("if kindsWaiting(draft, version: shown) {"), "no key before KIFF's lines")
        try expect(coach.contains("let kinds = kindsToSign(draft, version: shown, drawn: read)"), "the confirm signs only what the draft read now serves")
        try expect(coach.contains("if dropsUnservedPicks(draft, version: shown, drawn: read) {"), "a pick no longer served refuses before anything is asked")
        try expect(coach.contains("kinds.map { .confirmDraftKinds(id: draft, version: shown, kinds: $0) } ?? .confirmDraft(id: draft, version: shown)"),
                   "the pick goes in the confirm the key signs")
        try expect(coach.contains("if kinds != nil { await readKindsAgain(draft, version: shown) }"), "a confirm that didn't go through reads the preview again")
    }),
    Test("a preview that answers an earlier pick is never drawn: only the lines of what's picked now are shown and signed", awaiting: { @MainActor in
        var holdFirst = true
        var answered: [String] = []
        func draft(_ said: String) throws -> AccountClient.Draft {
            try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"d1","agent_id":"a","status":"draft","version":"v2","cards":[{"id":"c1","kinds_said":"\#(said)","lines":["\#(said)"]}]}"#.utf8))
        }
        let model = CoachModel(cloud: CloudClient(transport: CannedTransport([]), session: session), sleep: { _ in },
                               grants: { [] }, drafts: { _ in throw KIFFError.unreadable },
                               previews: { _, kinds in
                                   let first = kinds["wiki.page"] == "read"
                                   if first { while holdFirst { await Task.yield() } }
                                   answered.append(first ? "first" : "second")
                                   return try draft(first ? "sha256:aa" : "sha256:bb")
                               })
        let drawn = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"d1","agent_id":"a","status":"draft","version":"v2","cards":[{"id":"c1","lines":["Read a page"],"grants":[{"action":"wiki.page","tool_class":"irreversible","kind_floor":"read","kind_choices":["read","irreversible","delete"]}]}]}"#.utf8))
        model.pickKinds(["wiki.page": .read], draft: drawn)
        model.pickKinds(["wiki.page": .delete], draft: drawn)
        for _ in 0..<200 where model.kindPreviews["d1@v2"] == nil { await Task.yield() }
        holdFirst = false
        for _ in 0..<200 where answered.count < 2 { await Task.yield() }
        try expectEqual(answered, ["second", "first"])
        try expectEqual(model.kindsToSign("d1", version: "v2", drawn: drawn), KindPicks(kinds: ["wiki.page": "delete"], kindsSaid: ["c1": "sha256:bb"]))
    }),
    Test("what Coach's cards name is read once Coach is: planque's grants and the drafts its approvals name, and nothing else is sent", awaiting: { @MainActor in
        let (model, transport) = try await shaped()
        try expectEqual(transport.sent.map(\.path), ["/v1/setup", "/v1/tafs/taf-coach/chats", "/v1/tafs/taf-coach/conversation"])
        try expectEqual(model.grants.map(\.id), ["g_stripe"])
        try expectEqual(model.readDrafts["drf_s1"]?.label, "Refunds assistant")
        try expectEqual(model.coachTools?.toGive, true)
        guard case .loaded(_, let page) = model.state else { throw Failure(description: "the thread wasn't read") }
        try expectEqual(page.cards.map { model.replaced($0) }, [true, false, false])
        let words = Words.load(folder: strings, preferred: ["en"])
        try expectEqual(model.shape(words)?.tools.map(\.actions), [["stripe__create_refund"]])
        model.signedOut()
        try expectEqual(model.grants, [])
        try expectEqual(model.drafts, [:])
        try expectEqual(model.coachTools, nil)
    }),
    Test("Coach's own chat reads nothing more without a proof or a source given; a taf's chat never does", awaiting: { @MainActor in
        let transport = CannedTransport([(200, setupWithTools), (200, noChats), (200, shapeThread)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in })
        await model.load()
        await model.readNamed()
        try expectEqual(transport.sent.count, 3)
        try expectEqual(model.readsPlanque, false)
        let taf = CoachModel(cloud: CloudClient(transport: CannedTransport([(200, shapeThread)]), session: session), taf: Coach(id: "taf-1", name: "Refunds"),
                             sleep: { _ in }, proof: { "t=1,v1=c2ln,d=dev_mac" })
        try expectEqual(taf.readsPlanque, false)
    }),
    Test("the screenshots: Taking shape beside a wide Coach, an approval replaced and its Card, and Coach's tools step", awaiting: { @MainActor in
        let folder = URL(fileURLWithPath: "build/screenshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (model, _) = try await shaped()
        let words = Words.load(folder: strings, preferred: ["en"])
        let wide = CoachView(model: model).environment(\.words, words)
        guard let shape = Snapshot.bitmap(of: wide, size: CGSize(width: 1280, height: 900)), let png = Snapshot.png(shape) else { throw Failure(description: "no PNG") }
        try png.write(to: folder.appendingPathComponent("coach-shape-en.png"))
        let narrow = CoachView(model: model).environment(\.words, words)
        guard let replaced = Snapshot.bitmap(of: narrow, size: CGSize(width: 560, height: 1000)), let shot = Snapshot.png(replaced) else { throw Failure(description: "no PNG") }
        try shot.write(to: folder.appendingPathComponent("coach-replaced-en.png"))
        guard let tools = model.coachTools else { throw Failure(description: "no tools read") }
        let sheet = CoachToolsSheet(tools: tools, close: {}).environment(\.words, words)
        guard let step = Snapshot.bitmap(of: sheet, size: CGSize(width: 520, height: 600)), let stepPNG = Snapshot.png(step) else { throw Failure(description: "no PNG") }
        try stepPNG.write(to: folder.appendingPathComponent("coach-tools-en.png"))
    }),
]
