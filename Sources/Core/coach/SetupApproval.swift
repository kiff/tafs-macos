import Foundation

/// An approval card's Approve, as the iPad's `AppModel.approve(_:shown:shownDraft:)` (kiff/tafs#413), for the one step
/// this Mac can sign: **the Card's** (`cards`), KIFF's draft confirm, which KIFF takes from this Mac's security key
/// (kiff/cloud `confirmDraft`, the policy's passkey path). The connection's step (`connect`) is planque's routine
/// route, which takes the phone's approval key only, so it stays the phone's.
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
            /// `connect` or `cards`.
            let step: String
            /// The exact message the step stands for, which this Mac rebuilds and compares.
            let message: String
            /// What the prompt says.
            let reason: String
            var kiff: KIFF?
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
        enum CodingKeys: String, CodingKey { case grant, draft, shownDraft = "shown_draft", session }
    }

    /// What came of the call: never an answer, only what happened.
    struct ReportBody: Encodable, Equatable {
        let result: String
        var why: String?
        var session: String?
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
        noApp(card, draft: draft, signedToo: false)
    }

    /// The same check as `noAppApprovable`, on a draft that's signed already while its card still waits, as Windows'
    /// `NoAppTapped`: tafs cloud never heard of that signature, so a tap tells it, and nothing is signed again.
    static func noAppTapped(_ card: Thread.Card, draft: AccountClient.Draft?) -> Bool {
        noApp(card, draft: draft, signedToo: true)
    }

    private static func noApp(_ card: Thread.Card, draft: AccountClient.Draft?, signedToo: Bool) -> Bool {
        guard card.type == "approval", blank(card.grant), let id = card.draft, !blank(id), card.signs?.card == true,
              let title = card.title, Offering.visible(title).map(blank) == false,
              let text = card.text, Offering.visible(text).map(blank) == false,
              let version = card.draftVersion, !blank(version),
              let draft, draft.id == id, draft.status == "draft" || signedToo && draft.signed, draft.version == version,
              let cards = draft.cards, cards.isEmpty else { return false }
        return true
    }

    private static func blank(_ s: String?) -> Bool { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Whether a no-app card is asked of the phone (`phoneCardAsk`): marked signable, at the draft's version, still a draft,
    /// its Cards read and some, each drawn from KIFF's lines. None (the table's N1) isn't, until the phones people have draw it.
    static func noAppAskable(_ card: Thread.Card, _ draft: AccountClient.Draft) -> Bool {
        guard card.signs?.card == true, let version = card.draftVersion, !blank(version), version == draft.version,
              draft.status == "draft", let cards = draft.cards, !cards.isEmpty else { return false }
        // tafs cloud's text is said of a draft with no Card: beside Cards it isn't so, and the phones approve nothing over it.
        guard blank(card.text) else { return false }
        return !(draft.mayDo?.lines ?? []).isEmpty
    }

    /// A taf with no app whose Card the phone's own Coach approves (`noAppTapped`: its words, its version, a draft whose Cards
    /// are read and none), on a Mac that can't sign it: the card says to approve it on the phone, which is true there, in place
    /// of "on another device". Never asked of the phone from here until the phones draw that ask (`phoneCardAsk`).
    static func noAppOnPhone(_ card: Thread.Card, draft: AccountClient.Draft?) -> Bool {
        blank(card.grant) && noAppTapped(card, draft: draft)
    }

    /// Whether a connection's approve is asked of the phone (the shared table's C rows): an approval, or a sign-in card (the
    /// phone that approves it opens the app's own page and finishes there, C16), waiting on the person, not replaced, and
    /// approving the connection alone (`connectionAlone`); planque's request for it listed, nobody's answer yet: its sign-in
    /// still to come, or held already (a second taf on an app that's signed in), then only once its tools are chosen, which is
    /// when planque takes the approve (`connectors.go`, `approveConnector`); not asked again for Setup's reads, which no phone
    /// draws (C9); its digest checked here, and not the person's own Chrome.
    static func grantAskable(_ card: Thread.Card, grant: AppConnections.Grant?, replaced: Bool) -> Bool {
        guard card.type == "approval" || card.type == "sign_in", card.waitsForPerson, connectionAlone(card), !replaced,
              let grant, grant.id == card.grant, grant.status == "pending", grant.signedIn != true || !grant.tools.isEmpty,
              (grant.setupReadsAsk?.digest ?? "").isEmpty, grant.digestMatches == true, !grant.usesOwnChrome, grant.digest != nil
        else { return false }
        return true
    }

    /// Whether a card's approve is its connection's alone: it names no draft, or tafs cloud marked that its Card comes next
    /// and this approve still takes something (`signs.card` false, `takes` not "none": the shared table's C17, a second taf on
    /// a connected app, its draft on the card already), as Windows' `ConnectionAlone`. A mark that takes nothing (J3, J4: the
    /// job's draft changed or confirmed) asks nothing.
    static func connectionAlone(_ card: Thread.Card) -> Bool {
        guard card.draft != nil else { return true }
        guard let signs = card.signs, signs.card == false else { return false }
        return signs.takes != "none"
    }

    /// Where this Mac can't sign, whether the taf's own Card may be asked of the phone, as tafs-windows' `PhoneCardAsk`: an
    /// approval waiting on the person, unanswered or failed, not replaced, whose Card is drawn here whole from this Mac's own
    /// read of KIFF's draft (the card's own, still a draft or signed already), once its app is connected (planque's grant,
    /// the card's own, not asked again for Setup's reads) or named among the draft's `connections` at planque's digest (one
    /// card for the whole job); a taf with no app whose Cards KIFF's lines draw, marked signable at the version read here (`noAppAskable`). Never
    /// with the person's own kinds picked: the phone confirms the draft as it stands, so they'd be lost. A Card signed
    /// already keeps its Approve: tafs cloud never heard of it, and answers that tap before any phone is asked.
    static func phoneCardAsk(_ card: Thread.Card, state: ApprovalLines.State, replaced: Bool, grant: AppConnections.Grant?,
                             draft: AccountClient.Draft?, picksKinds: Bool) -> Bool {
        guard card.type == "approval", card.waits == "owner", state == .needsYou || state.isFailure, !replaced, !picksKinds,
              let id = card.draft, let draft, draft.id == id, draft.status == "draft" || draft.signed else { return false }
        // With no app (the shared table's N rows): a draft holding Cards with KIFF's lines for them, read whole (N5, N7), is
        // handed to the phone, which draws them, when tafs cloud marked it signable at the version read here. A draft holding
        // no Card (N1) isn't: the phones people have draw no computer's ask to confirm a draft with nothing in it, so it
        // would end there; the card says to approve it on the phone, whose own Coach offers Approve (`noAppOnPhone`).
        if blank(card.grant) { return noAppAskable(card, draft) }
        guard ApprovalLines.drawsDraft(card, draft), let grant, grant.id == card.grant, grant.reask == nil else { return false }
        // A draft that names the connections its one yes makes decides first, whatever this card's own app: a line of KIFF's
        // for each app it connects, or nothing is asked (what's signed would be more than was read).
        let connects = draft.connections ?? []
        let said = (draft.mayDo?.lines ?? []).filter { $0.category == "connection" }.count
        guard said >= connects.count else { return false }
        // Connected as planque last read it here, or as the card itself says (`connection.done`) with a mark of what's signed:
        // a connection approved on the phone after this Mac read planque leaves the Card its button, and planque is read again
        // (`CoachModel.named`), as Linux's.
        if grant.connected || (card.connected && card.signs?.card != nil) { return !(draft.cards ?? []).isEmpty }
        // One card for the whole job, its app not connected yet (the shared table's J1): asked when KIFF's own draft, still a
        // draft, names this card's app at the digest planque's request has now, so the one yes on the Card connects it too.
        // Another app's draft (J2), another digest (J3), one confirmed already (J4) or one that names none (K3): nothing.
        // planque's digest checked here (`digestMatches`), so what's signed is what was read, as Linux's `AgentDraft::connects`.
        // The draft names it by its request's own digest, never the listed one, which covers words in this reader's language.
        guard grant.status == "pending", draft.status == "draft", let digest = grant.requestDigest, grant.digestMatches == true,
              connects.contains(where: { $0.grant == grant.id && $0.digest == digest }) else { return false }
        return !(draft.cards ?? []).isEmpty
    }
}

extension CloudClient {
    /// Approve clicked on an approval card (`POST /v1/tafs/{taf}/components/{component}/approval`), with this Mac's
    /// planque read proof so tafs cloud reads planque's grant as this device.
    func approval(taf: String, component: String, body: SetupApproval.AskBody, proof: String?) async throws -> SetupApproval.Decision {
        let path = "/v1/tafs/\(Self.escaped(taf))/components/\(Self.escaped(component))/approval"
        let answer = try await post(path, body: body, headers: proof.map { ["Planque-Device-Signature": $0] } ?? [:])
        let decision: SetupApproval.Decision = try decoded(answer)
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
