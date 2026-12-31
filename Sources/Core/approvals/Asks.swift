import Foundation

/// Asks (KIFF's `asks`, "Add this computer" with a phone): a Mac whose key is in software, added with a phone that
/// still stands (KIFF's `phone`), approves nothing itself. Instead it asks that phone to sign one act: it sends KIFF
/// the act's exact request, `{method, url, body}`, and the phone shows it, signs it, or declines. The phone's
/// signature is what grants; the ask grants nothing, so this Mac's device key signs it with nothing asked of the
/// person, over `POST /v1/me/asks` (`Signing.header`, in the app).
///
/// Only an act KIFF lists as askable is ever asked (`Asks.askable`: confirming a draft, issuing or widening a Card,
/// and tafs cloud's switch, live and trial install, and a held call's Approve once; never going back from a version), and every route KIFF never lets an ask name is refused
/// here too (`Asks.neverAskable`). The routes, the ids and the versions are the ones every phone draws
/// (`.shared/vectors/asks-act.json`), as tafs-linux's and tafs-windows's `asks` read them. This Mac has acts for
/// four of KIFF's seven: a draft confirmed (`KeyAct.confirmDraft`, `.confirmTrial`, `.confirmDraftKinds`), a
/// version made live (`KeyAct.installVersion`) and a trial installed (`Ask.of(method:path:body:)`).
enum Asks {
    /// KIFF's route for an ask.
    static let path = "/v1/me/asks"
    /// The most an ask's body may hold (KIFF's `asks.MaxBody`).
    static let maxBody = 64 * 1024
    /// The most a whole ask may be, its body escaped in it (KIFF reads `asks.MaxBody` + 4 KB).
    static let maxAsk = maxBody + 4 * 1024
    /// The highest version a phone reads: an ask past it would wait unseen until it expires.
    static let maxVersion = 2_147_483_647

    /// The service a route is at, and so the host its url names.
    enum Service: Equatable {
        /// KIFF's gateway is Coach's tools step's own host: its batch is the one askable route there.
        /// planque is a Coach connection's approve's own host: its grant approve is the one askable route there.
        case kiff, tafs, gateway, planque
        var host: String {
            switch self {
            case .kiff: return "api.kiff.dev"
            case .tafs: return "cloud.tafs.kiff.dev"
            case .gateway: return "mcp.kiff.dev"
            case .planque: return "planque.kiff.dev"
            }
        }
    }

    /// One route, as KIFF lists it: `{name}` stands for one segment.
    struct Route: Equatable {
        let service: Service
        let method: String
        let path: String
    }

    /// KIFF's `asks.Askable`: the act routes a computer may ask its phone for.
    static let askableRoutes: [Route] = [
        Route(service: .kiff, method: "POST", path: "/v1/me/agent-drafts/{id}/confirm"),
        Route(service: .kiff, method: "POST", path: "/v1/me/mandates"),
        Route(service: .kiff, method: "POST", path: "/v1/me/mandates/{id}/extra-room"),
        Route(service: .tafs, method: "POST", path: "/v1/tafs/{taf}/versions/{n}/switch"),
        Route(service: .tafs, method: "POST", path: "/v1/tafs/{taf}/versions/{n}/live"),
        Route(service: .tafs, method: "POST", path: "/v1/tafs/{taf}/trial/install"),
        Route(service: .kiff, method: "POST", path: approveOnce),
        // Coach's tools step (KIFF's `BatchAskable`): only the control server's tools, each `control: true` (`batchAskable`).
        Route(service: .gateway, method: "POST", path: toolsBatch),
        // A Coach connection's approve, on planque (`planqueGrantApprove`), with its approve body: hashes only, as KIFF takes it.
        Route(service: .planque, method: "POST", path: planqueGrantApprove),
        // A fresh sign-in of a connection that signed out (`planqueFresh`): the same body, with the hash of the list of
        // connections that come back with it.
        Route(service: .planque, method: "POST", path: planqueFresh),
    ]

    /// A Coach connection's approve, at planque: the phone reads the grant itself, from its own read of planque, and signs
    /// planque's digest from that read. The ask carries the approve body this Mac showed (hashes only), and the phone signs
    /// only when its own read builds the same.
    static let planqueGrantApprove = "/v1/accounts/{tenant}/grants/{id}/approve"
    /// A fresh sign-in of a connection that signed out, at planque: its body says, as `with_sha256`, the hash of the list of
    /// connections that come back with it (`FreshMoves`), which the phone signs only over the list it drew itself.
    static let planqueFresh = "/v1/accounts/{tenant}/grants/{id}/connect-fresh"

    /// Coach's tools step, on KIFF's gateway: the batch a first start sends with Coach's draft.
    static let toolsBatch = "/v1/connections/batch"

    /// Whether `body` is a batch KIFF takes as an ask (`BatchAskable`): one JSON object, no key written twice anywhere in it
    /// (`noRepeatedKeys`), whose connections are there and are each the account's control server's (`control: true`, a JSON
    /// boolean). The phone draws it from its own start alone.
    static func batchAskable(_ body: Data) -> Bool {
        // Read value by value (`HeldArguments.parse`), so a JSON `true` is told from a `1` or a "true", on Linux too, and
        // strictly: a key written twice is refused, never read as its last value.
        guard case .object(let object)? = HeldArguments.parse(body, keysOnce: true), case .list(let connections)? = object["connections"],
              !connections.isEmpty else { return false }
        return connections.allSatisfy { connection in
            guard case .object(let fields) = connection, case .flag(true)? = fields["control"] else { return false }
            return true
        }
    }

    /// A held call's Approve once: askable with no body. The phone reads the hold itself, by its id, and signs its own
    /// answer, so the ask names the hold and nothing of it (the design for approving from a computer, §1).
    static let approveOnce = "/v1/me/card-exceptions/{id}/" + Answer.approveOnce.rawValue

    /// Askable routes whose ask carries no body: KIFF refuses one that does.
    static let noBody: [Route] = [Route(service: .kiff, method: "POST", path: approveOnce)]

    /// Whether `body` is a grant approve's body KIFF takes as an ask (`GrantApproveAskable`): one JSON object, no key twice,
    /// with exactly `digest` (64 lower-case hex) and, for a grant with a profile, `kiff_profile` with exactly `profile_sha256`
    /// (64 lower-case hex). Hashes only, and never KIFF's words for the profile: those are in the phone's own language, so
    /// the phone reads them, checks the profile's digest, and signs them itself.
    /// A fresh sign-in's (`fresh`) carries `with_sha256` too, and no other approve may, as KIFF's `grantApprove` reads them.
    static func grantApproveAskable(_ body: Data, fresh: Bool = false) -> Bool {
        guard case .object(let fields)? = HeldArguments.parse(body, keysOnce: true), case .text(let digest)? = fields["digest"],
              isHex64(digest), fields.keys.allSatisfy({ $0 == "digest" || $0 == "kiff_profile" || fresh && $0 == "with_sha256" }) else { return false }
        if fresh {
            guard case .text(let with)? = fields["with_sha256"], isHex64(with) else { return false }
        }
        guard let profile = fields["kiff_profile"] else { return true }
        guard case .object(let p) = profile, p.count == 1, case .text(let ps)? = p["profile_sha256"], isHex64(ps) else { return false }
        return true
    }

    /// A SHA-256 as KIFF takes one in an ask: 64 lower-case hex digits.
    static func isHex64(_ s: String) -> Bool {
        s.utf8.count == 64 && s.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }
    }

    /// KIFF's `asks.NeverAskable`: routes no ask names, whatever `askableRoutes` says.
    static let neverAskable: [Route] = [
        Route(service: .kiff, method: "POST", path: "/v1/me/pairings"),
        Route(service: .kiff, method: "DELETE", path: "/v1/me/devices/{id}"),
        Route(service: .kiff, method: "POST", path: "/v1/me/devices/{id}/lift-ask-pause"),
        Route(service: .kiff, method: "POST", path: "/v1/me/device/approval-key"),
        Route(service: .kiff, method: "POST", path: "/v1/me/device/relink"),
        Route(service: .kiff, method: "POST", path: "/v1/me/passkeys"),
        Route(service: .kiff, method: "DELETE", path: "/v1/me/passkeys/{id}"),
        Route(service: .kiff, method: "POST", path: "/v1/keys"),
        Route(service: .kiff, method: "POST", path: "/v1/me/window"),
        Route(service: .kiff, method: "PUT", path: "/v1/groups/{id}/members/{subject}"),
        Route(service: .kiff, method: "POST", path: "/v1/agents/{id}/grants"),
        Route(service: .kiff, method: "PUT", path: "/v1/me/sign-in"),
        Route(service: .tafs, method: "POST", path: "/v1/me/data-export"),
        Route(service: .kiff, method: "POST", path: "/v1/me/delete"),
        Route(service: .kiff, method: "POST", path: "/v1/account-deletions"),
        Route(service: .tafs, method: "POST", path: "/v1/account/delete"),
        Route(service: .kiff, method: "POST", path: path),
        Route(service: .kiff, method: "POST", path: "/v1/me/asks/{id}/decline"),
        // A held call's other answers widen a Card, which a draft's confirm asks with its own frame; reading it is
        // the phone's own.
        Route(service: .kiff, method: "POST", path: "/v1/me/card-exceptions/{id}/change-card"),
        Route(service: .kiff, method: "POST", path: "/v1/me/card-exceptions/{id}/allow-draft"),
        Route(service: .kiff, method: "GET", path: "/v1/me/card-exceptions/{id}"),
    ]

    /// An id as the phone reads one: 1 to 128 URL-safe characters (letters, digits, `.`, `_`, `~`, `-`).
    static func isID(_ id: String) -> Bool {
        let bytes = Array(id.utf8)
        return (1...128).contains(bytes.count) && bytes.allSatisfy { b in
            (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || "._~-".utf8.contains(b)
        }
    }

    /// Whether `pattern` matches `path` segment by segment, as the phone that signs it reads one: `{n}` a version, a
    /// positive whole number written plainly (`3`, never `03` or `0`), at most `maxVersion`; any other `{name}` an id.
    static func matches(_ pattern: String, _ path: String) -> Bool {
        let p = pattern.split(separator: "/", omittingEmptySubsequences: false)
        let q = path.split(separator: "/", omittingEmptySubsequences: false)
        guard p.count == q.count else { return false }
        return zip(p, q).allSatisfy { p, q in
            if p == "{n}" {
                return !q.isEmpty && q.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 } && !q.hasPrefix("0")
                    && q.count <= 10 && (Int(q).map { $0 <= maxVersion } ?? false)
            }
            if p.hasPrefix("{") && p.hasSuffix("}") { return isID(String(q)) }
            return p == q
        }
    }

    /// A path as KIFF takes one in an ask: under `/v1/`, with no escape, query, fragment, empty, `.` or `..` segment,
    /// nothing a server would read as another path.
    static func plain(_ path: String) -> Bool {
        path.hasPrefix("/v1/") && !path.contains(where: { "%?#\\".contains($0) })
            && path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
                .allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    /// The service an askable act's `method` and `path` go to, or nil for anything KIFF won't take as an ask.
    static func askable(method: String, path: String) -> Service? {
        guard plain(path) else { return nil }
        func listed(_ routes: [Route]) -> Route? { routes.first { $0.method == method && matches($0.path, path) } }
        guard let route = listed(askableRoutes), listed(neverAskable) == nil else { return nil }
        return route.service
    }

    /// Whether this session may ask its phone: KIFF's `phone`, with a tenant and a device key to sign the ask.
    static func mayAsk(approvalMode: String?, tenant: String?, hasDeviceKey: Bool) -> Bool {
        approvalMode == "phone" && !(tenant ?? "").isEmpty && hasDeviceKey
    }

    /// A string as JSON writes it: quotes and backslashes escaped, control characters as `\u00XX`.
    static func quoted(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            default:
                if scalar.value < 0x20 { out += String(format: "\\u%04x", scalar.value) } else { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }
}

/// An ask: `POST /v1/me/asks`'s body, exactly an askable act's request. Only `of(_:)` and `of(method:path:body:)`
/// make one.
struct Ask: Equatable {
    /// What's sent: `{"method","url","body"}`, in that order.
    let body: Data

    private init(body: Data) { self.body = body }

    /// The ask for one request: an askable route, a body of text no longer than `Asks.maxBody`, and the whole ask no
    /// longer than `Asks.maxAsk`.
    static func of(method: String, path: String, body: Data) -> Ask? {
        guard let service = Asks.askable(method: method, path: path), body.count <= Asks.maxBody,
              let text = String(data: body, encoding: .utf8),
              body.isEmpty || !Asks.noBody.contains(where: { $0.method == method && Asks.matches($0.path, path) }),
              service != .gateway || Asks.batchAskable(body),
              service != .planque || Asks.grantApproveAskable(body, fresh: Asks.matches(Asks.planqueFresh, path))
        else { return nil }
        let wire = "{\"method\":" + Asks.quoted(method) + ",\"url\":" + Asks.quoted("https://\(service.host)\(path)")
            + ",\"body\":" + Asks.quoted(text) + "}"
        let bytes = Data(wire.utf8)
        return bytes.count <= Asks.maxAsk ? Ask(body: bytes) : nil
    }

    /// The ask for a held call's Approve once, by the hold's id: nil for an id the phone wouldn't read.
    static func approveOnce(heldID: String) -> Ask? {
        of(method: "POST", path: Asks.approveOnce.replacingOccurrences(of: "{id}", with: heldID), body: Data())
    }

    /// A grant's profile, as a computer's ask names it: the profile's own hash alone. KIFF's words for it are the phone's to
    /// read in its own language and sign.
    struct GrantProfile: Equatable {
        let profileSHA256: String
    }

    /// The ask for a Coach connection's approve at planque, by the grant's id, on this session's own account (`tenant`), with
    /// the approve body this Mac showed: the grant's digest and, for a grant with a profile, its hashes. Keys in JCS order.
    /// nil for an id the phone wouldn't read, another account's grant, or a hash that isn't one, which KIFF refuses too.
    static func planqueGrant(_ grant: String, tenant grantTenant: String, ownTenant: String, digest: String,
                             profile: GrantProfile? = nil) -> Ask? {
        guard !ownTenant.isEmpty, grantTenant == ownTenant, Asks.isID(grantTenant), Asks.isID(grant) else { return nil }
        let path = Asks.planqueGrantApprove.replacingOccurrences(of: "{tenant}", with: grantTenant).replacingOccurrences(of: "{id}", with: grant)
        var body = "{\"digest\":" + Asks.quoted(digest)
        if let profile { body += ",\"kiff_profile\":{\"profile_sha256\":" + Asks.quoted(profile.profileSHA256) + "}" }
        return of(method: "POST", path: path, body: Data((body + "}").utf8))
    }

    /// The ask for a fresh sign-in of a connection that signed out, at planque, on this session's own account: the grant's
    /// digest, its profile's hash where it has one, and the hash of the list of connections that come back with it, from
    /// planque's own read (`FreshMoves.sha256`). Keys in JCS order. nil as `planqueGrant` is, or for a hash that isn't one.
    static func planqueFresh(_ grant: String, tenant grantTenant: String, ownTenant: String, digest: String,
                             profile: GrantProfile? = nil, withSHA256: String) -> Ask? {
        guard !ownTenant.isEmpty, grantTenant == ownTenant, Asks.isID(grantTenant), Asks.isID(grant), Asks.isHex64(withSHA256) else { return nil }
        let path = Asks.planqueFresh.replacingOccurrences(of: "{tenant}", with: grantTenant).replacingOccurrences(of: "{id}", with: grant)
        var body = "{\"digest\":" + Asks.quoted(digest)
        if let profile { body += ",\"kiff_profile\":{\"profile_sha256\":" + Asks.quoted(profile.profileSHA256) + "}" }
        body += ",\"with_sha256\":" + Asks.quoted(withSHA256)
        return of(method: "POST", path: path, body: Data((body + "}").utf8))
    }

    /// The ask for Coach's tools step, on a Mac that can't approve: the first start's batch, as tafs cloud wrote it. The phone
    /// draws it only from its own read of the same start, adds the draft, and signs the pair; nil for a start that isn't a pair
    /// or whose batch KIFF wouldn't take as an ask.
    static func coachTools(_ start: CoachStart.FirstStart) -> Ask? {
        guard start.keysOnce, start.startable, start.together, let connect = start.connect, connect.gateway,
              connect.method == "POST", connect.path == Asks.toolsBatch else { return nil }
        return of(method: "POST", path: Asks.toolsBatch, body: connect.body)
    }

    /// The ask for an act, its request as the act would send it: nil for an act KIFF won't take as an ask.
    static func of(_ act: KeyAct) -> Ask? {
        switch act {
        case .confirmDraft, .confirmTrial, .confirmDraftKinds, .installVersion:
            return of(method: act.method, path: act.path, body: act.body)
        default:
            return nil
        }
    }
}

/// Where an ask is.
enum AskStatus: Equatable {
    /// Waiting on the phone.
    case open
    /// The phone signed it: the act is the phone's to finish, not run from here.
    case done
    /// The phone declined it.
    case declined
    /// No one answered in time.
    case expired
    /// Ended without the phone's answer (the phone removed, the act gone).
    case ended
    /// This computer cancelled it (`AsksClient.cancel`): nothing was sent, and it counts as a miss.
    case cancelled
    /// The phone closed it because what it would approve changed while it waited (a planque grant's request): nothing was
    /// signed, and asking again shows the phone the new one. Not a miss.
    case stale
    /// A word this app doesn't know: shown as not known, never as done, and still waited on until the ask's end.
    case notKnown

    init(_ word: String) {
        switch word {
        case "open": self = .open
        case "done": self = .done
        case "declined": self = .declined
        case "expired": self = .expired
        case "ended": self = .ended
        case "cancelled": self = .cancelled
        case "stale": self = .stale
        default: self = .notKnown
        }
    }

    /// Whether the ask is over: done, declined, expired or ended. Open, or a word this app doesn't know, waits on
    /// until the ask's end.
    var isOver: Bool { self != .open && self != .notKnown }
}

/// KIFF's answer about an ask: its `201` once taken, and `GET /v1/me/asks/{id}` after.
struct Asked: Equatable {
    let id: String
    let status: AskStatus
    let expiresAt: String
    /// The name of the phone the ask waits on, as Devices lists it (KIFF's `phone_name`), cleaned and capped as a
    /// device's name is drawn; nil when KIFF names none.
    var phoneName: String? = nil

    /// The most of a phone's name drawn, as for a computer's name on the phone.
    static let maxPhoneName = 64

    /// The ask's id, status and end, as KIFF said them. No id, no status or no end (a time) isn't KIFF's answer: KIFF
    /// always says when an ask ends, and a wait with no end would never stop.
    static func read(_ body: Data) -> Asked? {
        guard let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return nil }
        func text(_ key: String) -> String? { (object[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        guard let id = text("id"), let status = text("status"), let end = text("expires_at"),
              Asked.isTime(end) else { return nil }
        return Asked(id: id, status: AskStatus(status), expiresAt: end, phoneName: name(object["phone_name"]))
    }

    /// The phone KIFF names in a body (an ask, or a refusal such as `asks_paused`), cleaned and capped; nil for none.
    static func phoneName(in body: Data) -> String? {
        name(((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["phone_name"])
    }

    private static func name(_ value: Any?) -> String? {
        (value as? String).map { String(CallNames.visible($0).prefix(maxPhoneName)) }
            .flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
    }

    /// An RFC 3339 time, as KIFF's Go writes one and RFC 3339 allows: `T`, `t` or a space between date and time, 0 to
    /// 9 or more fraction digits, `Z`, `z` or an offset written `+hh:mm`. The date is a real one, and a second may be a
    /// leap second (`60`). `ISO8601DateFormatter` isn't used: on macOS 12 it refuses a space, a lowercase `t` or `z`
    /// and a leap second, and takes a leading space, `+0100` and 30 February, unlike the other apps' readers.
    static func isTime(_ text: String) -> Bool {
        let b = Array(text.utf8)
        func digits(_ at: Int, _ count: Int) -> Int? {
            guard at + count <= b.count else { return nil }
            var n = 0
            for i in at..<(at + count) { guard b[i] >= 0x30, b[i] <= 0x39 else { return nil }; n = n * 10 + Int(b[i] - 0x30) }
            return n
        }
        guard b.count >= 20, let year = digits(0, 4), b[4] == 0x2D, let month = digits(5, 2), b[7] == 0x2D,
              let day = digits(8, 2), [0x54, 0x74, 0x20].contains(b[10]), let hour = digits(11, 2), b[13] == 0x3A,
              let minute = digits(14, 2), b[16] == 0x3A, let second = digits(17, 2) else { return false }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...12).contains(month), (1...days[month - 1]).contains(day), hour <= 23, minute <= 59, second <= 60
        else { return false }
        var at = 19
        if at < b.count, b[at] == 0x2E {
            at += 1
            let start = at
            while at < b.count, b[at] >= 0x30, b[at] <= 0x39 { at += 1 }
            guard at > start else { return false }
        }
        guard at < b.count else { return false }
        if b[at] == 0x5A || b[at] == 0x7A { return at + 1 == b.count }
        guard b[at] == 0x2B || b[at] == 0x2D, at + 6 == b.count, let oh = digits(at + 1, 2), b[at + 3] == 0x3A,
              let om = digits(at + 4, 2) else { return false }
        return oh <= 23 && om <= 59
    }

    /// The path to read this ask again, or nil for an id the phone wouldn't read, or `.`/`..`: either could name
    /// another route.
    var path: String? {
        Asks.isID(id) && id != "." && id != ".." ? "\(Asks.path)/\(id)" : nil
    }
}

/// Why KIFF didn't take an ask.
enum AskRefused: Equatable {
    /// `409 ask_open`: one ask is already waiting on the phone.
    case askOpen
    /// `403 asks_paused`: three asks declined or expired within an hour; the phone lifts it.
    case paused
    /// `403 view_only`: KIFF reads this computer as view now (its phone removed).
    case viewOnly
    /// `400 not_askable`: not an act a phone is asked for.
    case notAskable
    /// `503 ask_unavailable`: try again.
    case unavailable
    /// `403 no_phone_to_ask`: no phone approved this computer's pairing, or it was removed.
    case noPhoneToAsk
    /// `429 asks_stale`: five of this computer's asks closed as changed within an hour; it asks again once the first is an
    /// hour old.
    case staleCapped
    /// Anything else.
    case other

    init(status: Int, body: Data) {
        let word = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["error"] as? String
        switch (status, word) {
        case (409, "ask_open"): self = .askOpen
        case (403, "asks_paused"): self = .paused
        case (403, "view_only"): self = .viewOnly
        case (403, "no_phone_to_ask"): self = .noPhoneToAsk
        case (400, "not_askable"): self = .notAskable
        case (429, "asks_stale"): self = .staleCapped
        case (503, _): self = .unavailable
        default: self = .other
        }
    }
}

/// What sending an ask came to.
enum AskSent: Equatable {
    /// KIFF took it: the phone has it, and this Mac waits on it (`AsksClient.check`).
    case asked(Asked)
    /// KIFF didn't take it, and why; with the phone KIFF names in the refusal, if any (`asks_paused` names it).
    case refused(AskRefused, phoneName: String? = nil)
    /// Nothing sent: this session may not ask, or the act isn't one a phone is asked for.
    case notAsked
    /// KIFF's `401`: the session ended.
    case signedOut
    /// KIFF's answer wasn't one.
    case unexpected
}

/// What reading an ask again came to.
enum AskChecked: Equatable {
    /// Where the ask is now, as KIFF says (`AskStatus.isOver` says whether to stop waiting).
    case now(Asked)
    /// KIFF's `401`: the session ended.
    case signedOut
    /// KIFF refused the read, or its answer was for another ask or none. The wait goes on until the ask's end;
    /// nothing is shown as done.
    case unexpected
}

/// KIFF's asks routes for a session (`POST /v1/me/asks`, `GET /v1/me/asks/{id}`), over the app's transport.
struct AsksClient {
    let transport: Transport
    let session: Session

    /// Asks the phone for `ask`: signed by the device key with nothing asked of the person (`sign` gives the
    /// `KIFF-Device-Signature` value over `POST /v1/me/asks` and these bytes), and sent to KIFF. Nothing is sent for a
    /// session that may not ask.
    func send(_ ask: Ask?, hasDeviceKey: Bool, sign: (Data) throws -> String) async throws -> AskSent {
        guard let ask, Asks.mayAsk(approvalMode: session.approvalMode, tenant: session.tenant, hasDeviceKey: hasDeviceKey)
        else { return .notAsked }
        let request = HTTPRequest(method: "POST", path: Asks.path, headers: [
            "Authorization": "Bearer \(session.accessToken)", "Content-Type": "application/json",
            "KIFF-Device-Signature": try sign(ask.body),
        ], body: ask.body)
        let (status, body) = try await transport.send(request)
        switch status {
        case 401: return .signedOut
        case 200...299:
            guard let asked = Asked.read(body), asked.path != nil else { return .unexpected }
            return .asked(asked)
        default: return .refused(AskRefused(status: status, body: body), phoneName: Asked.phoneName(in: body))
        }
    }

    /// Withdraws `asked`, which this Mac made: `POST /v1/me/asks/{id}/cancel`, no body, signed by the device key as the
    /// ask was. KIFF counts it as a miss, and refuses a phone's answer that lands after it. Its answer is the ask's view,
    /// `cancelled`; another ask's, or a refusal (another device's `404`, `409 ask_not_open`), is no answer.
    func cancel(_ asked: Asked, sign: (Data) throws -> String) async throws -> AskChecked {
        guard let path = asked.path else { return .unexpected }
        let (status, body) = try await transport.send(HTTPRequest(method: "POST", path: "\(path)/cancel", headers: [
            "Authorization": "Bearer \(session.accessToken)", "KIFF-Device-Signature": try sign(Data()),
        ], body: Data()))
        switch status {
        case 401: return .signedOut
        case 200...299:
            guard let now = Asked.read(body), now.id == asked.id else { return .unexpected }
            return .now(now)
        default: return .unexpected
        }
    }

    /// Reads `asked` again at KIFF. An answer about another ask is no answer.
    func check(_ asked: Asked) async throws -> AskChecked {
        guard let path = asked.path else { return .unexpected }
        let (status, body) = try await transport.send(HTTPRequest(method: "GET", path: path, headers: [
            "Authorization": "Bearer \(session.accessToken)",
        ]))
        switch status {
        case 401: return .signedOut
        case 200...299:
            guard let now = Asked.read(body), now.id == asked.id else { return .unexpected }
            return .now(now)
        default: return .unexpected
        }
    }
}
