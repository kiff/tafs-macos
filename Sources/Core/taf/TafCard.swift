import Foundation

/// KIFF's spending windows in the app's own words: KIFF sends a window as its name ("calendar_day"), and tafs cloud's
/// words beside it ("a day", "today"), which may be English where tafs cloud doesn't write the app's language. A window
/// the app knows reads in the app's words (`card.window.*`), in every language it ships; tafs cloud's words name only a
/// window it doesn't know.
enum CardWindow {
    /// "a day", "a week": the window as a limit's span. Nil for a window the app doesn't know.
    static func each(_ raw: String?, _ words: Words) -> String? {
        key(raw).map { words($0.each) }
    }

    /// "today", "this week": the window now, as what's left of it. Nil for a window the app doesn't know.
    static func now(_ raw: String?, _ words: Words) -> String? {
        key(raw).map { words($0.now) }
    }

    private static func key(_ raw: String?) -> (each: String, now: String)? {
        switch raw == "day" ? "calendar_day" : raw {
        case "calendar_day": return ("card.window.a_day", "card.window.today")
        case "week": return ("card.window.a_week", "card.window.this_week")
        case "month": return ("card.window.a_month", "card.window.this_month")
        case "rolling_24h": return ("card.window.any_day", "card.window.last_day")
        case "rolling_7d": return ("card.window.any_week", "card.window.last_week")
        case "rolling_1h": return ("card.window.any_hour", "card.window.last_hour")
        case "lifetime": return ("card.window.in_total", "card.window.so_far")
        default: return nil
        }
    }
}

/// One KIFF Card of a taf, as tafs cloud sends it with the list (`card.cards`): what the taf
/// may do on its own, and how much of it is left. The limits, what was used and what's left are
/// KIFF's numbers (`remaining`, as served); the app writes them and never works one out from the others.
struct TafCard: Decodable, Identifiable, Equatable {
    /// An amount in its smallest unit, with what KIFF says it means ("EUR", 2).
    struct Amount: Decodable, Equatable {
        let minor: Int64
        let unit: String?
        let scale: Int
    }

    /// A total for a window, and what has been used of it; `used` is nil when KIFF couldn't read it.
    struct Total<Value: Decodable & Equatable>: Decodable, Equatable {
        let limit: Value
        let used: Value?
        /// What's left of `limit` this window, as KIFF says it (`remaining`, never below zero), passed on by tafs cloud as
        /// sent: nil where KIFF read no use, or sent none. Drawn as served, never worked out from `limit` and `used`.
        var remaining: Value?
        /// KIFF's window ("calendar_day"), and tafs cloud's words for it ("a day", "today"): `nowWords` reads the
        /// app's own words first.
        var window: String?
        let each: String?
        let now: String?
        /// What of its use is from calls the tool refused, which count until KIFF can confirm nothing moved, in KIFF's
        /// words (`pending_text`), as the iPad's `CardTotal.pending`; nil without any.
        var pendingText: String?
        /// Why its amount has no currency, in KIFF's words (`unit_words`): a tool the Card grants isn't connected any
        /// more. Nil otherwise.
        var unitWords: String?

        enum CodingKeys: String, CodingKey { case limit, used, remaining, window, words = "window_words", pendingText = "pending_text", unitWords = "unit_words" }
        enum WordsKeys: String, CodingKey { case each, now }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            limit = try c.decode(Value.self, forKey: .limit)
            window = (try? c.decodeIfPresent(String.self, forKey: .window)) ?? nil
            used = (try? c.decodeIfPresent(Value.self, forKey: .used)) ?? nil
            remaining = (try? c.decodeIfPresent(Value.self, forKey: .remaining)) ?? nil
            let words = try? c.nestedContainer(keyedBy: WordsKeys.self, forKey: .words)
            each = words.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .each)) ?? nil }
            now = words.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .now)) ?? nil }
            func text(_ key: CodingKeys) -> String? {
                let said = ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)
                return said?.isEmpty == false ? said : nil
            }
            pendingText = text(.pendingText)
            unitWords = text(.unitWords)
        }

        /// The window now ("today"), in the app's words for a window it knows, else tafs cloud's.
        func nowWords(_ words: Words) -> String { CardWindow.now(window, words) ?? now ?? "" }
    }

    /// One thing the Card lets the taf do, in KIFF's words, and what happens outside it.
    struct Rule: Decodable, Equatable {
        /// What KIFF does with a call outside the Card, as tafs cloud names it.
        enum Outside: Equatable {
            /// `hold`: held for the person.
            case hold
            /// `refuse`: refused.
            case refuse
            /// A word this app doesn't know: nothing is said about it.
            case unknown
        }

        let label: String
        /// KIFF's action the rule is on ("stripe_refund"): which connection's tools the Card draws on.
        var action: String?
        let outside: Outside
        /// The most calls in its window, when the rule has such a limit.
        let countPerWindow: Int?
        /// KIFF's window ("calendar_day"), and tafs cloud's words for it: "a day", and "today". The app's own words
        /// come first for a window it knows (`CardWindow`).
        var window: String?
        let each: String?
        var now: String?
        /// KIFF's limits: each call, and the total for the window with the room it has now.
        var perAction: Amount?
        var perWindow: Amount?
        /// Of the total, the extra room given on a held call, and the Card's own limit.
        var extraRoom: Amount?
        var baseLimit: Amount?

        enum CodingKeys: String, CodingKey {
            case label, action, outside, window, countPerWindow = "count_per_window", words = "window_words"
            case perAction = "per_action", perWindow = "per_window", extraRoom = "extra_room", baseLimit = "base_limit"
        }
        enum WordsKeys: String, CodingKey { case each, now }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            label = try c.decode(String.self, forKey: .label)
            action = (try? c.decodeIfPresent(String.self, forKey: .action)) ?? nil
            switch (try? c.decodeIfPresent(String.self, forKey: .outside)) ?? nil {
            case "hold": outside = .hold
            case "refuse": outside = .refuse
            default: outside = .unknown
            }
            countPerWindow = (try? c.decodeIfPresent(Int.self, forKey: .countPerWindow)) ?? nil
            window = (try? c.decodeIfPresent(String.self, forKey: .window)) ?? nil
            let windowWords = try? c.nestedContainer(keyedBy: WordsKeys.self, forKey: .words)
            each = windowWords.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .each)) ?? nil }
            now = windowWords.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .now)) ?? nil }
            perAction = (try? c.decodeIfPresent(Amount.self, forKey: .perAction)) ?? nil
            perWindow = (try? c.decodeIfPresent(Amount.self, forKey: .perWindow)) ?? nil
            extraRoom = (try? c.decodeIfPresent(Amount.self, forKey: .extraRoom)) ?? nil
            baseLimit = (try? c.decodeIfPresent(Amount.self, forKey: .baseLimit)) ?? nil
        }

        /// The rule's limits in one line, as the iPad's `CardRule.summary`, in the shared words:
        /// held above them ("up to €150 each; more asks you first · €2,000 in total a day, then
        /// it asks you"), or refused above them ("≤ €150 each · €2,000 a day · 20 calls a day").
        /// The Card's own total, with its extra room apart, never one sum.
        func summary(_ words: Words) -> String {
            let window = CardWindow.each(self.window, words) ?? each ?? ""
            let now = CardWindow.now(self.window, words) ?? self.now
            // The room apart only with the Card's own total beside it: `per_window` already holds
            // the room, so with no `base_limit` it is the one sum, said once.
            let own = baseLimit != nil && extraRoom != nil ? baseLimit : perWindow
            let room = baseLimit == nil ? nil : extraRoom.map { words("card.extra_room", ["extra": $0.written(language: words.language), "window": now ?? ""]) }
            var parts: [String] = []
            switch outside {
            case .hold:
                if let each = perAction { parts.append(words("card.rule.up_to_each", ["amount": each.written(language: words.language)])) }
                if let own { parts.append(words("card.rule.total_then_asks", ["amount": own.written(language: words.language), "window": window])) }
                if let room { parts.append(room) }
                if let count = countPerWindow {
                    parts.append(count == 0 ? words("card.held.each_call_asks") : words.count("card.rule.calls_then_asks", count, ["window": window]))
                }
            case .refuse, .unknown:
                if let each = perAction { parts.append(words("card.rule.at_most_each", ["amount": each.written(language: words.language)])) }
                if let own { parts.append(own.written(language: words.language) + " " + window) }
                if let room { parts.append(room) }
                if let count = countPerWindow { parts.append(words.count("card.calls_window", count, ["window": window])) }
            }
            return parts.joined(separator: " · ")
        }

        /// The first of a rule's facts on the Card's face: its limit for each call.
        func eachFact(_ words: Words) -> String? {
            guard let each = perAction else { return nil }
            let amount = each.written(language: words.language)
            return outside == .hold ? words("card.rule.up_to_each", ["amount": amount]) : words("card.rule.at_most_each", ["amount": amount])
        }
    }

    let id: String
    let title: String
    let active: Bool
    /// Production, or every environment: what the taf does for real (tafs cloud's `live`).
    let live: Bool
    /// Its totals for each item apart, in tafs cloud's words (`each_item`), as the iPad's `eachItem`; blank lines left out.
    let eachItem: [String]

    /// What of its totals' use is from calls the tool refused, in KIFF's words, as the iPad's `pending`.
    var pending: [String] { [total?.pendingText, calls?.pendingText].compactMap { $0 } }
    /// Why its money total has no currency, in KIFF's words; nil when it has one, as the iPad's `unitWords`.
    var unitWords: String? { total?.unitWords }
    /// Whether its totals are what the taf may do for real: live, and active.
    var countsForReal: Bool { live && active }
    let expires: Date?
    let rules: [Rule]
    /// KIFF's own lines for the Card in force, as the owner signed it ("May move money", "Buys: asks you each time · up to
    /// €5 a purchase · …"): one group for a Card (`lines`), one per Card when a draft's several are shown as one (`ids`,
    /// each with its own `cards[].lines`). Drawn as sent in place of the rules (`rules` are the app's words, which can't
    /// say a purchase rule). A group is drawn in KIFF's words only when **every** Card of it is worded; otherwise none is,
    /// so no Card's limits go missing behind another's block. Empty when KIFF sends none: the rules are drawn as before.
    let kiffLines: [[String]]
    let total: Total<Amount>?
    let calls: Total<Int>?
    /// How KIFF counts each tool the Card covers, as the owner approved it (`counted`): the
    /// tool's title and KIFF's lines, as the iPad's `CardCounted`. Empty when KIFF sends none;
    /// a tool that doesn't read, or has no title or no line, is left out.
    let counted: [Counted]

    /// One tool of a Card, and how KIFF counts it, in KIFF's words.
    struct Counted: Decodable, Equatable {
        let tool: String
        let title: String
        let lines: [String]

        enum CodingKeys: String, CodingKey { case tool, title, lines }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tool = try c.decode(String.self, forKey: .tool)
            title = try c.decode(String.self, forKey: .title)
            lines = try c.decode([String].self, forKey: .lines).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !lines.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "a tool counted with no words"))
            }
        }
    }

    /// Who issued a taf's Cards, on the Card's face, as the iPad's `issuer(of:)`
    /// (AppModel.swift:3468-3470): "You" for whoever manages the taf, else the account's name,
    /// else "The account".
    static func issuer(manages: Bool, account: String?, _ words: Words) -> String {
        manages ? words("common.you") : (account ?? words("card.issued_by_account"))
    }

    enum CodingKeys: String, CodingKey { case id, title, active, live, expires, rules, total, calls, counted, eachItem = "each_item", lines, cards, ids }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        active = ((try? c.decodeIfPresent(Bool.self, forKey: .active)) ?? nil) ?? true
        live = ((try? c.decodeIfPresent(Bool.self, forKey: .live)) ?? nil) ?? false
        eachItem = (((try? c.decodeIfPresent([String].self, forKey: .eachItem)) ?? nil) ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        expires = (try? c.decodeIfPresent(Date.self, forKey: .expires)) ?? nil
        rules = ((try? c.decodeIfPresent([Rule].self, forKey: .rules)) ?? nil) ?? []
        total = (try? c.decodeIfPresent(Total<Amount>.self, forKey: .total)) ?? nil
        calls = (try? c.decodeIfPresent(Total<Int>.self, forKey: .calls)) ?? nil
        struct Lenient: Decodable { let tool: Counted?; init(from decoder: Decoder) throws { tool = try? Counted(from: decoder) } }
        counted = (((try? c.decodeIfPresent([Lenient].self, forKey: .counted)) ?? nil) ?? []).compactMap(\.tool)
        func kept(_ lines: [String]?) -> [String] { (lines ?? []).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        struct Grouped: Decodable { let id: String?; let lines: [String]? }
        let ids = ((try? c.decodeIfPresent([String].self, forKey: .ids)) ?? nil) ?? []
        if ids.isEmpty {
            // One Card: only its own lines; a `cards` list without the ids it covers is never read.
            let own = kept((try? c.decodeIfPresent([String].self, forKey: .lines)) ?? nil)
            kiffLines = own.isEmpty ? [] : [own]
        } else {
            let worded = (((try? c.decodeIfPresent([Grouped].self, forKey: .cards)) ?? nil) ?? [])
            let byID = Dictionary(worded.compactMap { g in g.id.map { ($0, kept(g.lines)) } }, uniquingKeysWith: { first, _ in first })
            let groups = ids.map { byID[$0] ?? [] }
            kiffLines = groups.allSatisfy { !$0.isEmpty } ? groups : []
        }
    }

    /// The Card's large figure: what is left, of its money when it has a total, else of its
    /// calls. Nil when KIFF couldn't say what was used: the app then shows no figure, never a guess.
    enum Figure: Equatable {
        case calls(left: Int, limit: Int, window: String)
        case money(left: Amount, limit: Amount, window: String)
    }

    func figure(_ words: Words) -> Figure? {
        // A Card with a money total says what is left of its money, or nothing: never its
        // calls in place of money it couldn't read.
        if let total {
            // KIFF's own figure, in the limit's own unit, as the iPhone's: below zero breaks KIFF's word, so it reads as
            // no figure, never "-€5 left"; one above the limit is drawn as served (extra room can take it there).
            guard let left = total.remaining, left.minor >= 0, total.limit.unit == left.unit, total.limit.scale == left.scale else { return nil }
            return .money(left: left, limit: total.limit, window: total.nowWords(words))
        }
        if let calls, let left = calls.remaining, left >= 0 {
            return .calls(left: left, limit: calls.limit, window: calls.nowWords(words))
        }
        return nil
    }
}

extension TafCard.Amount {
    /// The amount as the language writes money: "€1,960", "€12.50". A unit that isn't a
    /// currency's code follows the number as written; no unit is the bare number.
    func written(language: String) -> String {
        let places = max(0, min(scale, 6))
        var divisor = Decimal(1)
        for _ in 0..<places { divisor *= 10 }
        let value = Decimal(minor) / divisor
        let formatter = NumberFormatter()
        formatter.locale = Words.formatLocale(language)
        // Whole amounts are written without their zeros, as the apps write money everywhere.
        let whole = places == 0 || minor % Int64(truncating: NSDecimalNumber(decimal: divisor)) == 0
        formatter.minimumFractionDigits = whole ? 0 : places
        formatter.maximumFractionDigits = whole ? 0 : places
        if let unit, unit.count == 3, unit == unit.uppercased(), unit.allSatisfy(\.isLetter) {
            formatter.numberStyle = .currency
            formatter.currencyCode = unit
            return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value) \(unit)"
        }
        formatter.numberStyle = .decimal
        let number = formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
        return unit.map { "\(number) \($0)" } ?? number
    }
}

extension TafCard {
    /// The Card in one line, as the Overview's Card column and the Activity tab say it: what is
    /// left of its money ("€1,960 left today of €2,000"), else of its calls. Nil with no figure.
    func line(_ words: Words) -> String? {
        switch figure(words) {
        case .money(let left, let limit, let window)?:
            return left.written(language: words.language) + " " + words("card.hero.left_of", ["window": window, "limit": limit.written(language: words.language)])
        case .calls(let left, let limit, let window)?:
            // The line holds no number: the figure goes before it, as the Card's face puts it.
            return words.number(left) + " " + words.count("card.hero.calls_left_of", left, ["window": window, "limit": words.number(limit)])
        case nil:
            return nil
        }
    }
}
