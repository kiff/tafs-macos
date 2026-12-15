import Foundation

/// What's on sale in one channel for this account, in the reader's language (`GET /v1/offering?channel=web`, kiff/tafs
/// `contracts/kiff-offering-*.json`), as the iPhone's `Offering` reads it: KIFF decides every line, the bar's share, which
/// plan a screen opens on and what can be bought. The Mac sells on kiff.dev, so it reads the web channel. Read leniently:
/// an item that doesn't read is left out, never the list, and a field that doesn't read is as if absent.
struct Offering: Decodable, Equatable {
    struct Item: Decodable, Equatable {
        enum Kind: String { case plan, pack }

        let id: String
        let kind: Kind
        let name: String
        let line: String
        let credits: Int
        var who: String? = nil
        var badge: String? = nil
        var barPercent: Int? = nil
        var included: [String] = []
        /// The product it's sold as in this channel (on kiff.dev, Stripe's price lookup key).
        var product: String? = nil
        var current = false
        var featured = false
        /// It can be bought in this channel now; without it, nothing is drawn to buy it.
        var buy = false
        var change: String? = nil
        var once = false
        /// KIFF's price for it in this channel, as KIFF writes it (`price.text`, "€49"); nil when KIFF sends none.
        var priceText: String? = nil
        /// KIFF's mark: the store has scheduled the account's move to this plan at its renewal (a downgrade chosen in the
        /// period), so there's nothing to choose, which would ask for the same change again.
        var scheduled = false
        /// KIFF's line for a `scheduled` plan, drawn in the button's place as sent ("You'll move to … on …").
        var scheduledLine: String? = nil

        enum CodingKeys: String, CodingKey {
            case id, kind, name, line, credits, who, badge, included, product, current, featured, buy, change, once, price, scheduled
            case scheduledLine = "scheduled_line"
            case barPercent = "bar_pct"
        }
        enum PriceKeys: String, CodingKey { case text }

        init(id: String, kind: Kind, name: String, line: String, credits: Int) {
            self.id = id; self.kind = kind; self.name = name; self.line = line; self.credits = credits
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = Offering.text(c, .id), id.range(of: #"\A[a-z0-9][a-z0-9_-]{0,63}\z"#, options: .regularExpression) != nil,
                  let kind = Offering.text(c, .kind).flatMap(Kind.init(rawValue:)),
                  let name = Offering.text(c, .name),
                  // KIFF's line, or "" where KIFF sends it empty: the plan is still listed (vectors/plan-cards.json).
                  let line = Offering.text(c, .line) ?? ((try? c.decodeIfPresent(String.self, forKey: .line)) ?? nil).map { _ in "" },
                  let credits = (try? c.decodeIfPresent(Int.self, forKey: .credits)) ?? nil, credits > 0 else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "an offering item that doesn't read"))
            }
            self.init(id: id, kind: kind, name: name, line: line, credits: credits)
            who = Offering.text(c, .who)
            badge = Offering.text(c, .badge)
            barPercent = ((try? c.decodeIfPresent(Int.self, forKey: .barPercent)) ?? nil).map { min(max($0, 0), 100) }
            included = ((try? c.decodeIfPresent([String?].self, forKey: .included)) ?? nil)?.compactMap { $0.flatMap(Offering.visible) } ?? []
            product = Offering.text(c, .product)
            current = Offering.flag(c, .current)
            featured = Offering.flag(c, .featured)
            buy = Offering.flag(c, .buy)
            change = Offering.text(c, .change)
            once = Offering.flag(c, .once)
            scheduled = Offering.flag(c, .scheduled)
            scheduledLine = Offering.text(c, .scheduledLine)
            if let price = try? c.nestedContainer(keyedBy: PriceKeys.self, forKey: .price) { priceText = Offering.text(price, .text) }
        }
    }

    /// The channel this was read for (`web`).
    let channel: String
    /// The store that bills purchases in this channel; the channel's own name when KIFF doesn't say.
    var store: String? = nil
    /// Who bills the account's plan (`stripe`, `apple`, `google`, `contract`); nil with no plan.
    var billedBy: String? = nil
    /// Every item that reads, in KIFF's order, each id once.
    var items: [Item] = []
    /// KIFF's line where another store bills the plan: display only, never what decides it.
    var billedElsewhere: String? = nil
    /// KIFF's period for its prices ("a month, VAT included"): without it no price is drawn.
    var perMonth: String? = nil
    /// KIFF's line on kiff.dev while kiff.dev bills the plan: cancel it first, then choose another.
    var cancelFirst: String? = nil
    /// KIFF's line in the plans' place when it lists none.
    var noneWords: String? = nil
    /// KIFF's line under the plans: how they renew, how to cancel, that credits don't roll over.
    var renews: String? = nil

    enum CodingKeys: String, CodingKey { case channel, store, items, words; case billedBy = "billed_by" }
    enum WordKeys: String, CodingKey {
        case billedElsewhere = "billed_elsewhere", perMonth = "per_month", cancelFirst = "cancel_first", none, renews
    }

    init(channel: String, items: [Item] = []) { self.channel = channel; self.items = items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let channel = Offering.text(c, .channel) else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "an offering with no channel"))
        }
        self.init(channel: channel)
        store = Offering.text(c, .store)
        billedBy = Offering.text(c, .billedBy)
        var seen = Set<String>()
        items = (((try? c.decodeIfPresent([Lenient<Item>].self, forKey: .items)) ?? nil) ?? []).compactMap(\.value).filter { seen.insert($0.id).inserted }
        if let words = try? c.nestedContainer(keyedBy: WordKeys.self, forKey: .words) {
            billedElsewhere = Offering.text(words, .billedElsewhere)
            perMonth = Offering.text(words, .perMonth)
            cancelFirst = Offering.text(words, .cancelFirst)
            noneWords = Offering.text(words, .none)
            renews = Offering.text(words, .renews)
        }
    }

    var plans: [Item] { items.filter { $0.kind == .plan } }
    var packs: [Item] { items.filter { $0.kind == .pack } }

    /// Another store bills the account's plan, decided from `billed_by` against this channel's own biller alone.
    var billedByAnother: Bool {
        guard let billedBy else { return false }
        return billedBy != Self.biller(of: store ?? channel)
    }

    /// Who bills purchases made in a channel, as `billed_by` names it: the App Store on `apple`, Google Play on `google`,
    /// Stripe on kiff.dev (`web`). A channel this app doesn't know bills nothing.
    static func biller(of channel: String) -> String? {
        ["apple": "apple", "google": "google", "web": "stripe"][channel]
    }

    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    static func visible(_ value: String) -> String? {
        let clean = CallNames.visible(value)
        return clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clean
    }

    fileprivate static func text<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil).flatMap(visible)
    }

    fileprivate static func flag<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Bool {
        ((try? c.decodeIfPresent(Bool.self, forKey: key)) ?? nil) == true
    }
}

/// What a plan screen draws for an item and what tapping it buys (kiff/tafs `vectors/offering-buy.json`, the same rule
/// on every app): Choose only with KIFF's `buy`, a product, and not current; a plan also not while another store bills the
/// account's plan. A plan that replaces one (a `change`, a plan billed at all, or a current plan) draws Choose only on a
/// store that replaces plans, never on kiff.dev, whose checkout doesn't change plans.
extension Offering {
    enum Draw: String { case choose, current, none }

    enum Tap: Equatable {
        case purchase(String)
        case replace(from: String, to: String)
        /// `not_drawn` (no button was drawn) or `store_account` (the store account doesn't hold the current plan).
        case nothing(String)
    }

    func replaces(_ item: Item) -> Bool {
        item.kind == .plan && (item.change != nil || billedBy != nil || plans.contains(where: \.current))
    }

    func draw(_ item: Item) -> Draw {
        if item.current { return .current }
        guard item.buy, item.product != nil else { return .none }
        if item.kind == .plan {
            if billedByAnother { return .none }
            if replaces(item) {
                guard Self.biller(of: store ?? channel) != "stripe",
                      plans.first(where: \.current)?.product != nil else { return .none }
            }
        }
        return .choose
    }

    /// What tapping the item does, given the subscription product the store account holds for the signed-in account
    /// (`owns`; on kiff.dev there's no store account, so nil).
    func tap(_ item: Item, owns: String?) -> Tap {
        guard draw(item) == .choose, let product = item.product else { return .nothing("not_drawn") }
        guard replaces(item) else { return .purchase(product) }
        guard let from = plans.first(where: \.current)?.product, owns == from else { return .nothing("store_account") }
        return .replace(from: from, to: product)
    }
}

extension AccountClient {
    /// What kiff.dev sells this account (`GET /v1/offering?channel=web`), in the reader's language.
    func offering() async throws -> Offering {
        try read(try await send("GET", "/v1/offering?channel=web"))
    }
}

// MARK: The macOS 12 disk image's plan cards

/// What each plan card draws on the disk image, which sells on kiff.dev (kiff/tafs `vectors/plan-cards.json`, its kiff.dev
/// cases, as Windows and Linux read them): one card per plan KIFF lists, in KIFF's order, for whoever manages billing.
extension Offering {
    /// What's in a card's button's place: never empty.
    enum WebSlot: String {
        /// "Get {plan} on kiff.dev", with KIFF's price: KIFF's checkout opens in the browser.
        case choose
        /// "Current plan".
        case current
        /// KIFF's `scheduled_line`: the store already holds the account's move to this plan at the renewal.
        case scheduled
        /// KIFF's `billed_elsewhere` line: another channel bills the account's plan.
        case billedElsewhere = "billed_elsewhere"
        /// KIFF's `cancel_first` line: kiff.dev bills the plan, and its checkout never changes one.
        case cancelFirst = "cancel_first"
        /// The app's line: KIFF sent no price, or no period for it, so nothing is sold here.
        case notPriced = "not_priced"
        /// The app's line, "Not available here right now", for any other card KIFF's rule draws none for.
        case notAvailable = "not_available"
    }

    /// KIFF's price for a plan, drawn only with KIFF's period for it: never a price without "a month".
    func webPrice(_ item: Item) -> String? {
        perMonth == nil ? nil : item.priceText
    }

    func webSlot(_ item: Item) -> WebSlot {
        if item.current { return .current }
        // KIFF's mark with its line, where a click wouldn't buy (as Android's `cardSlot`); a mark with no line is any card.
        if item.scheduled, item.scheduledLine != nil, draw(item) != .choose { return .scheduled }
        if draw(item) == .choose { return webPrice(item) == nil ? .notPriced : .choose }
        if billedByAnother, billedElsewhere != nil { return .billedElsewhere }
        if let billedBy, billedBy == Self.biller(of: store ?? channel), cancelFirst != nil { return .cancelFirst }
        return .notAvailable
    }

    /// Whether a plan builds on the one before it, so its card can say "Everything in {before}, plus:": the plan before
    /// has lines and a non-empty `line`, and at most one of its lines is missing here, its credits line (the one that
    /// starts with its `line`), which a larger plan replaces.
    static func builds(_ plan: Item, on before: Item) -> Bool {
        let has = Set(plan.included)
        let missing = before.included.filter { !has.contains($0) }
        return !before.included.isEmpty && !before.line.isEmpty && missing.count <= 1 && missing.allSatisfy { $0.hasPrefix(before.line) }
    }

    /// The lines a card lists: all a plan includes, or, when it builds on the plan before, only what it adds, in KIFF's
    /// order, under the plan before. KIFF's own lines, never the app's.
    static func lines(_ plan: Item, after before: Item?) -> (everythingIn: Item?, lines: [String]) {
        guard let before, builds(plan, on: before) else { return (nil, plan.included) }
        let had = Set(before.included)
        // The heading only over something: a plan with the same lines as the one before lists nothing, under no heading.
        let added = plan.included.filter { !had.contains($0) }
        return (added.isEmpty ? nil : before, added)
    }
}
