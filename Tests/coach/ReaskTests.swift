import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev1")

/// A connection already made that planque asks again for Setup's reads on (`setup_reads_ask`).
let reaskGrant = #"""
[{"id":"g1","status":"connected","vendor":"Wiki","request":{"server":"mcp.wiki.example","agent":"setup","tools":[]},
  "setup_reads_ask":{"tools":["wiki.search","wiki.page"],"digest":"sha256:aa"}}]
"""#

/// KIFF's preview of Setup's read Card for it: one Card, with a tool KIFF doesn't know whose app marks it read-only.
let reaskCard = #"""
{"id":"c-setup","grants":[{"action":"wiki.page","title":"Read a page","tool_class":"irreversible","kind_floor":"read","kind_unknown":true,"gate":"asks","kind_choices":["read","irreversible","delete"]},
 {"action":"wiki.search","title":"Search pages","tool_class":"read","kind_floor":"read","gate":"none","kind_choices":["read","irreversible","delete"]}],"lines":["Read a page","Search pages"]}
"""#

/// planque's re-ask of Setup's reads on this Mac (Windows' way: drawn by kind, approved on the phone or the iPad with the
/// approval key). The Mac reads it and KIFF's preview with the session, unsigned, and sends nothing to approve it.
let coachReaskTests: [Test] = [
    Test("a re-ask is read leniently, and drawn only on a connected grant with a digest") {
        let grants = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(reaskGrant.utf8))
        try expectEqual(grants[0].reask, AppConnections.Grant.SetupReadsAsk(tools: ["wiki.search", "wiki.page"], digest: "sha256:aa"))
        func grant(_ status: String, _ ask: String) throws -> AppConnections.Grant {
            let json = #"[{"id":"g2","status":""# + status + #"","vendor":"Wiki","setup_reads_ask":"# + ask + "}]"
            return try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(json.utf8))[0]
        }
        try expect(try grant("pending", #"{"tools":["a"],"digest":"d"}"#).reask == nil, "not connected")
        try expect(try grant("connected", #"{"tools":["a"],"digest":" "}"#).reask == nil, "no digest")
        // A value of another shape is no re-ask, never the grant with it.
        let odd = try grant("connected", "7")
        try expectEqual(odd.id, "g2")
        try expect(odd.reask == nil, "another shape")
        try expectEqual(try grant("connected", #"{"tools":"x","digest":"d"}"#).reask?.tools, [])
    },
    Test("KIFF's preview is one unsigned read with the grant and every tool, sorted, read as a one-Card draft at the digest", awaiting: {
        try expectEqual(AccountClient.setupReadsPreviewPath(grant: "g 1", tools: ["wiki.search", "wiki.page"]),
                        "/v1/me/setup-reads/preview?grant=g%201&tool=wiki.page&tool=wiki.search")
        let transport = CannedTransport([(200, reaskCard)])
        let kiff = AccountClient(transport: transport, session: session)
        let draft = try await kiff.setupReadsPreview(grant: "g1", ask: .init(tools: ["wiki.search", "wiki.page"], digest: "sha256:aa"))
        try expectEqual(transport.sent.map(\.method), ["GET"])
        try expectEqual(transport.sent[0].path, "/v1/me/setup-reads/preview?grant=g1&tool=wiki.page&tool=wiki.search")
        try expect(transport.sent[0].body.isEmpty, "a read: no body")
        try expect(transport.sent[0].headers["KIFF-Device-Signature"] == nil, "never signed")
        try expectEqual(draft.id, "reask:g1")
        try expectEqual(draft.version, "sha256:aa")
        try expectEqual(draft.cards?.count, 1)
        try expect(draft.drawable, "drawn from KIFF's lines")
    }),
    Test("an unknown tool on a re-ask just asks each time until both phones approve a re-ask, and planque's routes here are still enrolment only") {
        let draft = try AccountClient.reaskDraft(grant: "g1", digest: "sha256:aa", card: Data(reaskCard.utf8))
        let rows = ToolKinds.rows(draft.cards ?? [])
        guard let unknown = rows.first(where: { $0.action == "wiki.page" }) else { throw KIFFError.unreadable }
        try expectEqual(unknown.sureness, .unknown)
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        // Until both phones approve a re-ask, the line doesn't point to one: it just asks each time, as on Windows and Linux.
        try expectEqual(ToolKinds.why(unknown, app: "Wiki", words, onPhone: true), words("may_do.kind.unknown_why_write"))
        try expect(ToolKinds.why(unknown, app: "Wiki", words, onPhone: true) != words("may_do.kind.unknown_why_phone", ["app": "Wiki"]),
                   "the phone line is held back")
        // On this Mac's own approval the line is unchanged.
        try expectEqual(ToolKinds.why(unknown, app: "Wiki", words), words("may_do.kind.unknown_why", ["app": "Wiki"]))
        try expect(ToolKinds.why(unknown, app: "Wiki", words, onPhone: true) != ToolKinds.why(unknown, app: "Wiki", words), "not the line that offers it here")
        // This Mac signs nothing at planque but its enrolment, so a re-ask's approve can't be sent from here.
        try expectEqual(PlanqueClient.routes, ["enrolment"])
    },
]
