import Foundation

/// Starting Coach for the account, as the iPad's `startSetup` (`AppModel.swift:7556-7635`) and
/// Windows' `CoachStart.StartAsync` on its passkey route (tafs-windows#65): planque first, then,
/// for an account with no Coach, Setup's draft with no tools, whose key tafs cloud claims.
///
/// On macOS 12 the draft is approved by **this Mac's security key** (`PasskeySession`), as Windows
/// approves it with its passkey: the PIN sheet, then the key's touch, over exactly the draft sent.
/// That one approval is the confirmation, made before anything is enrolled or sent, as Windows'
/// Windows Hello and the iPad's one Face ID. **It fails closed:** without the passkey session
/// nothing is asked, enrolled, minted or sent, and the device key never approves the draft.
enum CoachStart {
    /// What a start came to.
    enum Outcome: Equatable {
        /// Coach is there: read, or started now.
        case started(Coach)
        /// tafs cloud built Coach's first start, signed once with its tools (`GET /v1/setup`'s
        /// `start`, as the iPad's `startCoachTogether`): not on this Mac yet. Nothing is sent.
        case firstStart
        /// It didn't start; with the person's line for why, or nil to say nothing (a closed
        /// sheet or prompt, or a session that ended).
        case stopped(String?)
    }

    /// Why the security key is asked when it starts Coach, under the PIN sheet's title: "Coach can
    /// act only within what you approve." (`coach.prompt.why`, kiff/tafs#2174, for the desktops'
    /// passkey step). The iPad says it in its Face ID sheet (kiff/tafs#2175); Windows' passkey step
    /// and Android's prompt say the same line.
    static let reasonKey = "coach.prompt.why"

    /// Where a draft is submitted (KIFF's API).
    static let draftPath = "/v1/me/agent-drafts"
    /// Coach's own agent at KIFF (tafs cloud's `COACH_AGENT_ID`).
    static let agentID = "setup"
    /// The talks-first draft's label, as Android and the iPad send it.
    static let label = "Coach"

    /// Whether the talks-first Start shows on this Mac, once Account is read: on any Mac, its key in software or not,
    /// view-only or not (kiff/tafs docs/coach.md, "A device that approves nothing starts Coach too"). Talking to Coach is
    /// no act. tafs cloud offers it to a view-only session only while it holds the key KIFF seals that session's claim
    /// to, so whether it's offered is tafs cloud's, and this Mac follows `start.talks_first`.
    static func mayTalkFirst(viewOnly: Bool?) -> Bool {
        viewOnly != nil
    }

    /// Coach talks first: its agent alone, sent with this Mac's device key and no approval, then claimed by tafs
    /// cloud as ever. It grants nothing (KIFF offers an agent only the tools a Card of its own covers), so it needs no
    /// security key. KIFF answers a session that approves with `claim_secret`, and one that approves nothing with
    /// `sealed_claim`, sealed to tafs cloud so this Mac never holds what mints Coach's key: exactly one of them goes on
    /// to `POST /v1/setup`, as it came. Only tafs cloud's exact draft is sent (`FirstStart.talksFirstStartable`);
    /// anything more stops before anything is sent.
    @MainActor static func startTalksFirst(_ start: FirstStart, cloud: CloudClient, account: AccountClient,
                                           ended: @escaping () -> Bool, words: Words) async -> Outcome {
        guard start.talksFirstStartable else { return .stopped(nil) }
        guard account.sign != nil else { return .stopped(words("sign_in.again_to_sign_device", ["device": "Mac"])) }
        do {
            // The body checked, built here, as the phones build theirs: never bytes read some other way from the answer.
            let answer = try await account.send("POST", draftPath, body: talksFirstBody(), signed: true)
            guard !ended() else { return .stopped(nil) }
            let made: AccountClient.AgentDraft = try account.read(answer)
            let started: Coach
            switch (made.claimSecret, made.sealedClaim) {
            case (let secret?, nil): started = try await cloud.startSetup(draftID: made.id, claimSecret: secret)
            case (nil, let sealed?): started = try await cloud.startSetup(draftID: made.id, sealedClaim: sealed)
            // Neither, or both: not KIFF's answer, so nothing is claimed.
            default: return .stopped(words("kiff.kiff_did_not_answer_expected"))
            }
            guard !ended() else { return .stopped(nil) }
            return .started(started)
        } catch {
            guard !ended() else { return .stopped(nil) }
            return .stopped(words("coach.couldnt_start", ["why": why(error, words: words)]))
        }
    }

    /// Whether this Mac may start Coach, as Windows' `MayStart`: only on the security key's route,
    /// with the passkey session that approves the draft. Any other Mac (its approvals go to the
    /// phone) never starts it: Coach is started on the phone, and this Mac follows it.
    static func mayStart(route: ApprovalRoute, approval: PasskeySession?) -> Bool {
        route == .passkey && approval != nil
    }

    /// A talks-first start's draft, built by this Mac from the very values `FirstStart.talksFirstStartable` checks, as the
    /// iPhone's (`KIFFClient`) and Android's build theirs: what's checked is exactly what's sent.
    static func talksFirstBody() -> Data {
        Data(#"{"agent_id":"\#(agentID)","label":"\#(label)","no_tools":true}"#.utf8)
    }

    /// Setup's draft, as the iPad's `submitNoToolsDraft(agentID: "setup", label: "Setup")`: the
    /// exact bytes approved and sent.
    static func draftBody() -> Data {
        Data(#"{"agent_id":"setup","label":"Setup","no_tools":true}"#.utf8)
    }

    /// The Start, in Windows' order on its passkey route (`CoachStart.cs`, `StartAsync`):
    /// - `account` signs planque's setup calls with the device key, which asks no one once the
    ///   step is approved (`signConfirmed`); with no device key, nothing is done.
    /// - `approval` sends Setup's draft with its security key's approval; nil stops before
    ///   anything is asked.
    /// - `sign` approves the draft's exact bytes with the security key: the PIN sheet, then the
    ///   key's touch. It throws when the sheet is closed, and nothing is sent.
    /// - `confirm` is the owner's confirmation for planque alone, when Coach is already there
    ///   (Windows' `PlanqueEnrolment.GateAsync`). It throws `OwnerPrompt.Closed` when the person
    ///   closed the prompt, which stops with "Cancelled. Nothing changed."
    /// - `enrol` is planque's enrolment (`PlanqueEnrolment.enrol`), given the account check.
    /// - `ended` says the session ended meanwhile, as the iPad's `gen != accountGeneration`,
    ///   checked after every step.
    @MainActor static func start(coach: Coach?, planqueReady: Bool, cloud: CloudClient, account: AccountClient, approval: PasskeySession?,
                                 sign: (Data) async throws -> PasskeySession.Signed, confirm: () async throws -> Void,
                                 enrol: (@escaping () -> Bool) async -> PlanqueEnrolment.Stop?,
                                 ended: @escaping () -> Bool, words: Words) async -> (outcome: Outcome, planqueReady: Bool) {
        // guard mode == .kiff, sessionHasKey, let tenant
        guard account.sign != nil else { return (.stopped(words("sign_in.again_to_sign_device", ["device": "Mac"])), planqueReady) }
        // if planqueReady, setupTaf != nil { return true }
        if planqueReady, let coach { return (.started(coach), true) }
        // Fails closed (Windows' `MayStart` first): without the passkey session nothing is
        // asked, read, enrolled, minted or sent.
        guard let approval else { return (.stopped(words("approval.device_can_not_approve_approve")), planqueReady) }
        var known = coach
        if known == nil {
            // Setup is read before the approval, so nothing is asked for what won't be sent.
            do {
                let read = try await cloud.setupRead()
                guard !ended() else { return (.stopped(nil), planqueReady) }
                if let existing = read.setup {
                    known = existing
                    if planqueReady { return (.started(existing), true) }
                } else if let start = read.start, start.startable {
                    // A start tafs cloud built, signed once with Coach's tools: not on this Mac yet.
                    return (.firstStart, planqueReady)
                }
            } catch {
                guard !ended() else { return (.stopped(nil), planqueReady) }
                return (.stopped(words("coach.couldnt_start", ["why": why(error, words: words)])), planqueReady)
            }
        }
        // The one approval, before anything is enrolled or sent.
        var signed: PasskeySession.Signed?
        if known == nil {
            do { signed = try await sign(draftBody()) } catch { return (.stopped(nil), planqueReady) }
        } else {
            // Nothing is pending after it, so a closed prompt says "Cancelled. Nothing changed."
            // (`OwnerPrompt`); a session that ended meanwhile says nothing.
            do { try await confirm() } catch {
                guard !ended() else { return (.stopped(nil), planqueReady) }
                return (.stopped(OwnerPrompt.stopped(error, words: words)), planqueReady)
            }
        }
        guard !ended() else { return (.stopped(nil), planqueReady) }
        var ready = planqueReady
        if !ready {
            if let stop = await enrol(ended) { return (.stopped(stop.words(words)), false) }
            ready = true
        }
        guard !ended() else { return (.stopped(nil), ready) }
        if let known { return (.started(known), ready) }
        guard let signed else { return (.stopped(nil), ready) }
        do {
            let draft = try await approval.submitNoToolsDraft(signed)
            guard !ended() else { return (.stopped(nil), ready) }
            guard let secret = draft.claimSecret else { return (.stopped(words("kiff.kiff_did_not_answer_expected")), ready) }
            let started = try await cloud.startSetup(draftID: draft.id, claimSecret: secret)
            // One check more than the iPad's (`:7615`): a session that ended now says nothing.
            guard !ended() else { return (.stopped(nil), ready) }
            return (.started(started), ready)
        } catch {
            guard !ended() else { return (.stopped(nil), ready) }
            return (.stopped(words("coach.couldnt_start", ["why": why(error, words: words)])), ready)
        }
    }

    /// Why a start failed, as the iPad's `error.localizedDescription`: tafs cloud's own words for
    /// a refusal; KIFF's plain line (never its code); the security key's own line; else the
    /// system's words.
    static func why(_ error: Error, words: Words) -> String {
        switch error {
        case let refusal as CloudRefusal: return refusal.why(words)
        case KIFFError.refused(401, _): return words("error.signed_out")
        case KIFFError.refused(let status, _): return words(StepRefusal.plainKey(status: status))
        case KIFFError.unreadable: return words("error.ours")
        case is SecurityKeyFailure, is PasskeyRefusal: return SecurityKeyWords.line(error, words: words)
        case is ApproveOnPhone: return words("approval.device_can_not_approve_approve")
        default: return error.localizedDescription
        }
    }

    /// tafs cloud's first start (`GET /v1/setup`'s `start`), as much as tells whether it can be
    /// signed now, as the iPad's `TafsCloud.CoachStart` (`TafsCloud.swift:2247-2330`) and
    /// Windows' `FirstStart.Read`. Read leniently: a field that doesn't read is the iPad's
    /// default, and a request that doesn't read is left out.
    struct FirstStart: Equatable {
        struct Request: Equatable {
            let id: String
            let method: String
            let path: String
            let gateway: Bool
            /// KIFF's words for the Cards the draft would issue: how many read.
            let cards: Int
            /// The body as tafs cloud served it, written again with its keys in order: what a talks-first start sends.
            var body = Data()
        }
        var state = "unknown"
        var scheme = ""
        var requests: [Request] = []
        /// The agent the start is for.
        var agentID = ""
        /// Coach talks before its own Cards (`talks_first`, tafs cloud's `TAFS_COACH_TALKS_FIRST`): the start is
        /// Coach's agent alone, a draft with no Cards, which any device sends with its device key, never an approval.
        var talksFirst = false
        /// The draft's body as tafs cloud sent it, read value by value (`HeldArguments.parse`), so a JSON `true` is told
        /// from a `1`; nil when there's no draft or it doesn't read.
        var draftBodyRead: HeldArguments.Value?
        /// How many entries tafs cloud listed in `requests`, each one, whether this Mac reads it or not.
        var listed = 0

        /// A talks-first start this Mac may send with its device key alone, as the iPad's `talksFirstStartable` and
        /// Android's: exactly one `kiff.request.v1` draft for Coach's own agent (`setup`), `POST /v1/me/agent-drafts` to
        /// KIFF's API, whose body is exactly `agent_id: "setup"`, `label: "Coach"` and `no_tools: true` (JSON booleans and
        /// strings, never a number in their place). Anything more needs an approval.
        var talksFirstStartable: Bool {
            // Exactly one request listed, counted before any is read, as Windows' `Listed == 1`: one this Mac can't read
            // never leaves another to be sent in its place.
            guard talksFirst, state == "to_give", scheme == "kiff.request.v1", listed == 1, requests.count == 1, let draft,
                  draft.method == "POST", draft.path == CoachStart.draftPath, !draft.gateway, draft.cards == 0,
                  agentID == CoachStart.agentID, case .object(let body)? = draftBodyRead else { return false }
            return body == ["agent_id": .text(CoachStart.agentID), "label": .text(CoachStart.label), "no_tools": .flag(true)]
        }

        /// Whether the answer this start was read from names no key twice anywhere, as served.
        var keysOnce = true
        var connect: Request? { requests.first { $0.id == "connect" } }
        var draft: Request? { requests.first { $0.id == "draft" } }
        /// The pair, signed once: both requests and the scheme that names two.
        var together: Bool { scheme == RequestsTogether.scheme && connect != nil && draft != nil }
        /// Something a device can sign and send now: the pair, or the draft alone.
        var startable: Bool {
            guard state == "to_give", let draft, draft.method == "POST", draft.path == CoachStart.draftPath, !draft.gateway else { return false }
            // Never Cards the person hasn't read in KIFF's own words.
            guard draft.cards > 0 else { return false }
            if let connect { return together && connect.method == "POST" && connect.path == "/v1/connections/batch" && connect.gateway }
            return scheme == "kiff.request.v1"
        }

        /// From `GET /v1/setup`'s answer; nil when it sends no `start`.
        static func read(_ answer: Data) -> FirstStart? {
            guard let top = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any],
                  let fields = top["start"] as? [String: Any] else { return nil }
            var s = FirstStart()
            // The answer as tafs cloud sent it names no key twice (KIFF's `noRepeatedKeys`), checked on its bytes before
            // anything below rebuilds a body: a rebuilt body keeps one of the two, and the ask would hide the other.
            s.keysOnce = HeldArguments.parse(answer, keysOnce: true) != nil
            s.state = fields["state"] as? String ?? "unknown"
            s.scheme = fields["scheme"] as? String ?? ""
            s.agentID = fields["agent_id"] as? String ?? ""
            // `talks_first` and the draft's body are read from the bytes themselves: `JSONSerialization` takes a `1` for `true`.
            if case .object(let root)? = HeldArguments.parse(answer), case .object(let start)? = root["start"] {
                s.talksFirst = start["talks_first"] == .flag(true)
                if case .list(let items)? = start["requests"] {
                    s.draftBodyRead = items.lazy.compactMap { item -> HeldArguments.Value? in
                        guard case .object(let f) = item, f["id"] == .text("draft") else { return nil }
                        return f["body"]
                    }.first
                }
            }
            s.listed = (fields["requests"] as? [Any])?.count ?? 0
            s.requests = (fields["requests"] as? [Any] ?? []).compactMap { item in
                guard let f = item as? [String: Any], let id = f["id"] as? String, let method = f["method"] as? String,
                      let path = f["path"] as? String, f["body"] != nil else { return nil }
                // A Card reads with a title (`title`, `card_title` or `label`) or lines.
                let cards = (f["cards"] as? [Any] ?? []).filter { item in
                    guard let c = item as? [String: Any] else { return false }
                    let title = (c["title"] as? String) ?? (c["card_title"] as? String) ?? (c["label"] as? String)
                    let lines = (c["lines"] as? [Any])?.compactMap { $0 as? String } ?? []
                    return title != nil || !lines.isEmpty
                }.count
                let body = f["body"].flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.fragmentsAllowed, .sortedKeys]) } ?? Data()
                return Request(id: id, method: method, path: path, gateway: f["gateway"] as? Bool ?? false, cards: cards, body: body)
            }
            return s
        }
    }

    /// Setup as `GET /v1/setup` answers it: Coach, or for an account with none, the first start.
    struct SetupRead: Equatable {
        let setup: Coach?
        let start: FirstStart?
    }
}

extension CloudClient {
    /// The account's Coach, or the first start tafs cloud built for an account with none, as the
    /// iPad's `setupRead`. A plain read, as `coach()`: it sends no time zone.
    func setupRead() async throws -> CoachStart.SetupRead {
        struct Answer: Decodable { let setup: Coach? }
        let body = try await read("/v1/setup")
        let answer: Answer = try decoded(body)
        return CoachStart.SetupRead(setup: answer.setup, start: answer.setup == nil ? CoachStart.FirstStart.read(body) : nil)
    }

    /// Starts Coach from Setup's draft: tafs cloud claims its key with the secret KIFF gave once,
    /// as the iPad's `TafsCloud.startSetup` (`TafsCloud.swift:2470-2478`). Unsigned, with the
    /// session's token, as the iPad's.
    func startSetup(draftID: String, claimSecret: String) async throws -> Coach {
        struct Body: Encodable {
            let draftID: String, claimSecret: String
            enum CodingKeys: String, CodingKey { case draftID = "draft_id", claimSecret = "claim_secret" }
        }
        struct Answer: Decodable { let setup: Coach }
        let body = try await post("/v1/setup", body: Body(draftID: draftID, claimSecret: claimSecret))
        guard let answer = try? AccountClient.decoder.decode(Answer.self, from: body) else { throw KIFFError.unreadable }
        return answer.setup
    }

    /// Starts Coach from a device that approves nothing: KIFF's `sealed_claim` for Setup's draft, sent as it came. Only
    /// tafs cloud opens it (kiff/tafs docs/coach.md); this Mac never reads it.
    func startSetup(draftID: String, sealedClaim: String) async throws -> Coach {
        struct Body: Encodable {
            let draftID: String, sealedClaim: String
            enum CodingKeys: String, CodingKey { case draftID = "draft_id", sealedClaim = "sealed_claim" }
        }
        struct Answer: Decodable { let setup: Coach }
        let body = try await post("/v1/setup", body: Body(draftID: draftID, sealedClaim: sealedClaim))
        guard let answer = try? AccountClient.decoder.decode(Answer.self, from: body) else { throw KIFFError.unreadable }
        return answer.setup
    }
}

extension AccountClient {
    /// A draft as KIFF answers its submit: its id, and the secret tafs cloud claims its key with,
    /// shown once, as the iPad's `AgentDraft`.
    struct AgentDraft: Decodable, Equatable {
        let id: String
        let claimSecret: String?
        /// From a session that approves nothing, in place of `claimSecret`: the claim sealed to tafs cloud.
        var sealedClaim: String? = nil
        enum CodingKeys: String, CodingKey { case id, claimSecret = "claim_secret", sealedClaim = "sealed_claim" }
    }
}

/// The session's security-key side: what grants authority, approved by this Mac's security key
/// (`PasskeyApprover`) and sent as `KIFF-Passkey-Assertion`, as Windows' `SignDraftAsync`. Its own
/// type, so the device-key session (`AccountClient`) can never be passed in its place, and a draft
/// is sent only as `Signed`, which only `signDraft` makes.
struct PasskeySession {
    let transport: Transport
    let session: Session
    var language = "en"
    let approver: PasskeyApprover

    /// A draft's exact bytes and the security key's approval of them. Only `signDraft` makes one.
    struct Signed: Equatable {
        let body: Data
        let assertion: String
        fileprivate init(body: Data, assertion: String) {
            self.body = body
            self.assertion = assertion
        }
    }

    /// Approves Setup's draft with the security key, over exactly `body`, at a signing time never
    /// used twice; the PIN is handed to the key once, then cleared. Off, the key isn't asked.
    func signDraft(_ body: Data, pin: SecurityKeyPIN?) async throws -> Signed {
        let assertion = try await approver.approve(tenant: session.tenant, method: "POST", path: CoachStart.draftPath, body: body, pin: pin)
        return Signed(body: body, assertion: assertion)
    }

    /// Setup's draft, with no tools (`POST /v1/me/agent-drafts`), as the iPad's
    /// `submitNoToolsDraft` (`KIFFClient.swift:1261-1269`): the approved bytes, with their
    /// approval.
    func submitNoToolsDraft(_ signed: Signed) async throws -> AccountClient.AgentDraft {
        let request = HTTPRequest(method: "POST", path: CoachStart.draftPath, headers: [
            "Authorization": "Bearer \(session.accessToken)", "Accept": "application/json", "Content-Type": "application/json",
            "Accept-Language": language, "User-Agent": "tafs-macos", Passkeys.headerName: signed.assertion,
        ], body: signed.body)
        let (status, answer) = try await transport.send(request)
        guard (200..<300).contains(status) else { throw KIFFError(status: status, body: answer) }
        guard let draft = try? AccountClient.decoder.decode(AccountClient.AgentDraft.self, from: answer) else { throw KIFFError.unreadable }
        return draft
    }
}
