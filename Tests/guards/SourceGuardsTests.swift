import Foundation

// The guards that read every source file, whichever part a change touches: `scripts/parts.sh` runs this part on every
// change, as it runs strings and contracts, so a guard can't be skipped by a change in another part (docs/building.md).

/// Every Swift file under `Sources`, as text: what the app is built from.
private func sources() throws -> [(path: String, text: String)] {
    let root = URL(fileURLWithPath: "Sources")
    guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { throw Failure(description: "no Sources") }
    return try walk.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        .map { ($0.path, try String(contentsOf: $0, encoding: .utf8)) }
}

/// What no source may name: planque's approve and confirm, and any grant's route but the grants read. One exception, in the
/// open: KIFF's draft confirm, exactly this line, in `KeyAct` alone, signed by the security key.
enum PlanqueBan {
    static let kiffDraftConfirm = #"case .confirmTrial(let id, _), .confirmDraft(let id, _): return "/v1/me/agent-drafts/\(CloudClient.escaped(id))/confirm""#
    /// The asks tables, in `Asks` alone, these exact lines: KIFF's own lists of the routes a Mac added with a phone may ask
    /// that phone to sign (`asks.Askable`, the draft confirm) and may never ask (`asks.NeverAskable`, sign-in among them).
    /// An ask is checked against them; the phone signs, never this Mac, and the ask grants nothing (docs/approvals.md,
    /// Asking the phone). With the security read's yes; nothing wider.
    static let asksConfirm = #"Route(service: .kiff, method: "POST", path: "/v1/me/agent-drafts/{id}/confirm"),"#
    static let asksNeverSignIn = #"Route(service: .kiff, method: "PUT", path: "/v1/me/sign-in"),"#
    /// planque's grant approve as an askable route (KIFF's `{planque, POST, …/grants/{id}/approve}`), in `Asks` alone, this
    /// exact line: the route a Mac that can't sign may ask its phone to sign. The phone reads the grant and signs it; this Mac
    /// never sends it. With the security read's yes; nothing wider.
    static let asksGrantApprove = #"static let planqueGrantApprove = "/v1/accounts/{tenant}/grants/{id}/approve""#
    /// planque's fresh sign-in as an askable route (KIFF's `{planque, POST, …/grants/{id}/connect-fresh}`), in `Asks` alone, this
    /// exact line: a Mac that can't sign may ask its phone to sign in again a connection that signed out. The phone draws the list
    /// that comes back itself and signs over it; this Mac never sends it. With the security read's yes; nothing wider.
    static let asksGrantFresh = #"static let planqueFresh = "/v1/accounts/{tenant}/grants/{id}/connect-fresh""#
    /// One grant read alone, by its GET, in `AppConnections` alone, this exact line: what the list doesn't carry (a new sign-in's
    /// `fresh_moves`), read with this Mac's signed read and its digest checked as the list's entries are. A read, never a change;
    /// nothing else follows the grants list's path. With the security read's yes; nothing wider.
    static let grantAlone = #"let request = HTTPRequest(method: "GET", path: path + "/" + CloudClient.escaped(id), headers: ["#
    /// The other exception, in `HoldAllow` alone: the JSON keys of a KIFF draft's Card terms, which "Allow this from now on"
    /// reads before the security key signs (`HoldAllow.keysKnown`). A Card's key, never planque's grants list.
    static let kiffCardTermKeys = #"static let term = (grants: "grants", aggregates: "aggregates")"#
    /// The one grant's sub-route a source may name, in `PlanqueClient` alone, this exact line: Sign in again, planque's live
    /// sign-in view (`POST …/grants/{id}/sign-in`, `startBrowserSignIn`). It approves, confirms and connects nothing, and
    /// adds no tool or scope: on a connected browser grant only, it opens a view where the owner signs in to a website
    /// themselves. The owner's browser batch 2, with the security read's yes (one exception, nothing wider). Every other
    /// sub-route stays banned, `/sign-in` anywhere else or in any other shape included.
    static let siteSignIn = #"case .siteSignIn(let grant): return "grants/\(CloudClient.escaped(grant))/sign-in""#
    /// The second named sub-route, in `PlanqueClient` alone, this exact line: Watch the run (`POST …/grants/{id}/watch`,
    /// planque's `startWatch`), a signed POST of `{}` that grants nothing: it answers a view-only link to the covered
    /// picture of a hosted browser run, for the grant's owner alone (Coach step 4b, the owner's `PLANQUE_WATCH`, its security
    /// read). It approves, confirms and connects nothing, and adds no tool or scope. Nothing wider.
    static let startWatch = #"case .startWatch(let grant): return "grants/\(CloudClient.escaped(grant))/watch""#
    /// A Your turn's live view and its Not now (planque's `POST …/hands/{hand}/view` and `…/decline`), signed as Sign in again
    /// is: these exact lines, in the client alone.
    static let handView = #"case .handView(let grant, let hand): return "grants/\(CloudClient.escaped(grant))/hands/\(CloudClient.escaped(hand))/view""#
    static let handDecline = #"case .handDecline(let grant, let hand): return "grants/\(CloudClient.escaped(grant))/hands/\(CloudClient.escaped(hand))/decline""#
    /// Not planque's at all: tafs cloud's Later on a Needs you sign-in item (`POST /v1/needs-you/sign-in/{grant}/{site}/later`,
    /// the person's own session, docs/api.md), in `SignInNeed` alone, this exact line. It names no grant's route at planque;
    /// it only matches the sub-route pattern's `/sign-in`.
    static let tafsCloudLater = #"_ = try await post("/v1/needs-you/sign-in/\(Self.escaped(grant))/\(Self.escaped(site))/later", [:])"#

    /// What no source names (#178's list): planque's approve and confirm, a fresh connection, a grant's own path beyond the
    /// DELETE's, and the grants list by its bare name.
    static let banned = ["/approve", "/confirm", "/connect-fresh", "grants/\\(CloudClient.escaped(grantID))/", "\"grants\""]
    /// No grant's sub-route at all, however a path is put together (planque `server.go`). `/keys` isn't one.
    static let subRoute = try! NSRegularExpression(pattern: #"/(key|approve|confirm|connect-fresh|sign-in|tools|chrome|describe|read|catalog|channels)\b"#)

    /// The banned text this source names, else nil. KIFF's draft confirm line is taken out first, in `KeyAct` only. A line that
    /// is only a comment names no route (a doc's path, `docs/chrome.md`, isn't one), as `code(_:)` below reads them; a route in
    /// code, a comment after it included, is still read.
    static func names(path: String, text: String) -> String? {
        var text = text.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        if path.hasSuffix("Sources/Core/approvals/KeyApproval.swift") { text = text.replacingOccurrences(of: kiffDraftConfirm, with: "") }
        if path.hasSuffix("Sources/Core/approvals/Asks.swift") {
            text = text.replacingOccurrences(of: asksConfirm, with: "").replacingOccurrences(of: asksNeverSignIn, with: "")
                .replacingOccurrences(of: asksGrantApprove, with: "").replacingOccurrences(of: asksGrantFresh, with: "")
        }
        if path.hasSuffix("Sources/Core/approvals/HoldAllow.swift") { text = text.replacingOccurrences(of: kiffCardTermKeys, with: "") }
        if path.hasSuffix("Sources/Core/taf/PlanqueClient.swift") { text = text.replacingOccurrences(of: siteSignIn, with: "") }
        if path.hasSuffix("Sources/Core/approvals/SignInNeed.swift") { text = text.replacingOccurrences(of: tafsCloudLater, with: "") }
        if let named = banned.first(where: { text.contains($0) }) { return named }
        return subRoute.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) > 0 ? "a grant's sub-route" : nil
    }
}

/// planque's routes: only the DELETE names a grant's route, the client is made and armed in one place, and the ban holds.
let guardsPlanqueTests: [Test] = [
    Test("Sign in again's line is the one exception: `/sign-in` anywhere else, in another shape, or beside it, still names a sub-route") {
        let client = "Sources/Core/taf/PlanqueClient.swift"
        try expect(PlanqueBan.names(path: client, text: PlanqueBan.siteSignIn) == nil, "the exact line, in the client, is allowed")
        try expect(PlanqueBan.names(path: "Sources/App/connections/ConnectAppsView.swift", text: PlanqueBan.siteSignIn) != nil, "the same line elsewhere is banned")
        try expect(PlanqueBan.names(path: client, text: #"case .siteSignIn(let g): return "grants/\(g)/sign-in""#) != nil, "another shape is banned")
        try expect(PlanqueBan.names(path: client, text: PlanqueBan.siteSignIn + "\nlet done = \"/sign-in/done\"") != nil, "a second sign-in route beside it is banned")
        try expect(PlanqueBan.names(path: client, text: PlanqueBan.siteSignIn + "\nlet a = \"/approve\"") != nil, "approve stays banned")
        // The ask's confirm route, exactly, in `Asks` alone; elsewhere, reshaped, or beside another confirm, it's banned.
        let asks = "Sources/Core/approvals/Asks.swift"
        try expect(PlanqueBan.names(path: asks, text: PlanqueBan.asksConfirm) == nil, "the ask's confirm route, exactly, there")
        try expect(PlanqueBan.names(path: client, text: PlanqueBan.asksConfirm) != nil, "the same line elsewhere is banned")
        try expect(PlanqueBan.names(path: asks, text: #"Route(service: .kiff, method: "POST", path: "/v1/me/agent-drafts/\(id)/confirm"),"#) != nil, "another shape is banned")
        try expect(PlanqueBan.names(path: asks, text: PlanqueBan.asksNeverSignIn) == nil, "the never-list's sign-in, exactly, there")
        try expect(PlanqueBan.names(path: client, text: PlanqueBan.asksNeverSignIn) != nil, "the same line elsewhere is banned")
        try expect(PlanqueBan.names(path: asks, text: PlanqueBan.asksConfirm + "\nlet a = \"/v1/grants/g/approve\"") != nil, "approve beside it is banned")
        // planque's grant approve as an askable route, exactly, in `Asks` alone; elsewhere, reshaped, or beside another, banned.
        try expect(PlanqueBan.names(path: asks, text: PlanqueBan.asksGrantApprove) == nil, "the askable grant approve, exactly, there")
        try expect(PlanqueBan.names(path: client, text: PlanqueBan.asksGrantApprove) != nil, "the same line in planque's client is banned")
        try expect(PlanqueBan.names(path: asks, text: #"static let approve = "/v1/accounts/{tenant}/grants/{id}/approve""#) != nil, "another shape is banned")
        try expect(PlanqueBan.names(path: asks, text: PlanqueBan.asksGrantApprove + "\nlet c = \"/confirm\"") != nil, "a confirm beside it is banned")
        // planque's fresh sign-in as an askable route, exactly, in `Asks` alone; elsewhere, reshaped, or beside another, banned.
        try expect(PlanqueBan.names(path: asks, text: PlanqueBan.asksGrantFresh) == nil, "the askable fresh sign-in, exactly, there")
        try expect(PlanqueBan.names(path: client, text: PlanqueBan.asksGrantFresh) != nil, "the same line in planque's client is banned")
        try expect(PlanqueBan.names(path: asks, text: #"static let fresh = "/v1/accounts/{tenant}/grants/{id}/connect-fresh""#) != nil, "another shape is banned")
        try expect(PlanqueBan.names(path: asks, text: PlanqueBan.asksGrantFresh + "\nlet p = \"/connect-fresh\"") != nil, "a second fresh route beside it is banned")
        // tafs cloud's Later, its own exact line in `SignInNeed` alone; anywhere else, or reshaped, it names a sub-route.
        let need = "Sources/Core/approvals/SignInNeed.swift"
        try expect(PlanqueBan.names(path: need, text: PlanqueBan.tafsCloudLater) == nil, "tafs cloud's Later, exactly, there")
        try expect(PlanqueBan.names(path: client, text: PlanqueBan.tafsCloudLater) != nil, "the same line in planque's client is banned")
        try expect(PlanqueBan.names(path: need, text: #"_ = try await post("/v1/grants/\(g)/sign-in", [:])"#) != nil, "another shape is banned")
    },
    Test("only the DELETE names a grant's route; no source names approve, confirm, a grant's key or a fresh connection") {
        let all = try sources()
        try expect(all.count > 50, "the app's sources: \(all.count)")
        for (path, text) in all {
            if let named = PlanqueBan.names(path: path, text: text) { throw Failure(description: "\(path) names \(named)") }
        }
        // KIFF's draft confirm, the one such path a source names: once, in `KeyAct`, where the security key signs it.
        // planque's approve and confirm, and every grant's sub-route, stay banned.
        let allowedIn = all.filter { $0.text.contains(PlanqueBan.kiffDraftConfirm) }.map { URL(fileURLWithPath: $0.path).lastPathComponent }
        try expectEqual(allowedIn, ["KeyApproval.swift"])
        // The asks tables' two such lines: once each, in `Asks`.
        for line in [PlanqueBan.asksConfirm, PlanqueBan.asksNeverSignIn, PlanqueBan.asksGrantApprove, PlanqueBan.asksGrantFresh] {
            try expectEqual(all.filter { $0.text.contains(line) }.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["Asks.swift"])
        }
        // A KIFF draft's Card term keys, the one other line that names "grants": once, in `HoldAllow`.
        try expectEqual(all.filter { $0.text.contains(PlanqueBan.kiffCardTermKeys) }.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["HoldAllow.swift"])
        // Every line of code that names planque's account routes or a grants list, exactly: the
        // enrolment's root, the grants read (its proof and the source's), the DELETE's path, KIFF's
        // read of a taf's shares, and Download my data's two export reads (`export/mine`, and `export`
        // for an admin), which only this device's proof names: tafs cloud makes the reads.
        // A line built from any of them is a new line, and fails here.
        func code(_ needle: String) -> [String] {
            all.flatMap { file in
                file.text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { $0.contains(needle) && !$0.hasPrefix("//") }
                    .map { "\(URL(fileURLWithPath: file.path).lastPathComponent): \($0)" }
            }.sorted()
        }
        try expectEqual(code("/v1/accounts/"), [
            #"AppConnections.swift: var path: String { "/v1/accounts/\(CloudClient.escaped(tenant))/grants" }"#,
            // The askable grant approve's path, which only an ask to the phone names (`PlanqueBan.asksGrantApprove`).
            // The askable fresh sign-in's path, which only an ask to the phone names (`PlanqueBan.asksGrantFresh`).
            #"Asks.swift: static let planqueFresh = "/v1/accounts/{tenant}/grants/{id}/connect-fresh""#,
            #"Asks.swift: static let planqueGrantApprove = "/v1/accounts/{tenant}/grants/{id}/approve""#,
            #"DataExport.swift: let base = "/v1/accounts/\(CloudClient.escaped(tenant))/export""#,
            #"PlanqueClient.swift: "/v1/accounts/\(CloudClient.escaped(tenant))/grants/\(CloudClient.escaped(grantID))""#,
            #"PlanqueClient.swift: let account = "/v1/accounts/\(CloudClient.escaped(tenant))""#,
            // Account › Chrome's safe routes (#173): `GET chromes` and `DELETE chromes/{id}`, built from `Safe.path`.
            #"PlanqueClient.swift: let uri = "/v1/accounts/\(CloudClient.escaped(tenant))/\(route.path)""#,
            #"PlanqueClient.swift: return try await readProof("/v1/accounts/\(CloudClient.escaped(tenant))/grants", signedBy: sign)"#,
        ])
        try expectEqual(code("/grants"), [
            #"AppConnections.swift: var path: String { "/v1/accounts/\(CloudClient.escaped(tenant))/grants" }"#,
            // KIFF's never-askable list in `Asks`: sharing a taf is a route no ask names (`asks.NeverAskable`), listed to refuse it.
            #"Asks.swift: Route(service: .kiff, method: "POST", path: "/v1/agents/{id}/grants"),"#,
            // The askable fresh sign-in's path, which only an ask to the phone names (`PlanqueBan.asksGrantFresh`).
            #"Asks.swift: static let planqueFresh = "/v1/accounts/{tenant}/grants/{id}/connect-fresh""#,
            #"Asks.swift: static let planqueGrantApprove = "/v1/accounts/{tenant}/grants/{id}/approve""#,
            // KIFF's sharing of a taf's agent, not planque's: an approval KIFF takes from the security key (`KeyAct.share`).
            #"KeyApproval.swift: case .share(let agent, _): return "/v1/agents/\(CloudClient.escaped(agent))/grants""#,
            #"KeyApproval.swift: return "/v1/agents/\(CloudClient.escaped(agent))/grants?\(query)""#,
            #"PlanqueClient.swift: "/v1/accounts/\(CloudClient.escaped(tenant))/grants/\(CloudClient.escaped(grantID))""#,
            #"PlanqueClient.swift: return try await readProof("/v1/accounts/\(CloudClient.escaped(tenant))/grants", signedBy: sign)"#,
            #"Shares.swift: let list: List = try read(try await send("GET", "/v1/agents/\(agent.addingPercentEncoding(withAllowedCharacters: allowed) ?? agent)/grants"))"#,
        ])
        // The two grants reads are read as paths, never added to: nothing follows them but a GET, and one grant's GET alone, its
        // exact line in `AppConnections` (`PlanqueBan.grantAlone`).
        for (path, text) in all {
            let read = path.hasSuffix("Sources/Core/connections/AppConnections.swift") ? text.replacingOccurrences(of: PlanqueBan.grantAlone, with: "") : text
            try expect(!read.contains("path + \"/") && !read.contains("path + \"\\(") && !read.contains("account + "), "\(path) adds to a path")
        }
        try expectEqual(all.filter { $0.text.contains(PlanqueBan.grantAlone) }.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["AppConnections.swift"])
        // `grants/` once, in the client, in the DELETE's path and nowhere else (beside the askable approve's and fresh sign-in's exact lines).
        let naming = all.filter { $0.text.replacingOccurrences(of: PlanqueBan.asksGrantApprove, with: "").replacingOccurrences(of: PlanqueBan.asksGrantFresh, with: "").contains("grants/") }
        try expectEqual(naming.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["PlanqueClient.swift"])
        let client = naming[0].text
        // Six times: the DELETE's path; a Slack door's subscription stopped on planque's safe route (`Safe.deleteTrigger`,
        // deleting a trigger, which takes authority away and is the device key's); Sign in again's live view
        // (`PlanqueBan.siteSignIn`, a named exception); Watch the run's view-only link (`PlanqueBan.startWatch`); and a
        // Your turn's live view and Not now (`PlanqueBan.handView`, `PlanqueBan.handDecline`), each this exact line and no other.
        try expectEqual(client.components(separatedBy: "grants/").count - 1, 6)
        try expect(client.contains(PlanqueBan.siteSignIn), "the third is Sign in again's, exactly")
        try expectEqual(all.filter { $0.text.contains(PlanqueBan.siteSignIn) }.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["PlanqueClient.swift"])
        try expect(client.contains(PlanqueBan.startWatch), "the fourth is Watch the run's, exactly")
        try expectEqual(all.filter { $0.text.contains(PlanqueBan.startWatch) }.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["PlanqueClient.swift"])
        for line in [PlanqueBan.handView, PlanqueBan.handDecline] {
            try expectEqual(all.filter { $0.text.contains(line) }.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["PlanqueClient.swift"])
        }
        try expect(client.contains(#"case .deleteTrigger(let grant, let trigger): return "grants/\(CloudClient.escaped(grant))/triggers/\(CloudClient.escaped(trigger))""#),
                   "the second is the trigger's DELETE")
        try expect(client.contains(#""/v1/accounts/\(CloudClient.escaped(tenant))/grants/\(CloudClient.escaped(grantID))""#), "the DELETE's path, the grant's id last")
        // Two DELETEs in the client: the disconnect's (named twice, signed and sent), and Account › Chrome's unpair (#173,
        // `Safe.unpairChrome`, a safe route of its own). Each signs the empty body.
        try expectEqual(client.components(separatedBy: #""DELETE""#).count - 1, 4)
        try expect(client.contains(#"case .unpairChrome: return "DELETE""#), "the third is the Chrome's unpair")
        try expect(client.contains(#"case .deleteTrigger: return "DELETE""#), "the fourth is a trigger's, a safe route")
        try expect(client.contains(#"method: "DELETE", uri: uri, bodyHash: Self.emptyBodyHash"#), "the DELETE signs no body")
        try expect(client.contains(#"HTTPRequest(method: "DELETE", path: uri"#), "the DELETE is sent as signed")
        // The grants proof stays a read: GET, over the grants list, and nothing else.
        try expect(client.contains(#"method: "GET", uri: path"#), "the grants proof signs a GET")
        // One request to planque's account routes through `send`: the enrolment's.
        let planqueSends = try NSRegularExpression(pattern: #"send\("[A-Z]+", "[^/]"#)
        try expectEqual(planqueSends.numberOfMatches(in: client, range: NSRange(client.startIndex..., in: client)), 1)
        // The DELETE takes its signer: it never arms the client's.
        try expect(!client.contains("self.signer =") && !client.contains("signer = sign"), "the client never arms itself")
    },
    Test("the PlanqueClient is made in one place, and armed to sign only around the enrolment, then cleared") {
        let made = try sources().filter { $0.text.contains("PlanqueClient()") }.map { URL(fileURLWithPath: $0.path).lastPathComponent }
        try expectEqual(made, ["SignedInView.swift"])
        let arming = try sources().filter { $0.text.contains("planque.signer = ") }
        try expectEqual(arming.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["SignedInView.swift"])
        let text = arming[0].text
        try expectEqual(text.components(separatedBy: "planque.signer = account.signMessage").count - 1, 1)
        try expectEqual(text.components(separatedBy: "defer { planque.signer = nil }").count - 1, 1)
        // Armed, then cleared on every path, around the enrolment alone.
        guard let armedAt = text.range(of: "planque.signer = account.signMessage"),
              let enrolAt = text.range(of: "PlanqueEnrolment.enrol(planque: planque") else { throw Failure(description: "the enrolment step") }
        let between = String(text[armedAt.upperBound..<enrolAt.lowerBound])
        try expect(between.contains("defer { planque.signer = nil }"), "cleared on every path once the enrolment ends")
    },
    Test("the DELETE is called from one place, the connections' source, and only after Touch ID") {
        let calling = try sources().filter { $0.text.contains(".disconnect(grantID:") }.map { URL(fileURLWithPath: $0.path).lastPathComponent }
        try expectEqual(calling, ["AppConnections.swift"])
        let ending = try String(contentsOf: URL(fileURLWithPath: "Sources/Core/connections/ConnectionEnding.swift"), encoding: .utf8)
        guard let confirmAt = ending.range(of: "try await confirm(prompt, confirmation(tenant: tenant, ids: ids))"), let deleteAt = ending.range(of: "try await delete(id)") else {
            throw Failure(description: "the ending's steps")
        }
        try expect(confirmAt.lowerBound < deleteAt.lowerBound, "Touch ID comes before the DELETE")
    },
    Test("any other approve or confirm route still fails the ban: planque's, KIFF's elsewhere, or KIFF's spelt another way") {
        let fakes = [
            ("Sources/X.swift", #"let p = "/v1/accounts/t/grants/g1/confirm""#),
            ("Sources/X.swift", #"let p = "/v1/accounts/t/grants/g1/approve""#),
            ("Sources/X.swift", #"let p = "/v1/me/agent-drafts/\(id)/confirm""#),
            // KIFF's line itself, outside `KeyAct`: still banned.
            ("Sources/Other.swift", PlanqueBan.kiffDraftConfirm),
            ("Sources/Core/approvals/KeyApproval.swift", #"return "/v1/me/agent-drafts/" + "x/confirm""#),
            ("Sources/X.swift", #"let l = "grants""#),
            ("Sources/X.swift", #"let p = base + "/sign-in""#),
            // A sub-route in code still fails, with a comment after it or a comment line before it.
            ("Sources/X.swift", #"let p = base + "/chrome" // docs/chrome.md"#),
            ("Sources/X.swift", "/// docs/chrome.md\n" + #"let p = base + "/chrome""#),
        ]
        for (path, text) in fakes {
            try expect(PlanqueBan.names(path: path, text: text) != nil, "\(text) in \(path) slips through")
        }
        // The one allowed line, in `KeyAct`, passes.
        try expectEqual(PlanqueBan.names(path: "Sources/Core/approvals/KeyApproval.swift", text: PlanqueBan.kiffDraftConfirm), nil)
        // A comment naming a doc's path names no route.
        try expectEqual(PlanqueBan.names(path: "Sources/X.swift", text: "    /// kiff/tafs `docs/chrome.md`, \"never an allowing answer\""), nil)
    },
]

/// The never-askable list's two deletion routes in `Asks`, exactly: the deletion guard's one exception.
let asksNeverDeletions = [
    #"Route(service: .kiff, method: "POST", path: "/v1/me/delete"),"#,
    #"Route(service: .tafs, method: "POST", path: "/v1/account/delete"),"#,
]

/// The account's deletion: no source names a deletion route; it's the phone's.
let guardsAccountTests: [Test] = [
    Test("deleting the account is the phone's: no source names a deletion route, and the Delete row only says to approve elsewhere") {
        // KIFF takes a deletion only signed by the session's approval key (`acceptDeletion`, `tafs.delete-account.v2`), and
        // this app signs in with a passkey, so its session holds none: the Delete row sends nothing (docs/account.md, the
        // checklist's DeleteAccountView).
        // One exception, in the open: KIFF's never-askable list in `Asks`, these two exact lines there alone, which refuse
        // an ask for a deletion (KIFF's `asks.NeverAskable`, with the security read's yes). Anywhere else, or reshaped, it fails.
        var texts: [String] = []
        let all = FileManager.default.enumerator(atPath: "Sources")?.compactMap { $0 as? String } ?? []
        for path in all where path.hasSuffix(".swift") {
            var text = try String(contentsOf: URL(fileURLWithPath: "Sources/" + path), encoding: .utf8)
            if path == "Core/approvals/Asks.swift" { for line in asksNeverDeletions { text = text.replacingOccurrences(of: line, with: "") } }
            texts.append(text)
        }
        for line in asksNeverDeletions {
            try expectEqual(all.filter { $0.hasSuffix(".swift") }.filter {
                (try? String(contentsOf: URL(fileURLWithPath: "Sources/" + $0), encoding: .utf8))?.contains(line) == true
            }, ["Core/approvals/Asks.swift"])
        }
        try expect(!texts.isEmpty, "the sources were read")
        for route in ["/v1/account/delete", "/v1/me/delete", "delete-account.v", "eraseAccount"] {
            try expect(!texts.contains { $0.contains(route) }, "a source names \(route)")
        }
        let view = try String(contentsOf: URL(fileURLWithPath: "Sources/App/account/KiffAccountView.swift"), encoding: .utf8)
        try expect(view.contains(#"AccountRow.action(words.line("settings.delete_account.row"), color: Theme.no) { deleteRefused = true }"#),
                   "the row's click only sets what it says")
        try expect(view.contains(#"words.line("settings.delete_account.elsewhere")"#), "it says where the account can be deleted")
    },
]

/// One layout on every app (kiff/tafs `docs/parity.md`): a page's column is set only through `pageColumn`, centred and capped
/// by `PageColumn`, so no page sets a cap of its own or goes back to a column pinned to the left.
let guardsLayoutTests: [Test] = [
    Test("every page's column comes from pageColumn: no source but Components sets a page cap of its own") {
        let caps = try NSRegularExpression(pattern: #"\.frame\(maxWidth: (720|980|640|1100|1180)\b"#)
        var setOwn: [String] = []
        for (path, text) in try sources() where !path.hasSuffix("Sources/App/base/Components.swift") {
            if caps.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) > 0 {
                setOwn.append(URL(fileURLWithPath: path).lastPathComponent)
            }
        }
        try expectEqual(setOwn, [])
        let pages = try sources().filter { $0.text.contains(".pageColumn(.") }.map { URL(fileURLWithPath: $0.path).lastPathComponent }.sorted()
        try expectEqual(pages, ["AccountView.swift", "AlertsView.swift", "AppConnectionsView.swift", "BrandView.swift", "BriefView.swift", "CalendarView.swift",
                                "ChromesView.swift", "ConnectAppsView.swift", "Devices.swift", "KiffAccountView.swift", "LanguagePicker.swift",
                                "NeedsYou.swift", "OverviewView.swift", "PeopleView.swift", "RecipeGalleryView.swift", "UsageView.swift"])
    },
]

/// Code carries no raw direction control or mark (U+202A–U+202E, U+2066–U+2069, U+200E, U+200F, U+061C): one can make a line
/// read other than it runs. A test that needs one writes its escape (`\u{202E}`, `\#u{202E}` in a raw string), so the
/// character is in the value, not the file. The app's words come from kiff/tafs's strings, not from these folders.
enum DirectionControls {
    static let scalars: Set<UInt32> = [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069, 0x200E, 0x200F, 0x061C]
    static let kinds: Set<String> = ["swift", "sh", "py", "yml", "yaml"]

    /// Each `path:line` holding one, under `root`'s folders. It fails closed: a folder it must read that isn't there, or a
    /// file it can't read as UTF-8, is a finding too, never a pass.
    static func found(root: URL, folders: [String], required: Set<String>) -> [String] {
        var found: [String] = []
        for folder in folders {
            let url = root.appendingPathComponent(folder)
            guard FileManager.default.fileExists(atPath: url.path),
                  let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else {
                if required.contains(folder) { found.append("\(folder): not there to read") }
                continue
            }
            for case let file as URL in walk where kinds.contains(file.pathExtension) {
                guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                    found.append("\(file.path): not readable as UTF-8")
                    continue
                }
                for (n, line) in text.components(separatedBy: "\n").enumerated()
                    where line.unicodeScalars.contains(where: { scalars.contains($0.value) }) {
                    found.append("\(file.path):\(n + 1)")
                }
            }
        }
        return found
    }
}

let guardsTextTests: [Test] = [
    Test("no code file in Sources, Tests, scripts or the workflows holds a raw direction control or mark; tests write its escape") {
        let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        try expectEqual(DirectionControls.found(root: here, folders: ["Sources", "Tests", "scripts", ".github"], required: ["Sources", "Tests"]), [])
    },
    Test("the direction check fails closed: a planted control, a missing folder and an unreadable file are each found") {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bidi-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try Data("let ok = 1\nlet x = \"a\u{202E}b\"\n".utf8).write(to: root.appendingPathComponent("Sources/Planted.swift"))
        try Data([0xFF, 0xFE, 0x00]).write(to: root.appendingPathComponent("Sources/Broken.swift"))
        let found = DirectionControls.found(root: root, folders: ["Sources", "Tests"], required: ["Sources", "Tests"])
        try expect(found.contains { $0.hasSuffix("Sources/Planted.swift:2") }, "the planted U+202E: \(found)")
        try expect(found.contains { $0.hasSuffix("Broken.swift: not readable as UTF-8") }, "the unreadable file: \(found)")
        try expect(found.contains("Tests: not there to read"), "the missing folder: \(found)")
        try expectEqual(found.count, 3)
    },
    Test("a screen draws a looked-up line through `words.line`, never the bare lookup, so a right-to-left line gets its mark when drawn") {
        // The bare lookup in a `Text`, a control's label (Button, Label, Toggle, Picker, Menu, TextField, Link), a dialog's
        // title or a titled component would lay an Urdu line that starts with "Coach" or "tafs" out left to right
        // (`Words.drawn`, docs/languages.md); a line that leaves the screen keeps the bare lookup.
        let bare = try NSRegularExpression(pattern: #"(Text\((verbatim:)?|Button\(|Label\(|Toggle\(|Picker\(|Menu\(|TextField\(|Link\(|\.help\(|\.confirmationDialog\(|\.alert\(|\btitle: |\btext: |\blabel: |AccountRow\.\w+\()\s*words(\.count)?\("#)
        // A lookup as one side of a choice in a `Text` (`a ? words(…) : …`, `x ?? words(…)`) is drawn as the screen's line too.
        // One that's a value inside another line's values (`["taf": name ?? words(…)]`) stays bare, as does a line drawn
        // whole through `words.drawn`.
        let choice = try NSRegularExpression(pattern: #"Text\((verbatim:\s*)?[^\n]*?(\?\?| \?| :)\s*words(\.count)?\("#)
        var found: [String] = []
        for (path, text) in try sources() where path.contains("Sources/App/") {
            for (n, line) in text.components(separatedBy: "\n").enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                if bare.firstMatch(in: line, range: range) != nil { found.append("\(path):\(n + 1)") }
                if let m = choice.firstMatch(in: line, range: range), !line.contains("words.drawn("),
                   let upTo = Range(m.range, in: line),
                   line[..<upTo.upperBound].filter({ $0 == "[" }).count <= line[..<upTo.upperBound].filter({ $0 == "]" }).count {
                    found.append("\(path):\(n + 1) (a choice)")
                }
            }
        }
        try expectEqual(found, [])
    },
]

/// Every top-level type a file declares (`class`, `struct`, `enum`, `protocol`, `typealias`, `actor`), after any
/// attributes (`@MainActor`) and modifiers on its line: what the one test module compiles side by side.
func topLevelTypes(_ text: String) -> [String] {
    let declaration = try! NSRegularExpression(
        pattern: #"^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:private|fileprivate|public|internal|package|open|final|indirect|nonisolated)\s+)*(?:class|struct|enum|protocol|typealias|actor)\s+([A-Za-z_][A-Za-z0-9_]*)"#,
        options: [.anchorsMatchLines])
    return declaration.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
        Range($0.range(at: 1), in: text).map { String(text[$0]) }
    }
}

/// The tests compile in one module with the app's sources, and `test.sh` builds only the parts a change names: a test
/// type that takes a name the sources declare breaks the build of its own part alone, which a change elsewhere never
/// builds (tafs-macos#449's `Asked`, redeclared by two Mac-only tests). So no test declares a top-level type by a
/// name a source declares, `private` or not.
let guardsNameTests: [Test] = [
    Test("no test file declares a top-level type by a name the app's sources declare, Mac-only tests included") {
        func files(_ root: String) -> [(path: String, text: String)] {
            (FileManager.default.enumerator(atPath: root)?.compactMap { $0 as? String } ?? [])
                .filter { $0.hasSuffix(".swift") }
                .compactMap { path in (try? String(contentsOf: URL(fileURLWithPath: root + "/" + path), encoding: .utf8)).map { (root + "/" + path, $0) } }
        }
        let sources = files("Sources"), tests = files("Tests")
        try expect(sources.count > 50 && tests.count > 50, "the sources and tests were read")
        let declared = Set(sources.flatMap { topLevelTypes($0.text) })
        try expect(declared.contains("Asked") && declared.contains("Offering"), "the reader finds the sources' types")
        let clashes = tests.flatMap { file in topLevelTypes(file.text).filter(declared.contains).map { "\(file.path): \($0)" } }
        try expectEqual(clashes, [])
        // The reader, planted: a test's private class by a source's name is found; a nested type or a comment isn't.
        try expectEqual(topLevelTypes("private final class Asked: @unchecked Sendable { var n = 0 }"), ["Asked"])
        // With an attribute or a modifier before the keyword, on its line: `@MainActor`, `open`, `nonisolated`.
        try expectEqual(topLevelTypes("@MainActor private final class Asked {}"), ["Asked"])
        try expectEqual(topLevelTypes("@available(macOS 12, *) open class Asked {}\nnonisolated final class Line {}"), ["Asked", "Line"])
        try expectEqual(topLevelTypes("struct A {\n    struct Asked {}\n}\n// class Offering"), ["A"])
    },
    Test("no sign-in starts without the ticked Terms version: no source has KIFF's device-code sign-in, and Continue sends the version") {
        // The welcome's tick and Continue are the Mac's one way to sign in with KIFF (`signInInApp`, then `appToken`
        // with the ticked version). The device-code sign-in sent no version; it went with its screen, and this goes red
        // if its route comes back.
        // Sign-out (`/v1/auth/device/logout`) stays: it ends a session, it starts none.
        let old = try sources().filter { $0.text.contains("/v1/auth/device/start") || $0.text.contains("/v1/auth/device/token") }.map(\.path)
        try expectEqual(old, [])
        let client = try String(contentsOfFile: "Sources/Core/pairing/Client.swift", encoding: .utf8)
        try expect(client.contains(#""terms_version": termsVersion"#), "appToken sends the ticked Terms version")
    },
]
