import Foundation

/// Shopping with a taf (kiff/tafs `docs/commerce.md`, contract `commerce.v1`): what tafs cloud and KIFF answer, as the Mac
/// draws it. Every word the server writes (`words`, `label`, `ack`, an approval's lines) is drawn as sent, in the search's
/// locale; the app acts on codes and states, never on words. Money is an integer of the currency's minor units, formatted
/// here in the person's locale and never converted. Images are KIFF's refs only, never a shop's address.
enum Commerce {
    /// The contract's version, as `contracts/commerce-v1.json` names it.
    static let version = "commerce.v1"

    /// A currency's minor digits, from the platform's ISO 4217 data (Foundation's currency formatter, ICU's): 2 for EUR,
    /// 0 for JPY, 3 for KWD, so an amount in any of the countries KIFF sells in is drawn. A code the platform doesn't know,
    /// or one not written as ISO 4217's three capitals, is refused, never guessed: its amounts aren't drawn
    /// (`Money.written` answers nil).
    ///
    /// Off Apple's platforms (core's Linux build), swift-corelibs-foundation's currency formatter gives every currency two
    /// digits ("¥580.00" for ¥58,000), so its answer isn't ISO 4217's: every code is refused there, never drawn wrong.
    static func minorDigits(_ currency: String) -> Int? {
        guard currency.count == 3, currency.allSatisfy({ ("A"..."Z").contains($0) }),
              Locale.isoCurrencyCodes.contains(currency) else { return nil }
        #if canImport(Darwin)
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        let digits = formatter.maximumFractionDigits
        return (0...3).contains(digits) ? digits : nil
        #else
        return nil
        #endif
    }

    /// An amount in a currency's minor units.
    struct Money: Equatable {
        let minor: Int
        let currency: String

        /// The amount as the person's language writes money, with every minor digit ("€379.00", "¥58,000", "379,00 €"),
        /// in Latin digits where the language's lines use them (`Words.formatLocale`). Nil for a currency the platform
        /// doesn't know.
        func written(_ words: Words) -> String? {
            guard let digits = Commerce.minorDigits(currency) else { return nil }
            var divisor = Decimal(1)
            for _ in 0..<digits { divisor *= 10 }
            let formatter = NumberFormatter()
            formatter.locale = words.formatLocale
            formatter.numberStyle = .currency
            formatter.currencyCode = currency
            formatter.minimumFractionDigits = digits
            formatter.maximumFractionDigits = digits
            return formatter.string(from: NSDecimalNumber(decimal: Decimal(minor) / divisor))
        }
    }

    /// The legal seller, shown before approval and on the receipt, so neither KIFF nor tafs reads as the seller.
    struct Seller: Decodable, Equatable {
        let legalName: String
        let address: String
        let contact: String
    }

    /// A price per unit of measure, only when the shop's feed gives one; never computed by the app.
    struct UnitPrice: Decodable, Equatable {
        struct Per: Decodable, Equatable {
            let qty: Int
            let unit: String
        }
        let minor: Int
        let currency: String
        let per: Per
    }

    /// The shop's delivery for a product, in its words; `minor` nil when the shop hasn't said.
    struct Delivery: Decodable, Equatable {
        let minor: Int?
        let words: String
    }

    /// One thing offered after a refusal or a stopped shop: `kind` is what the app does, `label` the button's words.
    struct NextStep: Decodable, Equatable {
        let kind: String
        let label: String
    }

    /// A search as tafs cloud answers it: `ack` is the one line shown at once.
    struct Search: Decodable, Equatable {
        let id: String
        let words: String
        let photo: Bool
        let photoNote: String?
        let shops: [String]
        let country: String
        let currency: String
        let locale: String
        let ack: String
        let startedAt: String
    }

    /// One line per shop searched. `none` is only for a shop that answered with nothing; one that timed out or stopped
    /// says so. A bot check is final, and offers the person's own Chrome.
    struct ShopLine: Decodable, Equatable {
        let searchID: String
        let shopDomain: String
        let source: String
        let state: String
        let count: Int
        let ms: Int
        let reason: String?
        let words: String
        let final: Bool
        let nextSteps: [NextStep]

        enum CodingKeys: String, CodingKey {
            case searchID = "searchId", shopDomain, source, state, count, ms, reason, words, final, nextSteps
        }

        /// The states the app draws; anything else is drawn as searching, never as found or none.
        static let states: Set<String> = ["searching", "found", "none", "slow", "timed_out", "stopped"]

        /// One line per shop, in its latest state: the stream sends a shop's line again each time it changes, and a line
        /// already final never goes back. Shops keep the order they first appeared in.
        static func latest(_ lines: [ShopLine]) -> [ShopLine] {
            var order: [String] = [], now: [String: ShopLine] = [:]
            for line in lines {
                if let seen = now[line.shopDomain] {
                    if seen.final { continue }
                } else {
                    order.append(line.shopDomain)
                }
                now[line.shopDomain] = line
            }
            return order.compactMap { now[$0] }
        }
    }

    /// One product as its shop sells it. `rank` is the card's number, fixed once shown; a late find has none.
    struct Product: Decodable, Equatable {
        struct Shop: Decodable, Equatable {
            let name: String
            let domain: String
            let country: String
        }
        let id: String
        let rank: Int?
        let title: String
        let thumbRef: String
        let imageRefs: [String]
        let priceMinor: Int
        let currency: String
        let priceFrom: Bool
        let prior30dMinor: Int?
        let unitPrice: UnitPrice?
        let shop: Shop
        /// Nil when the shop didn't state who sells it: the screen says so plainly, never blank, never a guess.
        let seller: Seller?
        let returnsPolicy: String?
        let delivery: Delivery?
        let url: String
        let readAt: String
        let source: String

        enum CodingKeys: String, CodingKey {
            case id, rank, title, thumbRef, imageRefs, priceMinor, currency, priceFrom, prior30dMinor = "prior30dMinor",
                 unitPrice, shop, seller, returnsPolicy, delivery, url, readAt, source
        }

        var price: Money { Money(minor: priceMinor, currency: currency) }
    }

    /// A find after the reply was written: its own card below, the cards already shown left as they are.
    struct Late: Decodable, Equatable {
        let searchID: String
        let kind: String
        let product: Product
        let beatsProductID: String?
        let wasMinor: Int?
        let words: String

        enum CodingKeys: String, CodingKey {
            case searchID = "searchId", kind, product, beatsProductID = "beatsProductId", wasMinor, words
        }
    }

    /// One event of a search's stream; `kind` names the one object it carries.
    struct Event: Decodable, Equatable {
        let id: String
        let kind: String
        let shopLine: ShopLine?
        let product: Product?
        let late: Late?
    }

    /// A cart for one shop and one currency. While its total is an estimate, there's no Approve and no hold.
    struct Cart: Decodable, Equatable {
        struct Line: Decodable, Equatable {
            let productID: String
            let title: String
            let qty: Int
            let unitMinor: Int

            enum CodingKeys: String, CodingKey { case productID = "productId", title, qty, unitMinor }
        }
        let id: String
        let version: Int
        let hash: String?
        let shopDomain: String
        let currency: String
        let lines: [Line]
        let deliveryMinor: Int?
        let discountsMinor: Int
        let totalMinor: Int
        let totalIsEstimate: Bool
        let maxHoldMinor: Int?
        let pricedAt: String?
        let expiresAt: String?
        let words: String
        let seller: Seller?
        let returnsPolicy: String?
    }

    /// A KIFF purchase case as the app draws it before approval: what KIFF's purchase answer needs (the case id, tenant,
    /// hold, digest and version), the signed total and the most the card can hold, and who may sign it. The approval's
    /// words aren't decoded here: they're read from the answer's own bytes (`approvalWords`).
    struct Checkout: Decodable, Equatable {
        struct Hold: Decodable, Equatable {
            let exceptionID: String
            let holdVersion: Int

            enum CodingKeys: String, CodingKey { case exceptionID = "exceptionId", holdVersion }
        }
        struct Approval: Decodable, Equatable {
            let wordsSha256: String
            let approveOn: [String]
        }
        let id: String
        let caseDigest: String
        let version: Int
        let tenant: String
        let hold: Hold
        let signedTotalMinor: Int
        let maxHoldMinor: Int
        let currency: String
        let shopDomain: String
        let seller: Seller?
        let returnsPolicy: String?
        let expiresAt: String
        /// The currency of the Card that pays. Required: a checkout that doesn't say it, or names another currency than
        /// its own, is never approved here (the contract's `rules.other_currency`, fail closed).
        let cardCurrency: String?
        let approval: Approval

        /// Whether this Mac signs it: only with its security key, and only where the approval lists security keys. A Mac
        /// without one, or a checkout for phones only, draws every line and says to approve on the phone, with no Approve.
        func signsHere(securityKey: Bool) -> Bool { securityKey && approval.approveOn.contains("security_key") }

        /// Whether the screen offers Approve: every line drawn (`lines.approvable`), the drawn words' digest
        /// (`Commerce.wordsDigest`) equal to the checkout's `words_sha256`, the Card's currency stated and the checkout's
        /// own, and this Mac able to sign. `why` names the first thing that holds it back: it fails closed here, in one place.
        func approve(_ lines: ApprovalLines, wordsDigest: String, securityKey: Bool) -> (offered: Bool, why: String?) {
            if !lines.approvable { return (false, lines.why) }
            if wordsDigest != approval.wordsSha256 { return (false, "words_sha256") }
            guard let card = cardCurrency, !card.isEmpty else { return (false, "no_card_currency") }
            if card != currency { return (false, "other_currency") }
            if !signsHere(securityKey: securityKey) { return (false, "on_phone") }
            return (true, nil)
        }
    }

    /// A refusal is an answer, not an error: the app acts on `code`, says from `money` whether money moved, and offers
    /// each next step. While money is `unknown`, nothing is bought again.
    struct Refusal: Decodable, Equatable {
        let code: String
        let words: String
        let money: String
        let canRetry: Bool
        let wasMinor: Int?
        let nowMinor: Int?
        let currency: String?
        let nextSteps: [NextStep]
        let cardWindow: String?
        let limitMinor: Int?

        /// Whether the app may buy again: never while the money's outcome is unknown.
        var mayBuyAgain: Bool { money != "unknown" }
    }

    /// What KIFF knows of a purchase case, its states kept apart: the app draws `words` and `timeline` as sent and
    /// derives nothing from the states.
    struct Order: Decodable, Equatable {
        struct Moment: Decodable, Equatable {
            let at: String
            let words: String
        }
        let id: String
        let caseDigest: String
        let state: String
        let payment: String
        let orderState: String
        let reconciliation: String
        let totalMinor: Int
        let currency: String
        let seller: Seller?
        let boughtFor: String
        let chargedBy: String?
        let statementName: String?
        let returnsTo: String?
        let disputesTo: String?
        let receiptURL: String?
        let timeline: [Moment]
        let words: String
        let refusal: Refusal?

        enum CodingKeys: String, CodingKey {
            case id, caseDigest, state, payment, orderState, reconciliation, totalMinor, currency, seller, boughtFor, chargedBy,
                 statementName, returnsTo, disputesTo, receiptURL = "receiptUrl", timeline, words, refusal
        }
    }

    /// An approval's words as the answer sent them: parsed as JSON values from the checkout's own bytes, never through a
    /// keyed decoder, which would rename the keys inside them (`total_note`) and so change their hash. They're drawn as
    /// sent, and hashed as drawn.
    static func approvalWords(checkout: Data) throws -> JCS.Value {
        guard let words = try JCS.parse(checkout)["approval"]?["words"], case .object = words else { throw JCS.Failure.notJSON }
        return words
    }

    /// The words' SHA-256 over their canonical JSON (RFC 8785), as 64 lower-case hex characters: the device signs only when
    /// it equals the checkout's `words_sha256`, so it never signs words other than the ones it drew. Core has no hash of
    /// its own: the app passes SHA-256.
    static func wordsDigest(_ words: JCS.Value, sha256: (Data) -> Data) throws -> String {
        sha256(try JCS.canonical(words)).map { String(format: "%02x", $0) }.joined()
    }

    /// The approval screen's lines, from its words as sent: every key is drawn in the contract's order
    /// (`approvalOrder`), then any other key sorted, but for the labels the screen uses as buttons. The device signs only what it showed, so a key it can't draw (a shape it
    /// doesn't know), or words without `delivery`, mean no Approve: `approvable` is false and `why` says which.
    struct ApprovalLines: Equatable {
        enum Line: Equatable {
            /// One line of words: its key, and its text as sent.
            case text(key: String, String)
            /// A list of items (`lines`, `charges`): each with its name, its quantity when given, and its amount.
            case items(key: String, [Item])
        }
        struct Item: Equatable {
            let name: String
            let quantity: String?
            let amount: String
        }
        /// The keys that are the screen's buttons and toggles, never lines.
        static let labels: Set<String> = ["show_more", "show_less", "prompt"]
        /// The fields a row of `lines` or `charges` may have: any other is in the signed words but never drawn.
        static let itemFields: Set<String> = ["name", "quantity", "amount"]

        let lines: [Line]
        let approvable: Bool
        let why: String?

        /// The keys drawn, in order.
        var drawnKeys: [String] {
            lines.map { line in
                switch line {
                case .text(let key, _), .items(let key, _): return key
                }
            }
        }

        init(_ words: JCS.Value, order: [String]) {
            guard case .object(let object) = words else {
                lines = []; approvable = false; why = "words"; return
            }
            var drawn: [Line] = [], undrawable: [String] = []
            // The answer's own key order where it's known; any key it doesn't list goes after, so none is left out.
            let keys = order.filter { object[$0] != nil } + object.keys.filter { !order.contains($0) }.sorted()
            for key in keys {
                // A label is drawn as a button's text, so it must be text too.
                if Self.labels.contains(key) {
                    if object[key]?.string == nil { undrawable.append(key) }
                    continue
                }
                switch object[key] {
                case .string(let text)?:
                    drawn.append(.text(key: key, text))
                case .array(let values)?:
                    var items: [Item] = []
                    for value in values {
                        // Every field of a row is drawn, or none is signed: a field the screen doesn't draw, or a quantity
                        // that isn't text, makes the whole key undrawable.
                        guard case .object(let row) = value, Set(row.keys).isSubset(of: Self.itemFields),
                              let name = value["name"]?.string, let amount = value["amount"]?.string,
                              row["quantity"] == nil || value["quantity"]?.string != nil else { undrawable.append(key); break }
                        items.append(Item(name: name, quantity: value["quantity"]?.string, amount: amount))
                    }
                    if items.count == values.count { drawn.append(.items(key: key, items)) }
                default:
                    undrawable.append(key)
                }
            }
            lines = drawn
            if let first = undrawable.first {
                approvable = false; why = "undrawn:" + first
            } else if object["delivery"]?.string?.isEmpty != false {
                approvable = false; why = "no_delivery"
            } else {
                approvable = true; why = nil
            }
        }
    }

    /// The order the approval screen draws its words in, as the contract lists them; a key not listed here is drawn after
    /// these, so none is ever left out.
    static let approvalOrder = ["title", "subtitle", "total", "total_note", "lines", "charges", "grant", "card", "card_total",
                                "price_rule", "reason", "seller", "returns", "delivery", "bought_for", "statement", "buys_now",
                                "nothing_until"]

    /// The decoder for every commerce answer: the contract's fields are snake_case.
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
