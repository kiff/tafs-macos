import Foundation

/// One act approved by this Mac's security key alone (docs/approvals.md, "Approving with the security key";
/// kiff/cloud#96): the request the app writes in full, its `kiff.request.v1` message signed by
/// a fresh assertion of the key (UP, and UV from its PIN), and sent with `KIFF-Passkey-Assertion` only. One request
/// per assertion: never a window, never two requests under one (`RequestsTogether` is never used here), never the
/// device key's signature, which grants nothing on a software-key Mac.
extension PasskeySession {
    /// Signs and sends `method path` with exactly `body`, approved by the key through `pin`. A refusal is KIFF's own
    /// (`KIFFError`), so the act's line says it; the key's failures are `SecurityKeyFailure` and `PasskeyRefusal`.
    func approved(method: String, path: String, body: Data = Data(), pin: SecurityKeyPIN?) async throws -> Data {
        let assertion = try await approver.approve(tenant: session.tenant, method: method, path: path, body: body, pin: pin)
        var headers = ["Authorization": "Bearer \(session.accessToken)", "Accept": "application/json",
                       "Accept-Language": language, "User-Agent": "tafs-macos", Passkeys.headerName: assertion]
        if !body.isEmpty { headers["Content-Type"] = "application/json" }
        let (status, answer) = try await transport.send(HTTPRequest(method: method, path: path, headers: headers, body: body))
        guard (200..<300).contains(status) else { throw KIFFError(status: status, body: answer) }
        return answer
    }
}

/// The acts this Mac approves with its security key, each with the request the iPad's `KIFFClient` writes for it.
enum KeyAct: Equatable {
    /// Signing another device out (the iPad's `prepareRemoveDevice`): `DELETE /v1/me/devices/{id}`, empty body.
    case signOutDevice(id: String)
    /// Removing one of the account's own passkeys (the iPad's `preparePasskeyRemoval`): `DELETE /v1/me/passkeys/{id}`,
    /// empty body. KIFF takes it as an approval (`PhoneApprovalRules`; its handler wants a critical signature, which a
    /// security key's assertion is), so it's the key's, once.
    case removePasskey(id: String)
    /// The account's time zone (the iPad's `setTimeZone`): `PUT /v1/me/time-zone` with `{"time_zone": zone}`.
    case timeZone(String)
    /// Resuming a halted KIFF agent, or with none the whole account (the iPad's `KIFFClient.resume`):
    /// `POST /v1/agents/{agent}/resume` or `POST /v1/resume`, with `{}`.
    case resume(agent: String?)
    /// Removing a taf for good (the iPad's `removeTaf`): tafs cloud's `DELETE /v1/tafs/{id}`, empty body, signed before
    /// its Cards are revoked and sent after (`PasskeySession.assertion`).
    case removeTaf(String)
    /// A version's trial Card (the iPad's `confirmDraftAsTrial`): KIFF's `POST` to the draft's confirm step (the one
    /// such path a source may name, pinned in `PlanqueRoutesTests`) with
    /// `{"as":"trial","version":…}`; and installing it (`confirmDraft`), the same without `as`. Each grants authority, so
    /// each is the security key's, once, for that draft at the version the person read.
    case confirmTrial(id: String, version: String)
    case confirmDraft(id: String, version: String)
    /// The setup's confirm with the person's kinds (`KindPicks`) in the bytes the key signs, as the iPhone's: the same
    /// route, the security key's, once.
    case confirmDraftKinds(id: String, version: String, kinds: KindPicks)
    /// tafs cloud's Cards built from what the owner agreed (`built_cards`, `SetupApproval`): KIFF's draft route with the
    /// body's own canonical JSON, these exact bytes, which KIFF's preview worded and the person read on its sheet. KIFF takes
    /// it from a passkey session's assertion as an approval by its body, so it's the security key's, once.
    case submitBuiltCards(body: Data)
    /// Installing a version with no Card to confirm (the iPad's signed `makeLive`): tafs cloud's
    /// `POST /v1/tafs/{id}/versions/{n}/live`, empty body, signed and sent with the assertion, so tafs cloud asks KIFF
    /// whether this person's key signed it, as for a removal (`TAFS_SIGNED_VERSION`).
    case installVersion(taf: String, n: Int)
    /// Discarding a taf being set up (the iPad's `discardSettingUp`): tafs cloud's
    /// `POST /v1/home/setting-up/{agent}/discard`, empty body, signed before its Cards are revoked and sent after.
    case discardSettingUp(String)
    /// An API door's acts (the iPad's `DoorsModel.reopen`, `revoke`, `removeAPI`), each tafs cloud's own request, signed
    /// as a removal is: opening a paused door again (`PATCH …/doors/{door}` with `{"open":true}`), revoking one of its keys
    /// (`DELETE …/keys/{key}`), and removing the door (`DELETE …/doors/{door}`). Pausing is never signed. A new key stays
    /// the phone's: this Mac can't keep a key shown once from screen recording or the clipboard.
    case reopenAPIDoor(taf: String, door: String)
    case revokeAPIDoorKey(taf: String, door: String, key: String)
    case removeAPIDoor(taf: String, door: String)
    /// An API door's new key (the iPad's `DoorsModel.newKey`): tafs cloud's `POST …/doors/{door}/keys` with
    /// `{"name":…}`, on the security key as the door's other acts are. The answer carries the key, shown once.
    case newAPIDoorKey(taf: String, door: String, name: String)
    /// Coach's drafted door approved (the iPad's `approveDoorDraft`): tafs cloud's `POST /v1/tafs/{taf}/doors` with the
    /// draft's `body`, canonical (RFC 8785), these exact bytes, on the security key as the door's other acts. The answer
    /// is the door and its first key, shown once.
    case addDraftedAPIDoor(taf: String, body: Data)
    /// Turning on an email door's answer setting (design/door-switches-apple-mockup, the iPhone's `setAnswers`): tafs
    /// cloud's `PATCH …/doors/{door}` with only the field that changes (`TafDoors.Door.answersBody`), these exact bytes,
    /// on the key as the door's other acts. Only a widening is signed: turning off is the session's.
    case doorAnswers(taf: String, door: String, body: Data)
    /// Sends a door's held reply to its writer (tafs cloud's `doorSigned`): `{action: "send", text_sha256}`, the SHA-256
    /// of the exact text the owner read, so only that text goes.
    case sendHeldReply(taf: String, run: String, textSHA256: String)
    /// Answers a writer the taf couldn't help, in the owner's own words (tafs cloud's `unanswered`): the same route as a
    /// held reply, `{action: "send", text, text_sha256}`, the SHA-256 of the text exactly as typed, so only that text goes.
    case sendOwnReply(taf: String, run: String, text: String, textSHA256: String)
    /// A case's signed action (`send` or `reply_myself`, docs/doors.md "Cases"): `{action, text?, text_sha256}`, the SHA-256
    /// of the exact text sent, the draft as drawn (no text) or the owner's own words.
    case caseAction(taf: String, case: String, action: String, text: String?, textSHA256: String)
    /// Sharing a taf's KIFF agent with a group or one person (the iPad's `KIFFClient.share(agent:with:)`):
    /// `POST /v1/agents/{agent}/grants` with the share, and stopping (`unshare(agent:from:)`): `DELETE` with the group
    /// or the subject in the query and `{}`. KIFF takes each as an approval (`PhoneApprovalRules`), so each is the key's,
    /// one change at a time.
    case share(agent: String, Shares.Share)
    case unshare(agent: String, Shares.Share)
    /// The owner's answer to "Did this happen?" (the iPad's `KIFFClient.answerHappened`): KIFF's
    /// `POST /v1/me/did-this-happen/{proposal}` with `{"happened":true}` or `false`. It's an approval route (kiff/cloud's
    /// `PhoneApprovalRules`: No gives a Card its room back), so it's the security key's, once, for this one call. The
    /// first answer stands.
    case happened(proposal: String, Bool)
    /// Adding someone to a group, or changing their role (`manager` or `member`), as the iPad's `KIFFClient` writes it:
    /// `PUT /v1/groups/{group}/members/{subject}` with `{"role": role}`. It grants access, so it's approved as sharing a
    /// taf is: on the security key, once (group changes step B; KIFF verifies the assertion on this route). Taking someone
    /// out (`DELETE`) stays the device key's, as stopping a share does.
    case setMember(group: String, subject: String, role: String)
    /// Signing the account's brand kit (Account › Brand): `PUT /v1/brand` with the form's members exactly as tafs
    /// cloud's check gave them, and beside them the hash this Mac rebuilt, with no wrapper (`BrandCheck.signBody`). It's an approval route, so it's the security key's
    /// or this Mac's passkey's, once, for this one kit; tafs cloud refuses one that changed since (`brand_changed`).
    case signBrand(BrandCheck)
    /// Opening an approval window for this device (KIFF's `POST /v1/me/window`, `kiff.window.v1`): this Mac's own
    /// security key, for a Mac whose device key is in hardware, so the device key may sign planque's routine routes
    /// inside it (`RoutineWay.window`). `device` names this Mac, so KIFF opens it for no other; the nonce keeps two
    /// openings apart; `expires` is what's asked, which KIFF caps.
    case openWindow(device: String?, nonce: String, expires: String)

    /// The window's id from KIFF's answer to `openWindow` (`{"window":{"id":…}}`), only in KIFF's shape; else nil.
    static func openedWindow(_ answer: Data) -> String? {
        guard let object = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any],
              let window = object["window"] as? [String: Any], let id = window["id"] as? String,
              PlanqueClient.isWindowID(id) else { return nil }
        return id
    }

    /// When the window KIFF opened ends (`{"window":{"expires":…}}`, RFC 3339, with or without a fraction); nil when it
    /// doesn't read.
    static func openedWindowEnds(_ answer: Data) -> Date? {
        guard let object = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any],
              let window = object["window"] as? [String: Any], let text = window["expires"] as? String else { return nil }
        let f = ISO8601DateFormatter()
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text)
    }

    var method: String {
        switch self {
        case .signOutDevice: return "DELETE"
        case .removePasskey: return "DELETE"
        case .timeZone: return "PUT"
        case .resume: return "POST"
        case .removeTaf: return "DELETE"
        case .confirmTrial, .confirmDraft, .confirmDraftKinds, .submitBuiltCards: return "POST"
        case .installVersion: return "POST"
        case .discardSettingUp: return "POST"
        case .reopenAPIDoor, .doorAnswers: return "PATCH"
        case .newAPIDoorKey, .addDraftedAPIDoor, .sendHeldReply, .sendOwnReply, .caseAction: return "POST"
        case .revokeAPIDoorKey, .removeAPIDoor: return "DELETE"
        case .share: return "POST"
        case .unshare: return "DELETE"
        case .happened: return "POST"
        case .setMember: return "PUT"
        case .signBrand: return "PUT"
        case .openWindow: return "POST"
        }
    }

    var path: String {
        switch self {
        case .signOutDevice(let id): return "/v1/me/devices/\(CloudClient.escaped(id))"
        case .removePasskey(let id): return "/v1/me/passkeys/\(CloudClient.escaped(id))"
        case .timeZone: return "/v1/me/time-zone"
        case .resume(let agent): return agent.map { "/v1/agents/\(CloudClient.escaped($0))/resume" } ?? "/v1/resume"
        case .removeTaf(let id): return "/v1/tafs/\(CloudClient.escaped(id))"
        case .confirmTrial(let id, _), .confirmDraft(let id, _): return "/v1/me/agent-drafts/\(CloudClient.escaped(id))/confirm"
        // The same route as the confirm above, named once there: the guard's one exception stays that line, unchanged.
        case .confirmDraftKinds(let id, let version, _): return KeyAct.confirmDraft(id: id, version: version).path
        case .submitBuiltCards: return SetupApproval.builtCardsPath
        case .installVersion(let taf, let n): return "/v1/tafs/\(CloudClient.escaped(taf))/versions/\(n)/live"
        case .discardSettingUp(let agent): return "/v1/home/setting-up/\(CloudClient.escaped(agent))/discard"
        case .reopenAPIDoor(let taf, let door), .removeAPIDoor(let taf, let door), .doorAnswers(let taf, let door, _):
            return "/v1/tafs/\(CloudClient.escaped(taf))/doors/\(CloudClient.escaped(door))"
        case .addDraftedAPIDoor(let taf, _): return "/v1/tafs/\(CloudClient.escaped(taf))/doors"
        case .sendHeldReply(let taf, let run, _), .sendOwnReply(let taf, let run, _, _): return "/v1/tafs/\(CloudClient.escaped(taf))/doors/replies/\(CloudClient.escaped(run))"
        case .caseAction(let taf, let id, _, _, _): return "/v1/tafs/\(CloudClient.escaped(taf))/cases/\(CloudClient.escaped(id))/actions"
        case .newAPIDoorKey(let taf, let door, _):
            return "/v1/tafs/\(CloudClient.escaped(taf))/doors/\(CloudClient.escaped(door))/keys"
        case .revokeAPIDoorKey(let taf, let door, let key):
            return "/v1/tafs/\(CloudClient.escaped(taf))/doors/\(CloudClient.escaped(door))/keys/\(CloudClient.escaped(key))"
        case .share(let agent, _): return "/v1/agents/\(CloudClient.escaped(agent))/grants"
        case .unshare(let agent, let share):
            // The iPad's `escapedQuery`: letters, digits and -._~ only.
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }
            let query = share.group.map { "group=\(q($0))" } ?? share.subject.map { "subject=\(q($0))" } ?? ""
            return "/v1/agents/\(CloudClient.escaped(agent))/grants?\(query)"
        case .happened(let proposal, _): return "/v1/me/did-this-happen/\(CloudClient.escaped(proposal))"
        case .setMember(let group, let subject, let role):
            return PeopleChange.setMember(group: group, subject: subject, role: role).path
        case .signBrand: return "/v1/brand"
        case .openWindow: return "/v1/me/window"
        }
    }

    var body: Data {
        switch self {
        case .signOutDevice: return Data()
        case .removePasskey: return Data()
        case .timeZone(let zone):
            // The same bytes as the device key's signed call (`AccountClient.setTimeZone`): sorted keys.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return (try? encoder.encode(["time_zone": zone])) ?? Data()
        case .resume: return Data("{}".utf8)
        case .removeTaf: return Data()
        case .confirmTrial(_, let version): return KeyAct.confirmBody(version: version, asTrial: true)
        case .confirmDraft(_, let version): return KeyAct.confirmBody(version: version, asTrial: false)
        case .confirmDraftKinds(_, let version, let kinds): return KeyAct.confirmBody(version: version, kinds: kinds)
        case .submitBuiltCards(let body): return body
        case .installVersion: return Data()
        case .discardSettingUp: return Data()
        // The iPad's `reopenBody`, these exact bytes.
        case .reopenAPIDoor: return Data(#"{"open":true}"#.utf8)
        case .revokeAPIDoorKey, .removeAPIDoor: return Data()
        case .addDraftedAPIDoor(_, let body), .doorAnswers(_, _, let body): return body
        // `{"action":"send","text_sha256":…}`, sorted keys: the exact bytes that are signed and sent.
        case .sendHeldReply(_, _, let hash):
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return (try? encoder.encode(["action": "send", "text_sha256": hash])) ?? Data()
        // `{"action":"send","text":…,"text_sha256":…}`, sorted keys: the owner's words as typed, signed and sent as is.
        case .sendOwnReply(_, _, let text, let hash):
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return (try? encoder.encode(["action": "send", "text": text, "text_sha256": hash])) ?? Data()
        // `{"action":…,"text":…,"text_sha256":…}`, sorted keys, the text only when the owner's words go: the exact bytes
        // that are signed and sent.
        case .caseAction(_, _, let action, let text, let hash):
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            var body = ["action": action, "text_sha256": hash]
            if let text { body["text"] = text }
            return (try? encoder.encode(body)) ?? Data()
        // `{"name":…}`, as the iPad's `newKeyBody`: the exact bytes that are signed and sent.
        case .newAPIDoorKey(_, _, let name):
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return (try? encoder.encode(["name": name])) ?? Data()
        case .share(_, let share):
            // The share alone, `{"group":…}` or `{"subject":…}`, as the iPad sends it.
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return (try? encoder.encode(share)) ?? Data()
        // The iPad sends an empty object with the DELETE.
        case .unshare: return Data("{}".utf8)
        // The iPad's body, `["happened": happened]`, these exact bytes.
        case .happened(_, let happened): return Data(happened ? #"{"happened":true}"#.utf8 : #"{"happened":false}"#.utf8)
        // PeopleChange's body, `{"role":…}`: the same bytes as the device-key route sent.
        case .setMember(let group, let subject, let role): return PeopleChange.setMember(group: group, subject: subject, role: role).body
        case .signBrand(let check): return check.signBody
        case .openWindow(let device, let nonce, let expires):
            var fields = ["expires": expires, "message": "kiff.window.v1", "nonce": nonce]
            if let device { fields["device"] = device }
            return (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        }
    }

    /// The act's name in the security key's sheet ("Sign out {device}"), so the person sees what the key approves.
    func title(_ words: Words, device: String = "") -> String {
        switch self {
        case .signOutDevice: return words("settings.devices.sign_out_prompt", ["device": device])
        // The iPad's reason, "Remove the passkey {name} from your account", the passkey's name in `device`'s place.
        case .removePasskey: return words("settings.devices.passkey_remove_prompt", ["name": device])
        case .timeZone(let zone): return words("settings.time_zone.prompt", ["zone": zone])
        // The taf's name goes in `device`'s place: the iPad's reason, "Resume {taf}", or "Resume all your tafs".
        case .resume(let agent): return agent == nil ? words("taf.halt.resume_all_prompt") : words("taf.halt.resume_prompt", ["taf": device])
        case .removeTaf: return words("taf.remove.prompt", ["taf": device])
        // The iPad's prompt, filled with the version and the taf by the caller, in `device`'s place.
        case .confirmTrial, .confirmDraft, .confirmDraftKinds: return device
        // tafs cloud's reason for the step ("Give Refunds its Cards"), in `device`'s place.
        case .submitBuiltCards: return device
        // The iPad's prompt, "Use version {n} of {taf}", filled by the caller in `device`'s place.
        case .installVersion: return device
        // tafs cloud's own words for it, given in `device`'s place: its title, else its button.
        case .discardSettingUp: return device
        // The door's app, or the key's name, in `device`'s place, as the iPad's reasons; Remove door as its button says.
        case .reopenAPIDoor: return words("door.api.open_reason", ["app": device])
        case .revokeAPIDoorKey: return words("door.api.revoke_reason", ["key": device])
        case .removeAPIDoor: return words("door.remove_door")
        // The iPad's reason, "New key for {app}", with the door's app in `device`'s place.
        case .newAPIDoorKey: return words("door.api.new_key_reason", ["app": device])
        // tafs cloud's own prompt for the setting (`on_prompt`), given in `device`'s place.
        case .doorAnswers: return device
        // The iPad's reason, "{app} will be able to hand {taf} work", with "app|taf" in `device`'s place.
        case .addDraftedAPIDoor:
            let parts = device.split(separator: "|", maxSplits: 1).map(String.init)
            return words("door.api.faceid_body", ["app": parts.first ?? device, "taf": parts.count > 1 ? parts[1] : ""])
        // The iPad's reason for the whole change, "Share {taf}", with the taf in `device`'s place.
        case .share, .unshare: return words("people.share.title", ["taf": device])
        // The iPad's prompts, "Say it happened: {title}" and "Say it didn't happen: {title}", the call's title in
        // `device`'s place.
        case .happened(_, let happened):
            return words(happened ? "needs_you.prompt.happened" : "needs_you.prompt.did_not_happen", ["title": device])
        // The change in the person's words, the line Touch ID asked with ("Add {name} to {group}"), in `device`'s place.
        case .setMember: return device
        // tafs cloud's own prompt for it ("Send this reply to Ben"), in `device`'s place.
        case .sendHeldReply, .sendOwnReply, .caseAction: return device
        // tafs cloud's prompt from the check this Mac rebuilt, naming the sender and every host signed.
        case .signBrand(let check): return check.prompt
        // What the window is for, the button's own words ("Sign in again"), in `device`'s place.
        case .openWindow: return device
        }
    }
}

/// The person chose "Approve on your phone instead" in the security key's sheet: nothing was approved or sent here, and
/// nothing is handed to the phone. Every act's line then says to approve on another device
/// (`approval.device_can_not_approve_approve`), through `CoachStart.why`, `NeedsYouModel.why` and `TafRemoval`.
struct ApproveOnPhone: Error {}

extension PasskeySession {
    /// Approve once, on the security key (kiff/cloud's `checkPasskeyAnswer`, from a session that approves with this
    /// Mac's own passkey): one fresh assertion over the answer's `kiff.answer.v1` (the hold, `approve-once`, no next
    /// step or note, the hold's accounting version as the person saw it, `signed_at` now), sent as
    /// `POST` to the hold's answer route, `card-exceptions/{id}/` and the answer (`Answer.rawValue`), with
    /// `{"signature":{"passkey":{…},"signed_at":"…"}}`. Never a
    /// device key's signature, never a window: one approval for this one call. A hold KIFF says can't be approved once,
    /// or one without its accounting version, is refused here before the key is asked. A refusal is KIFF's
    /// (`KIFFError`), so the card's line says it.
    func approveOnce(_ call: HeldCall, pin: SecurityKeyPIN?, now: Date = Date()) async throws {
        guard call.canApproveOnce else { throw KIFFError.refused(status: 0, code: "cannot_approve_once") }
        try await answerWithKey(call, .approveOnce, pin: pin, now: now)
    }

    /// Extra room, on the security key, as the iPad's (kiff/tafs#211, 6.13): KIFF's `change-card`, which gives the
    /// call's Card room for this total until it resets and lets this one call go on. KIFF takes it from the key as it
    /// takes Approve once (`checkPasskeyAnswer`: both grant authority), over the same `kiff.answer.v1` with
    /// `change-card`, sent to `POST /v1/me/card-exceptions/{id}/change-card`. Offered where approving once can't pass
    /// a total, so KIFF's `can_approve_once` isn't asked; the accounting version still is.
    func extraRoom(_ call: HeldCall, pin: SecurityKeyPIN?, now: Date = Date()) async throws {
        try await answerWithKey(call, .changeCard, pin: pin, now: now)
    }

    /// One answer that grants authority, on the key: its assertion in `signature.passkey`, beside the same `signed_at`.
    private func answerWithKey(_ call: HeldCall, _ answer: Answer, pin: SecurityKeyPIN?, now: Date) async throws {
        // A fill in Chrome opens only with the phone's release, which this Mac can't make: refused before the key is
        // asked, whatever drew the answer ("never an allowing answer without its release", the Chrome contract).
        guard !call.fillsInChrome else { throw ApproveOnPhone() }
        guard let version = call.accountingVersion else { throw KIFFError.refused(status: 0, code: "no_accounting_version") }
        // Something the owner must see didn't read: it can be refused, never approved, whatever drew the answer.
        guard !call.partlyRead else { throw KIFFError.refused(status: 0, code: "partly_read") }
        // A purchase is approved once, never with extra room, and only for the case as read: one this app can't read is
        // refused before the key is asked.
        guard !call.purchaseUnreadable, call.purchase == nil || answer == .approveOnce else {
            throw KIFFError.refused(status: 0, code: "purchase_answer")
        }
        let signedAt = KIFFMessage.time(now)
        let passkey = try await approver.answer(tenant: session.tenant, callID: call.id, answer: answer,
                                                accountingVersion: version, signedAt: signedAt, pin: pin, purchase: call.purchase?.binding)
        // The assertion's object as the key's answer gave it, and the same signed_at, in sorted keys.
        var body = Data(#"{"signature":{"passkey":"#.utf8)
        body.append(passkey)
        body.append(Data(#","signed_at":"\#(signedAt)"}}"#.utf8))
        let headers = ["Authorization": "Bearer \(session.accessToken)", "Accept": "application/json", "Content-Type": "application/json",
                       "Accept-Language": language, "User-Agent": "tafs-macos"]
        // The route is the answer's own name (`Answer.rawValue`), never spelled here: no source names an approve route
        // (`PlanqueRoutesTests`), so a planque one can't slip in beside it.
        let path = "/v1/me/card-exceptions/\(CloudClient.escaped(call.id))/\(answer.rawValue)"
        let (status, reply) = try await transport.send(HTTPRequest(method: "POST", path: path, headers: headers, body: body))
        guard (200..<300).contains(status) else { throw KIFFError(status: status, body: reply) }
    }
}
