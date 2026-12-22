import Foundation

/// An approval card's Approve, as the iPad's `AppModel.approve(_:shown:shownDraft:)` (kiff/tafs#413), for the steps
/// this Mac can sign: **the Card's** (`cards`), KIFF's draft confirm, which KIFF takes from this Mac's security key
/// (kiff/cloud `confirmDraft`, the policy's passkey path); and **tafs cloud's built Cards** (`built_cards`, 3.2 step 4),
/// one KIFF draft request (`POST /v1/me/agent-drafts`), which KIFF's policy takes from a passkey session's assertion as an
/// approval by its body (kiff/cloud `PhoneApprovalByBodyRules`, `createDraft`'s `criticallySigned`). The connection's step
/// (`connect`) is planque's routine route, which takes the phone's approval key only, so it stays the phone's.
///
/// tafs cloud decides each step. The Mac asks (`approval`, with its planque read proof), and tafs cloud answers:
/// - `answered`: done, with its note;
/// - `read_again`: what the card showed is out of date;
/// - `sign`: one ask.
///
/// The Mac signs an ask only when it's the Card's, for the draft and version the card drew, and its message is exactly
/// the one this Mac builds itself (`cardsMessage`). Then it confirms the draft on the key and reports what came of it
/// (`approvalReport`, signed by the device key). Any other ask is refused and nothing is signed.
enum SetupApproval {
    struct Decision: Decodable, Equatable {
        struct Ask: Decodable, Equatable {
            /// KIFF's draft to confirm, at exactly this version.
            struct KIFF: Decodable, Equatable { let draft: String; let version: String }
            let id: String
            /// `connect`, `cards` or `built_cards`.
            let step: String
            /// The exact message the step stands for, which this Mac rebuilds and compares (empty for `built_cards`).
            let message: String
            /// What the prompt says.
            let reason: String
            var kiff: KIFF?
            /// The `built_cards` step's request (`Built`), read from the answer's own bytes by `CloudClient.approval`, never
            /// decoded here: nil for any other step, and for one that isn't read whole.
            var built: Built? = nil
            enum CodingKeys: String, CodingKey { case id, step, message, reason, kiff }

            /// tafs cloud's Cards built from what the owner agreed, as one request (`built_cards`, 3.2 step 4,
            /// docs/secure-connection.md in kiff/tafs), as the iPhone's `Ask.Built`: KIFF's draft route and tafs cloud's body.
            /// This Mac writes the body as its own canonical JSON, asks KIFF itself for its words for exactly those bytes, and
            /// signs them (`kiff.request.v1`) only once they hold to that preview (`SignCheck.draft`). tafs cloud's own
            /// `preview` is never read. Read strictly (`read`): a key the ask doesn't have, another scheme, a message to sign, a
            /// request of another shape, a key written twice, a body with no agent: none, and the step is refused, never signed.
            struct Built: Equatable {
                let method: String
                let path: String
                /// The body as tafs cloud wrote it: never signed as is, only as its canonical JSON (`JCS.canonical`).
                let body: Data
                /// The body's `agent_id`.
                let agent: String

                static let scheme = "kiff.request.v1"
                static let askKeys: Set<String> = ["id", "step", "scheme", "message", "request", "preview", "reason", "key"]
                static let requestKeys: Set<String> = ["id", "method", "path", "body"]

                /// The step's ask, from its bytes in tafs cloud's answer.
                static func read(_ ask: Data) -> Built? {
                    guard ReceiptJSON.keysAreUnique(in: ask), let fields = (try? JSONSerialization.jsonObject(with: ask)) as? [String: Any],
                          Set(fields.keys).isSubset(of: askKeys),
                          fields["step"] as? String == SetupApproval.builtCards, fields["scheme"] as? String == scheme,
                          fields["message"] as? String == "",
                          let rawRequest = ReceiptJSON.value(of: "request", in: ask), ReceiptJSON.keysAreUnique(in: rawRequest),
                          let request = (try? JSONSerialization.jsonObject(with: rawRequest)) as? [String: Any],
                          Set(request.keys) == requestKeys, request["id"] as? String == "draft",
                          let method = request["method"] as? String, let path = request["path"] as? String,
                          let body = ReceiptJSON.value(of: "body", in: rawRequest), ReceiptJSON.keysAreUnique(in: body),
                          let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
                          let agent = object["agent_id"] as? String, !agent.isEmpty else { return nil }
                    return Built(method: method, path: path, body: body, agent: agent)
                }
            }
        }
        let outcome: String
        var note: String?
        var ask: Ask?
        var session: String?
    }

    /// Approve clicked: what the card showed, so tafs cloud compares it with what KIFF holds now.
    struct AskBody: Encodable, Equatable {
        /// planque's grant the card names; none for a taf with no app (it's left out of the body, not sent as null).
        var grant: String?
        var draft: String?
        var shownDraft: String?
        var session: String?
        /// The steps this Mac can sign beyond connect and cards: `["built_cards"]` where the card drew its Card
        /// (`canSign`), else none (left out of the body). tafs cloud never answers an app a step it didn't say it can act on.
        var can: [String]? = nil
        enum CodingKeys: String, CodingKey { case grant, draft, shownDraft = "shown_draft", session, can }
    }

    /// What came of the call: never an answer, only what happened.
    struct ReportBody: Encodable, Equatable {
        let result: String
        var why: String?
        var session: String?
        /// `built_cards`: the draft KIFF made from the signed request, by its id as KIFF answered it.
        var draft: String? = nil
    }

    /// The approval step tafs cloud asks for its Cards built from what the owner agreed: one KIFF draft request, signed as
    /// given (`kiff.request.v1`), shown as KIFF's own preview of it first.
    static let builtCards = "built_cards"
    /// KIFF's draft route, the one place a `built_cards` request may go.
    static let builtCardsPath = CoachStart.draftPath
    /// KIFF's preview of a draft's exact bytes, storing nothing, read with this Mac's own session.
    static let previewPath = CoachStart.draftPath + "/preview"

    /// Whether the card drew the Card it would sign, as the iPhone's `cardDrawn`: the draft was read, holds tools, the card
    /// shows its lines (KIFF's by category when it serves them, else its Cards' own), and it's at the version shown.
    static func cardDrawn(_ draft: AccountClient.Draft?, shownDraft: String?) -> Bool {
        guard let draft, let shownDraft, draft.noTools != true, !draft.wordsMissing,
              !(draft.mayDo?.isEmpty ?? true) || !draft.lines().isEmpty else { return false }
        return draft.version == shownDraft
    }

    /// What this Mac says it can sign beyond connect and cards (`AskBody.can`), as the iPhone's `canSign`: tafs cloud's built
    /// Cards, only where the card drew Coach's draft at the version shown, over a grant (never a taf with no app), as
    /// Windows' `offerBuilt`:
    /// - only over a browser the allow-list takes (`browserOffersBuilt`: none, or the hosted one, with no driver), never
    ///   the owner's own Chrome, whose approve needs the Chrome's own signed sites, nor any other driver or one unread;
    /// - only where planque's digest matched what the grant covers (`digestMatches == true`, nil or false never);
    /// - never where planque sent a `setup_reads_ask` at all (`setupReadsAskSent`), which the phone answers;
    /// - only for the grant the card drew: its digest at the tap is the one shown (`shownDigest`), as the other apps'.
    /// Else nil, and nothing is said: tafs cloud asks the `cards` step as before.
    static func canSign(grant: AppConnections.Grant?, drawn: AccountClient.Draft?, shownDraft: String?, shownDigest: String?) -> [String]? {
        guard let grant, grant.browserOffersBuilt, grant.digestMatches == true, !grant.setupReadsAskSent, grant.reask == nil,
              let shownDigest, !shownDigest.isEmpty, grant.digest == shownDigest,
              cardDrawn(drawn, shownDraft: shownDraft) else { return nil }
        return [builtCards]
    }

    /// Whether this tap may sign `step`: `built_cards` only when the `can` it sent named it; `connect` and `cards` as before.
    static func stepWasOffered(_ step: String, can: [String]?) -> Bool {
        step != builtCards || (can ?? []).contains(step)
    }

    /// A `built_cards` ask's request, when it's the one this step may sign: read whole (`Built.read`), and `POST
    /// /v1/me/agent-drafts`, which this Mac sends to KIFF's own API, never to tafs cloud. Nil otherwise.
    static func builtCardsRequest(_ ask: Decision.Ask) -> Decision.Ask.Built? {
        guard ask.step == builtCards, let built = ask.built, built.method == "POST", built.path == builtCardsPath else { return nil }
        return built
    }

    /// What this Mac makes of the canonical bytes it would sign, against KIFF's own preview of them, before anything is drawn.
    enum BuiltCardsCheck: Equatable {
        /// Draw KIFF's title and each Card's lines, and sign exactly those bytes on the sheet's Approve.
        case sign(title: String, lines: [[String]])
        /// Nothing is drawn or signed; `why` is a word key, said on the card.
        case refused(why: String)
    }

    /// Shown = signed for built Cards, as the iPhone's `builtCardsCheck`: `bytes` (the body's canonical JSON) held to `preview`,
    /// KIFF's answer to this Mac's own preview of them (nil: it failed), for `agent`, the agent of the draft the card shows as
    /// this Mac read it (nil: unread, so nothing is), and `draft` and `version`, that draft's id and the version the card showed,
    /// which a `replaces` in the body must name. `SignCheck.draft` holds a draft's keys, the agent at the top and as every
    /// Card's `subject`, KIFF's digests and every Card worded. KIFF's `card_title` must be there too. Words missing are said
    /// in "can't be approved" words; anything else is not this card's, so this device can't approve it.
    static func builtCardsCheck(_ bytes: Data, preview: Data?, agent: String?, draft: String? = nil, version: String? = nil) -> BuiltCardsCheck {
        let notThis = BuiltCardsCheck.refused(why: "approval.device_can_not_approve_approve")
        let missing = BuiltCardsCheck.refused(why: "approval.card_words_missing")
        guard let agent, !agent.isEmpty else { return notThis }
        let said: [[String]]
        switch SignCheck.draft(bytes, preview: preview, expected: .init(agent: agent, draft: draft, version: version)) {
        case .refuse(let why): return why == "unworded" ? missing : notThis
        case .sign(let lines): said = lines
        }
        // KIFF's title, and each Card's lines, as drawn: a title or a Card with nothing visible left is never drawn blank.
        guard let preview, case .object(let p)? = try? JCS.parse(preview), case .string(let raw)? = p["card_title"],
              let title = Offering.visible(raw) else { return missing }
        let lines = said.map { $0.compactMap(Offering.visible) }
        guard !lines.contains(where: \.isEmpty) else { return missing }
        return .sign(title: title, lines: lines)
    }

    /// The Card step's message, as the iPad's `expectedApprovalMessage` builds it for `cards`.
    static func cardsMessage(tenant: String, draft: String, version: String) -> String {
        "tafs.cards.v1|\(tenant)|\(draft)|\(version)"
    }

    /// Whether this Mac signs `ask`: the Card's step only, for the draft the card names at the version it drew, with
    /// exactly the message this Mac builds. Anything else, the connection's step above all, is never signed here.
    static func signsHere(_ ask: Decision.Ask, draft: String?, shownDraft: String?, tenant: String) -> Bool {
        guard ask.step == "cards", let k = ask.kiff, let draft, let shownDraft,
              k.draft == draft, k.version == shownDraft else { return false }
        return ask.message == cardsMessage(tenant: tenant, draft: draft, version: shownDraft)
    }

    /// Whether a card offers Approve here: an approval whose connection is already made, whose Card comes next and is
    /// drawn from KIFF's draft at a version. Its connection's own approval stays the phone's.
    static func offered(connected: Bool, cardNext: Bool, draft: String?, shownDraft: String?, noApp: Bool = false,
                        signsCard: Bool = false, draftHasNoCards: Bool = false) -> Bool {
        // tafs cloud decides which step a fingerprint signs (`signs`, docs/chat.md); this Mac never infers it.
        // A taf with no app (a door-only taf) has no connection, so its fingerprint signs the Card itself:
        // `signs.card == true`. A card with a grant signs its connection first and the Card next: `signs.card == false`.
        // And its draft, as drawn, has no Card: a door-only taf's agent holds no tool.
        if noApp { return signsCard && draftHasNoCards && draft != nil && shownDraft != nil }
        return cardNext && connected && draft != nil && shownDraft != nil
    }

    /// Whether a taf with no app's approval offers Approve here, as the iPad's `noAppApprovable`, Windows' `NoAppApprovable`
    /// and Android's, row for row (kiff/tafs `vectors/approve-offered.json`, at the pin). Such a card names KIFF's draft and
    /// no grant, so nothing of planque's says what it approves. Two sources must agree:
    /// - tafs cloud's checked words: a title and a text that draw something, and the draft's version they were read at
    ///   (`draft_version`), only under its mark that this approval signs the Card (`signs.card == true`);
    /// - this Mac's own read of KIFF's draft: the card's own, still a draft (`status == "draft"`, as tafs cloud takes it, so
    ///   neither a signed one nor a discarded or confirming one), at that very version, its Cards read and none.
    /// A draft whose Cards weren't read (`cards` null or absent) is never taken as holding none, and one holding any Card
    /// offers nothing: tafs cloud's item Cards, which the phones approve here, aren't drawn on this Mac yet.
    static func noAppApprovable(_ card: Thread.Card, draft: AccountClient.Draft?) -> Bool {
        func blank(_ s: String?) -> Bool { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard card.type == "approval", blank(card.grant), let id = card.draft, !blank(id), card.signs?.card == true,
              let title = card.title, Offering.visible(title).map(blank) == false,
              let text = card.text, Offering.visible(text).map(blank) == false,
              let version = card.draftVersion, !blank(version),
              let draft, draft.id == id, draft.status == "draft", draft.version == version,
              let cards = draft.cards, cards.isEmpty else { return false }
        return true
    }
}

extension CloudClient {
    /// Approve clicked on an approval card (`POST /v1/tafs/{taf}/components/{component}/approval`), with this Mac's
    /// planque read proof so tafs cloud reads planque's grant as this device.
    func approval(taf: String, component: String, body: SetupApproval.AskBody, proof: String?) async throws -> SetupApproval.Decision {
        let path = "/v1/tafs/\(Self.escaped(taf))/components/\(Self.escaped(component))/approval"
        let answer = try await post(path, body: body, headers: proof.map { ["Planque-Device-Signature": $0] } ?? [:])
        var decision: SetupApproval.Decision = try decoded(answer)
        // The built_cards step's request, read from the answer's own bytes: its body is previewed and signed as its canonical JSON.
        if decision.ask?.step == SetupApproval.builtCards {
            decision.ask?.built = ReceiptJSON.value(of: "ask", in: answer).flatMap(SetupApproval.Decision.Ask.Built.read)
        }
        return decision
    }

    /// What came of the ask (`POST …/approval/{ask}`), signed as a KIFF request by the device key (`sign`, over the
    /// exact bytes sent), with a fresh planque read proof. tafs cloud answers Coach, and says what it answered.
    func approvalReport(taf: String, component: String, ask: String, body: SetupApproval.ReportBody, proof: String?,
                        sign: (HTTPRequest) throws -> String) async throws -> SetupApproval.Decision {
        let path = "/v1/tafs/\(Self.escaped(taf))/components/\(Self.escaped(component))/approval/\(Self.escaped(ask))"
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var request = HTTPRequest(method: "POST", path: path, headers: [
            "Authorization": "Bearer \(session.accessToken)", "Accept": "application/json", "Accept-Language": language,
            "User-Agent": "tafs-macos", "X-Tafs-App": CloudClient.app(), "Content-Type": "application/json",
        ], body: try encoder.encode(body))
        request.headers["KIFF-Device-Signature"] = try sign(request)
        if let proof { request.headers["Planque-Device-Signature"] = proof }
        let (status, answer) = try await transport.send(request)
        guard (200..<300).contains(status) else { throw CloudRefusal(status: status, body: answer) }
        let decision: SetupApproval.Decision = try decoded(answer)
        return decision
    }
}

extension AccountClient {
    /// KIFF's own words for a draft as `draft`'s exact bytes would submit it, storing nothing (`POST
    /// /v1/me/agent-drafts/preview`, as the iPhone's and Android's `previewDraft`): its Cards with their lines, its title and
    /// its digests, which the shown = signed check holds those same bytes to before this Mac signs them. Read with this Mac's
    /// own session, never signed: it grants nothing.
    func previewDraft(_ draft: Data) async throws -> Data {
        try await send("POST", SetupApproval.previewPath, body: draft)
    }

    /// tafs cloud's built Cards, sent to KIFF as signed (`built_cards`): exactly `body`, the bytes the security key's
    /// `assertion` approved over `kiff.request.v1` (`KeyAct.submitBuiltCards`), in `KIFF-Passkey-Assertion` and nothing else.
    /// Answers KIFF's new draft's id; a refusal is KIFF's (`KIFFError`).
    func submitBuiltCards(_ body: Data, assertion: String) async throws -> String {
        let request = HTTPRequest(method: "POST", path: SetupApproval.builtCardsPath, headers: [
            "Authorization": "Bearer \(session.accessToken)", "Accept": "application/json", "Content-Type": "application/json",
            "Accept-Language": language, "User-Agent": "tafs-macos", Passkeys.headerName: assertion,
        ], body: body)
        let (status, answer) = try await transport.send(request)
        guard (200..<300).contains(status) else { throw KIFFError(status: status, body: answer) }
        let made: AgentDraft = try read(answer)
        return made.id
    }
}
