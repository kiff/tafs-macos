import Foundation

/// An approval card with its connection and the taf's Card, as tafs cloud sends it, with `component` fields added or replaced.
private func card(_ fields: [String: Any] = [:]) throws -> Thread.Card {
    var component: [String: Any] = ["id": "a1", "type": "approval", "title": "Connect Stripe", "grant": "g1", "draft": "d1", "waits": "owner"]
    for (key, value) in fields { component[key] = value }
    let item: [String: Any] = ["type": "card", "card": ["key": "s1#a1", "session": "s1", "component": component]]
    let page = try JSONDecoder().decode(Thread.Page.self, from: JSONSerialization.data(withJSONObject: ["items": [item]]))
    guard let card = page.cards.first else { throw Failure(description: "no card read") }
    return card
}

private func grant(status: String = "connected", id: String = "g1", reask: Bool = false) throws -> AppConnections.Grant {
    let ask = reask ? #","setup_reads_ask":{"tools":["stripe.read"],"digest":"sha256:aa"}"# : ""
    let json = #"[{"id":"\#(id)","status":"\#(status)","vendor":"Stripe","request":{"server":"mcp.stripe.example","agent":"refunds","tools":[]}\#(ask)}]"#
    return try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(json.utf8))[0]
}

private func draft(id: String = "d1", status: String = "draft", version: String = "v3", lines: Bool = true) throws -> AccountClient.Draft {
    let words = lines ? #""lines":["Refund up to 50 EUR"],"# : ""
    let json = #"{"id":"\#(id)","agent_id":"refunds","status":"\#(status)","version":"\#(version)","cards":[{\#(words)"grants":[{"action":"refund"}]}]}"#
    return try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8))
}

/// The taf's own Card where this Mac can't sign it (tafs-windows' `PhoneCardAsk`): asked of the phone only when the card
/// waits on the person, its Card is drawn here whole from KIFF's draft, and its app is connected (or it has none).
let coachPhoneCardTests: [Test] = [
    Test("a Card waiting on the person, drawn from its own draft, once its app is connected, is asked of the phone") {
        let c = try card(), g = try grant(), d = try draft()
        func asks(_ c: Thread.Card, state: ApprovalLines.State = .needsYou, replaced: Bool = false,
                  grant: AppConnections.Grant?, draft: AccountClient.Draft?, picks: Bool = false) -> Bool {
            SetupApproval.phoneCardAsk(c, state: state, replaced: replaced, grant: grant, draft: draft, picksKinds: picks)
        }
        try expect(asks(c, grant: g, draft: d), "the Card, its app connected")
        try expect(asks(c, state: .failed(nil), grant: g, draft: d), "one that failed, asked again")
        // Signed already, and tafs cloud not told: the tap tells it first, and the phone is never asked for it again.
        try expect(asks(c, grant: g, draft: try draft(status: "confirmed")), "a Card signed already")
        try expect(!asks(c, grant: try grant(status: "pending"), draft: d), "an app not connected yet: its connection comes first")
        // Approved on the phone after this Mac last read planque: the card says its connection is made, with a mark of what's
        // signed, while the grant read here still waits. The Card is asked, and planque is read again (`named`).
        let done = try card(["connection": ["done": true, "words": "Stripe is connected"], "signs": ["card": true, "takes": "fingerprint"]])
        try expect(asks(done, grant: try grant(status: "pending"), draft: d), "connected by the card's own word, with its mark")
        let unmarked = try card(["connection": ["done": true]])
        try expect(!asks(unmarked, grant: try grant(status: "pending"), draft: d), "done, with no mark of what's signed: nothing")
        let notDone = try card(["signs": ["card": true, "takes": "fingerprint"]])
        try expect(!asks(notDone, grant: try grant(status: "pending"), draft: d), "a mark alone, the connection not said made: nothing")
        try expect(!asks(c, grant: try grant(reask: true), draft: d), "a grant asked again for Setup's reads")
        try expect(!asks(c, grant: try grant(id: "g2"), draft: d), "another connection's grant")
        try expect(!asks(c, grant: nil, draft: d), "its grant not read")
        try expect(!asks(c, grant: g, draft: nil), "its draft not read")
        try expect(!asks(c, grant: g, draft: try draft(id: "d2")), "another draft")
        try expect(!asks(c, grant: g, draft: try draft(status: "expired")), "a draft that ended another way")
        try expect(!asks(c, grant: g, draft: try draft(lines: false)), "a Card KIFF sent no lines for: not drawn, never asked")
        try expect(!asks(c, replaced: true, grant: g, draft: d), "a card a newer one replaced")
        try expect(!asks(c, state: .done, grant: g, draft: d), "one answered")
        try expect(!asks(c, state: .declined, grant: g, draft: d), "one declined")
        try expect(!asks(try card(["waits": "service"]), grant: g, draft: d), "one tafs cloud answers")
        try expect(!asks(try card(["type": "sign_in"]), grant: g, draft: d), "not an approval")
        // The phone confirms the draft as it stands, so the person's own kinds would be lost: it isn't asked.
        try expect(!asks(c, grant: g, draft: d, picks: true), "the person picked kinds of tools")
    },
    Test("one card for the whole job is asked while its app isn't connected, only where KIFF's draft names that app at planque's checked digest, with a line for each app") {
        // The shared table's J1 to J4: read from KIFF's draft, never from the card's marks. planque lists the request with
        // its words in this reader's language (`digest_v` 2), so the listed digest differs by language; KIFF's draft names
        // the connection by the request's own digest, which is the same in every language.
        let request = #"{"server":"mcp.mail.example","agent":"mail-digest","tools":[]}"#
        let digest = Encoding.hex(testSHA256(try JCS.canonical(try JCS.parse(Data(request.utf8)))))
        func listed(_ lang: String, _ text: String) throws -> AppConnections.Grant {
            let entry = #"{"id":"g1","status":"pending","vendor":"Mail","digest_v":2,"lang":"\#(lang)","text":"\#(text)","request":\#(request)}"#
            guard let covers = GrantDigest.covers(try JCS.parse(Data(entry.utf8))) else { throw Failure(description: "no covers") }
            let shown = Encoding.hex(testSHA256(try JCS.canonical(covers)))
            let body = #"{"grants":["# + String(entry.dropLast()) + #","digest":"\#(shown)"}]}"#
            var grants: [AppConnections.Grant?] = try AccountClient.decoder.decode([AppConnections.Grant].self,
                from: Data(("[" + String(entry.dropLast()) + #","digest":"\#(shown)"}]"#).utf8)).map { $0 }
            GrantDigest.check(&grants, answer: Data(body.utf8), sha256: testSHA256)
            guard let grant = grants[0] else { throw Failure(description: "no grant") }
            try expect(grant.digestMatches == true && grant.digest != digest, "listed in \(lang): its own digest checks, and isn't the request's")
            return grant
        }
        let pending = try listed("fr", "Se connecter à Mail.")
        let line = #"{"group":"goes_ahead","category":"connection","words":"Mail, as sam: read messages"}"#
        func job(_ connections: String, status: String = "draft", lines: Int = 2) throws -> AccountClient.Draft {
            let said = "[" + Array(repeating: line, count: lines).joined(separator: ",") + "]"
            let json = #"{"id":"d1","agent_id":"mail-digest","status":"\#(status)","version":"v3","cards":[{"lines":["Read mail"],"grants":[{"action":"mail_list_messages"}]}],"connections":\#(connections),"category_lines":\#(said)}"#
            return try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8))
        }
        let c = try card()
        func asks(_ d: AccountClient.Draft, grant: AppConnections.Grant? = nil) -> Bool {
            SetupApproval.phoneCardAsk(c, state: .needsYou, replaced: false, grant: grant ?? pending, draft: d, picksKinds: false)
        }
        let both = #"[{"grant":"g1","digest":"\#(digest)"},{"grant":"g2","digest":"\#(String(repeating: "c", count: 64))"}]"#
        try expect(asks(try job(both)), "J1: this card's app among the draft's connections, at its request's digest, listed in French")
        try expect(asks(try job(both), grant: try listed("de", "Mit Mail verbinden.")), "J1 again, listed in German: the same yes")
        try expect(!asks(try job(#"[{"grant":"g2","digest":"\#(digest)"}]"#)), "J2: other apps, not this card's")
        try expect(!asks(try job(#"[{"grant":"g1","digest":"\#(String(repeating: "0", count: 64))"}]"#)), "J3: another digest than planque's now")
        try expect(!asks(try job(both, status: "confirmed")), "J4: confirmed already")
        try expect(!asks(try job("null")), "K3: a draft that names no connections")
        try expect(!asks(try job(both, lines: 1)), "a connection with no line of KIFF's: what's signed wasn't all read")
        var unchecked = pending
        unchecked.digestMatches = false
        try expect(!asks(try job(both), grant: unchecked), "planque's digest not what it covers")
        unchecked.digestMatches = nil
        try expect(!asks(try job(both), grant: unchecked), "planque's digest not checked yet")
        // This card's own app connected already: the draft that names the others still decides, by its lines.
        let connected = try grant()
        try expect(asks(try job(both), grant: connected), "its app connected, a line for each app the draft connects")
        try expect(!asks(try job(both, lines: 1), grant: connected), "its app connected, and another app with no line")
    },
    Test("a taf with no app's Card says to approve it on the phone, as the no-app rule offers it, and once signed is only told of") {
        let url = URL(fileURLWithPath: ".shared/vectors/approve-offered.json")
        let vector = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let rows = vector?["rows"] as? [[String: Any]] ?? []
        guard let row = rows.first(where: { $0["no_app_approve"] as? Bool == true }), let component = row["card"] as? [String: Any],
              let read = row["draft"] as? [String: Any] else { throw Failure(description: "the table has no approving row") }
        // The table's card as it is: no connection (the helper's own `grant` left blank), waiting on the person.
        let c = try card(component.merging(["waits": "owner", "grant": ""]) { kept, _ in kept })
        func draftAs(_ status: String, version: String? = nil) throws -> AccountClient.Draft {
            var d = read
            d["status"] = status
            if let version { d["version"] = version }
            return try AccountClient.decoder.decode(AccountClient.Draft.self, from: JSONSerialization.data(withJSONObject: d))
        }
        let open = try draftAs("draft")
        try expect(SetupApproval.noAppApprovable(c, draft: open), "the table's approving row")
        func asked(_ draft: AccountClient.Draft, _ card: Thread.Card? = nil) -> Bool {
            SetupApproval.phoneCardAsk(card ?? c, state: .needsYou, replaced: false, grant: nil, draft: draft, picksKinds: false)
        }
        // A draft holding no Card (the table's N1) isn't asked: the phones people have draw no computer's ask for it. The card
        // says to approve it on the phone, whose own Coach offers Approve.
        try expect(!asked(open), "a draft holding no Card")
        try expect(SetupApproval.noAppOnPhone(c, draft: open), "approved on the phone's own Coach")
        // Cards with KIFF's lines for them, read whole (a phone line's): asked. Without lines, or with one in a group this Mac
        // doesn't know (none is kept then): not, since what the phone signs would be more than was drawn.
        func withCards(lines: [[String: String]]?) throws -> AccountClient.Draft {
            var d = read
            d["status"] = "draft"
            d["cards"] = [["id": "c1", "grants": [["action": "phone_number_claim"]], "lines": ["A number"]]]
            if let lines { d["category_lines"] = lines }
            return try AccountClient.decoder.decode(AccountClient.Draft.self, from: JSONSerialization.data(withJSONObject: d))
        }
        // A phone line's card comes with no text of tafs cloud's (the shared table's N5): KIFF's lines say what's approved.
        let bare = try card(component.merging(["waits": "owner", "grant": "", "text": NSNull()]) { _, new in new })
        try expect(asked(try withCards(lines: [["group": "goes_ahead", "category": "limit", "words": "A number"]]), bare), "Cards in KIFF's lines")
        try expect(!asked(try withCards(lines: nil), bare), "Cards with no lines of KIFF's")
        try expect(!asked(try withCards(lines: [["group": "later", "category": "limit", "words": "A number"]]), bare), "a group this Mac doesn't know")
        // tafs cloud's text, said of a draft with no Card, beside Cards: not so, and never asked, as the phones approve nothing over it.
        try expect(!asked(try withCards(lines: [["group": "goes_ahead", "category": "limit", "words": "A number"]])), "tafs cloud's text beside Cards")
        // Not at the version tafs cloud marked, not marked signable, or a draft that isn't a draft any more: not asked.
        let lined = try withCards(lines: [["group": "goes_ahead", "category": "limit", "words": "A number"]])
        try expect(!asked(lined, try card(component.merging(["waits": "owner", "grant": "", "text": NSNull(), "draft_version": "v-other"]) { _, new in new })), "another version")
        try expect(!asked(lined, try card(component.merging(["waits": "owner", "grant": "", "text": NSNull(), "signs": ["card": false, "takes": "none"]]) { _, new in new })), "not marked signable")
        try expect(!asked(try draftAs("confirmed")), "signed already: a tap tells tafs cloud, nothing is asked")
        try expect(!SetupApproval.noAppOnPhone(c, draft: try draftAs("expired")), "never a draft that ended another way")
        // Signed, and tafs cloud not told of it: a tap tells it, under the same check. Never a draft that ended another way.
        let signed = try draftAs("confirmed")
        try expect(!SetupApproval.noAppApprovable(c, draft: signed), "never signed again here")
        try expect(SetupApproval.noAppTapped(c, draft: signed), "but told of")
        try expect(!SetupApproval.noAppTapped(c, draft: try draftAs("confirmed", version: "v-other")), "another version")
        try expect(!SetupApproval.noAppTapped(c, draft: try draftAs("expired")), "a draft that ended another way")
    },
    Test("what the phone is asked for is the confirm this Mac's key would sign, for the version drawn") {
        let ask = Ask.of(.confirmDraft(id: "d1", version: "v3"))
        let want = #"{"method":"POST","url":"https://api.kiff.dev/v1/me/agent-drafts/d1/confirm","body":"{\"version\":\"v3\"}"}"#
        try expectEqual(ask.map { String(decoding: $0.body, as: UTF8.self) }, want)
    },
]
