import Foundation

/// KIFF's side of Plan & usage (`GET /v1/me/usage`), as the iPad's `KIFFClient.Usage`
/// (KIFFClient.swift:629-719): the plan, who bills it, the packs KIFF sells, and members'
/// requests to the account's admins.
struct KIFFUsage: Decodable, Equatable {
    /// Who bills the plan, as the iPad's `KIFFClient.Usage.Billing`: `apple`, `google`, `stripe`
    /// (KIFF) or `contract` (an agreement). Read as the iPad reads it: a billing with no source,
    /// or with a date that doesn't read, is none.
    struct Billing: Decodable, Equatable {
        var source: String
        /// The account moved from Solo in the App Store to Company, which KIFF bills now, and
        /// Solo still renews with Apple on this date unless it's cancelled there.
        var appleSoloUntil: Date? = nil
        enum CodingKeys: String, CodingKey { case source, appleSoloUntil = "apple_solo_until" }
    }

    /// Apple's page for the Apple account's subscriptions, which the App Store opens on a Mac:
    /// where Solo bought in the App Store is managed or cancelled, as the iPad's
    /// `manageSubscriptions`. The app never points anywhere else to buy.
    static let appleSubscriptions = URL(string: "https://apps.apple.com/account/subscriptions")!

    /// What KIFF sells: the packs of credits. On the Mac nothing is bought; a pack is only what
    /// a member asks an admin for.
    struct Store: Decodable, Equatable {
        struct Pack: Decodable, Equatable, Identifiable {
            let id: String
            let name: String
            /// KIFF's line for it, shown as it is.
            let line: String
            /// The pack's credits, from a KIFF that says.
            var credits: Int? = nil
            let appleProduct: String
            /// The First month pack: bought once per account. KIFF drops it once bought.
            var once = false
            enum CodingKeys: String, CodingKey { case id, name, line, credits, appleProduct = "apple_product", once }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.decode(String.self, forKey: .id)
                name = try c.decode(String.self, forKey: .name)
                line = try c.decode(String.self, forKey: .line)
                credits = (try? c.decodeIfPresent(Int.self, forKey: .credits)) ?? nil
                appleProduct = try c.decode(String.self, forKey: .appleProduct)
                once = ((try? c.decodeIfPresent(Bool.self, forKey: .once)) ?? nil) ?? false
            }
        }
        /// One of the Solo plans KIFF lists (kiff/tafs `contracts/kiff-usage-plans.json`): Solo, Solo Plus, Solo Max,
        /// in display order, each in KIFF's words. On the Mac nothing is bought: a plan is only shown, the one the
        /// account is on marked, and where a change is made is said.
        struct Plan: Decodable, Equatable, Identifiable {
            let id: String
            /// "Solo Plus", as KIFF names it in every language.
            let name: String
            /// KIFF's line for it ("3,000 credits a month"), in the reader's language.
            let line: String
            /// The plan the account is on, as KIFF says: never the app's own reading.
            var current = false
            enum CodingKeys: String, CodingKey { case id, name, line, current }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.decode(String.self, forKey: .id)
                name = CallNames.visible(try c.decode(String.self, forKey: .name))
                line = CallNames.visible(try c.decode(String.self, forKey: .line))
                current = ((try? c.decodeIfPresent(Bool.self, forKey: .current)) ?? nil) ?? false
                // `change_note` isn't read: the Mac changes no plan, so what a change does would read as done.
            }
        }

        /// KIFF's lines beside the plans: that unused monthly credits end with the month, and, for a plan billed by
        /// another store, where it's changed.
        struct PlansWords: Decodable, Equatable {
            var noRollover: String? = nil
            var billedElsewhere: String? = nil
            enum CodingKeys: String, CodingKey { case noRollover = "no_rollover", billedElsewhere = "billed_elsewhere" }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                func line(_ key: CodingKeys) -> String? {
                    guard let value = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil else { return nil }
                    let clean = CallNames.visible(value)
                    return clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clean
                }
                noRollover = line(.noRollover)
                billedElsewhere = line(.billedElsewhere)
            }
        }

        let soloProduct: String
        var packs: [Pack] = []
        /// The Solo plans, read leniently: a row that doesn't read is left out, never the store. While KIFF's tiers
        /// are off, Solo alone, and the Mac shows no plans list (`tiers`).
        var plans: [Plan] = []
        var plansWords: PlansWords? = nil
        enum CodingKeys: String, CodingKey { case soloProduct = "solo_product", packs, plans, plansWords = "plans_words" }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            soloProduct = try c.decode(String.self, forKey: .soloProduct)
            packs = ((try? c.decodeIfPresent([Lenient<Pack>].self, forKey: .packs)) ?? nil)?.compactMap(\.value) ?? []
            plans = ((try? c.decodeIfPresent([Lenient<Plan>].self, forKey: .plans)) ?? nil)?.compactMap(\.value) ?? []
            plansWords = (try? c.decodeIfPresent(PlansWords.self, forKey: .plansWords)) ?? nil
        }

        /// The plans to show: only when KIFF lists more than Solo (its tiers are on), and only once KIFF marks the one the
        /// account is on; otherwise none, and Usage reads as it did before tiers.
        var tiers: [Plan] {
            plans.count > 1 && plans.contains(where: \.current) ? plans : []
        }

        /// The packs the app lists, as the iPad's `offered(firstMonth:)`: the First month pack
        /// first, and only while tafs cloud says it can be bought (`firstMonth`); then the packs
        /// that can be bought again. Never the First month pack alone or greyed.
        func offered(firstMonth: Bool) -> [Pack] {
            var listed: [Pack] = []
            if firstMonth, let first = packs.first(where: \.once) { listed.append(first) }
            listed.append(contentsOf: packs.filter { !$0.once })
            return listed
        }
    }

    /// KIFF's plan: "solo", "team" (Company), "company" (an agreement), "internal", or none.
    var plan: String? = nil
    var billing: Billing? = nil
    var store: Store? = nil
    /// Members' requests for a raise or a pack: every open one for someone who manages
    /// billing, this person's own otherwise.
    var requests: [PackRequest]? = nil

    enum CodingKeys: String, CodingKey { case plan, billing, store, requests }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        plan = (try? c.decodeIfPresent(String.self, forKey: .plan)) ?? nil
        billing = (try? c.decodeIfPresent(Billing.self, forKey: .billing)) ?? nil
        store = (try? c.decodeIfPresent(Store.self, forKey: .store)) ?? nil
        requests = ((try? c.decodeIfPresent([Lenient<PackRequest>].self, forKey: .requests)) ?? nil)?.compactMap(\.value)
    }

    /// The words key of the one line on who bills the plan, as the iPad's `billingLine`; nil
    /// when no plan is billed, or by a source this app doesn't know.
    var billingLine: String? {
        switch billing?.source {
        case "apple": return "billing.by_apple"
        case "google": return "billing.by_google_play"
        case "stripe": return "billing.by_kiff"
        case "contract": return "billing.by_agreement"
        default: return nil
        }
    }

    /// Apple bills the plan, so it's managed in the Apple account's subscriptions (Manage).
    var managedByApple: Bool { billing?.source == "apple" }

    /// The tiers this Mac offers on kiff.dev: only when KIFF says kiff.dev sells them to this reader now (`can_buy.web.tiers`,
    /// kiff/cloud#327), less the one the account is on. The Mac keeps no rule of its own; KIFF checks it all again.
    func tiersOnWeb(_ web: WebSale?) -> [Store.Plan] {
        guard web?.tiers == true, let store else { return [] }
        return store.tiers.filter { !$0.current && $0.id != "solo" && Self.webPlan($0.id) != nil }
    }

    /// Solo on kiff.dev: only when KIFF says kiff.dev sells it to this reader now (`can_buy.web.solo`), and the account
    /// isn't on it.
    func soloOnWeb(_ web: WebSale?) -> Store.Plan? {
        guard web?.solo == true, let solo = store?.plans.first(where: { $0.id == "solo" }), !solo.current else { return nil }
        return solo
    }

    /// The credit packs on kiff.dev: exactly the ones KIFF says kiff.dev sells to this reader now (`can_buy.web.packs`),
    /// in the store's order, by KIFF's own id. Never the First month pack, which is bought once in the app stores.
    func packsOnWeb(_ web: WebSale?) -> [Store.Pack] {
        guard let web, let store else { return [] }
        return store.packs.filter { !$0.once && web.packs.contains($0.id) && WebCheckout.pack($0.id).body != nil }
    }

    /// The checkout plan for a tier KIFF lists, from a closed set: "solo_plus" for `plus`, "solo_max" for `max`; nil for
    /// any other, which is never sent.
    static func webPlan(_ tier: String) -> String? {
        switch tier {
        case "solo": return "solo"
        case "plus": return "solo_plus"
        case "max": return "solo_max"
        default: return nil
        }
    }

    /// After a move from Solo to Company, which KIFF bills now, the date Solo still renews with
    /// Apple unless it's cancelled there, as the iPad's `soloStillRenews`; nil otherwise.
    var soloStillRenews: Date? {
        guard billing?.source == "stripe" else { return nil }
        return billing?.appleSoloUntil
    }

    /// One item of a list that reads, or nil, as the iPad's `LenientItem`: one that doesn't
    /// read is left out, never the list.
    private struct Lenient<Item: Decodable>: Decodable {
        let value: Item?
        init(from decoder: Decoder) throws { value = try? Item(from: decoder) }
    }
}

/// A member's request to the account's admins, as the iPad's `KIFFClient.PackRequest`
/// (KIFFClient.swift:723-755): a raise of the spend limit (`kind: "raise"`) or a pack of
/// credits (`kind: "pack"`, naming the pack).
struct PackRequest: Decodable, Equatable, Identifiable {
    let id: String
    let askedBy: String
    /// "raise" or "pack"; a request from a KIFF that doesn't say is for a pack.
    var kind: String = "pack"
    var pack: String? = nil
    var reason: String = ""
    /// open, approved, declined, withdrawn or expired.
    let status: String
    let createdAt: Date
    let expiresAt: Date
    var note: String? = nil
    enum CodingKeys: String, CodingKey { case id, askedBy = "asked_by", kind, pack, reason, status, createdAt = "created_at", expiresAt = "expires_at", note }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        askedBy = try c.decode(String.self, forKey: .askedBy)
        kind = ((try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil) ?? "pack"
        pack = (try? c.decodeIfPresent(String.self, forKey: .pack)) ?? nil
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        status = try c.decode(String.self, forKey: .status)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        expiresAt = try c.decode(Date.self, forKey: .expiresAt)
        note = try c.decodeIfPresent(String.self, forKey: .note)
    }
}

extension AccountClient {
    /// KIFF's side of Plan & usage, as the iPad's `usage()`.
    func usage() async throws -> KIFFUsage { try read(try await send("GET", "/v1/me/usage")) }

    /// Asks the account's admins, with a reason, as the iPad's `askAdmin(raise:pack:reason:)`: for
    /// a raise (`{"kind": "raise", "reason"}`, no pack), or for a pack (`{"pack", "reason"}`,
    /// where no `kind` means a pack).
    func askAdmin(raise: Bool, pack: String?, reason: String) async throws -> PackRequest {
        var body = ["reason": reason]
        if raise { body["kind"] = "raise" } else if let pack { body["pack"] = pack }
        return try read(try await send("POST", "/v1/me/pack-requests", body: try Self.json(body)))
    }

    /// Takes back this person's request, as the iPad's `withdrawRequest`.
    func withdrawRequest(_ id: String) async throws -> PackRequest {
        try read(try await send("POST", "/v1/me/pack-requests/\(CloudClient.escaped(id))/withdraw", body: try Self.json([String: String]())))
    }

    /// Declines a member's request, with a note, as the iPad's `declineRequest`: a signed call,
    /// signed by this Mac's device key over the exact bytes sent.
    func declineRequest(_ id: String, note: String) async throws -> PackRequest {
        try read(try await send("POST", "/v1/me/pack-requests/\(CloudClient.escaped(id))/decline", body: try Self.json(["note": note]), signed: true))
    }

    /// Raises the spend limit one step, as the iPad's `raiseLimit(from:)`: KIFF's `PUT /v1/me/usage/limit` with
    /// `{"from_cents":…,"raise":true}`, **signed** by the device key (`PhoneSignedRules`; not an approval route, and
    /// KIFF's handler takes only someone who manages billing). `from` is the limit the person saw: KIFF refuses
    /// `limit_changed` when it moved meanwhile, and `limit_ceiling` at the most the app may raise it.
    func raiseLimit(from fromCents: Int) async throws {
        let body = Data(#"{"from_cents":\#(fromCents),"raise":true}"#.utf8)
        _ = try await send("PUT", "/v1/me/usage/limit", body: body, signed: true)
    }

    /// Opens KIFF's checkout on kiff.dev (`POST /v1/me/billing/checkout`, `{"plan"}` or `{"pack"}`) and answers its URL,
    /// only when it's Stripe's own checkout page (`https://checkout.stripe.com/…`). What's sent is one of KIFF's plans, from
    /// a closed set, or a pack by KIFF's own id, and nothing else. A refusal is KIFF's code and its words
    /// (`TierCheckoutRefused`).
    func webCheckout(_ item: WebCheckout) async throws -> URL {
        guard let body = item.body else { throw KIFFError.refused(status: 0, code: "not_sold_here") }
        let request = HTTPRequest(method: "POST", path: "/v1/me/billing/checkout", headers: [
            "Authorization": "Bearer \(session.accessToken)", "Accept": "application/json", "Content-Type": "application/json",
            "Accept-Language": language, "User-Agent": "tafs-macos",
        ], body: try Self.json(body))
        let (status, answer) = try await transport.send(request)
        struct Answer: Decodable { var url: String?; var error: String?; var message: String? }
        let read = try? JSONDecoder().decode(Answer.self, from: answer)
        guard (200..<300).contains(status) else {
            throw TierCheckoutRefused(status: status, code: read?.error ?? "", message: read?.message.map(CallNames.visible))
        }
        guard let raw = read?.url, let url = URL(string: raw), url.scheme == "https", url.host == "checkout.stripe.com" else {
            throw KIFFError.unreadable
        }
        return url
    }

    /// A Solo tier's checkout, as before (`webCheckout(.plan)`).
    func tierCheckout(_ tier: String) async throws -> URL { try await webCheckout(.plan(tier)) }

    private static func json(_ fields: [String: String]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(fields)
    }
}

/// What kiff.dev sells this reader now, as KIFF says (`can_buy.web` on `GET /v1/me/usage/credits`, kiff/cloud#327): Solo,
/// the tiers, and the credit packs by id. The stores' own flags (`can_buy.solo`, …) are the app stores', never the web's.
struct WebSale: Equatable {
    var solo = false
    var tiers = false
    var packs: [String] = []
}

extension AccountClient {
    /// What kiff.dev sells this reader now. A KIFF that doesn't say (no `can_buy.web`) sells nothing on the web.
    func webSale() async throws -> WebSale {
        struct Answer: Decodable {
            struct CanBuy: Decodable { let web: Web? }
            struct Web: Decodable { let solo: Bool?; let tiers: Bool?; let packs: [String]? }
            let canBuy: CanBuy?
            enum CodingKeys: String, CodingKey { case canBuy = "can_buy" }
        }
        let answer: Answer = try read(try await send("GET", "/v1/me/usage/credits"))
        guard let web = answer.canBuy?.web else { return WebSale() }
        return WebSale(solo: web.solo == true, tiers: web.tiers == true, packs: web.packs ?? [])
    }
}

/// What the Mac may open KIFF's web checkout for: a plan KIFF lists (`solo`, `plus`, `max`) or a credit pack by KIFF's id.
enum WebCheckout: Equatable {
    case plan(String)
    case pack(String)

    /// The body sent, or nil for anything the Mac doesn't send: a plan outside the closed set, or a pack id that isn't
    /// KIFF's shape (`credits-500`).
    var body: [String: String]? {
        switch self {
        case .plan(let id): return KIFFUsage.webPlan(id).map { ["plan": $0] }
        case .pack(let id):
            return id.range(of: #"^[a-z0-9][a-z0-9-]{0,39}$"#, options: .regularExpression) != nil ? ["pack": id] : nil
        }
    }
}

/// KIFF refused a tier's checkout: its code (`tiers_not_sold`, `billed_by_apple`, `already_subscribed`, …) and its
/// words, which the screen shows as sent.
struct TierCheckoutRefused: Error, Equatable {
    let status: Int
    let code: String
    let message: String?
}
