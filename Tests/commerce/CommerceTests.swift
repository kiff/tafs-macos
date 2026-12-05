import Foundation

/// kiff/tafs's commerce fixtures at the pin (`contracts/commerce-v1-fixtures`), each decoded with the Mac's own decoders,
/// as the screens read them. Example data only: nothing here is a real shop, price or person.
private let fixtures = URL(fileURLWithPath: ".shared/contracts/commerce-v1-fixtures")

private func fixture(_ name: String) throws -> [String: Any] {
    let data = try Data(contentsOf: fixtures.appendingPathComponent(name))
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure(description: "\(name) isn't an object") }
    return object
}

/// One part of a fixture, decoded as `T` with the commerce decoder.
private func decode<T: Decodable>(_ type: T.Type, _ value: Any?) throws -> T {
    guard let value else { throw Failure(description: "nothing to decode as \(T.self)") }
    return try Commerce.decoder.decode(T.self, from: try JSONSerialization.data(withJSONObject: value))
}

/// The words in a language from the pin's strings, as core reads them (no saved language choice: the App's `Words.load`
/// isn't in core).
private func words(_ language: String) throws -> Words {
    try Words(language: language, folder: URL(fileURLWithPath: ".shared/app/strings"))
}

let commerceTests: [Test] = [
    Test("every commerce fixture is example data, and each is read by a test here") {
        let files = try FileManager.default.contentsOfDirectory(atPath: fixtures.path).filter { $0.hasSuffix(".json") }.sorted()
        let read = ["approval.json", "cart-estimate.json", "cart-priced.json", "late-lower-price.json", "orders.json", "photo-search.json",
                    "product-detail.json", "refusals.json", "regions.json", "results-cards.json", "search-shop-lines.json"]
        try expectEqual(files, read)
        for file in files { try expectEqual(try fixture(file)["example_data"] as? Bool, true) }
    },
    Test("screen 1: the search's one line, then one line per shop with its honest state; a bot check is final and offers the person's Chrome") {
        let page = try fixture("search-shop-lines.json")
        let search = try decode(Commerce.Search.self, page["search"])
        try expect(!search.ack.isEmpty, "the one line shown at once")
        let events = try decode([Commerce.Event].self, page["events"])
        let lines = events.compactMap(\.shopLine)
        try expectEqual(lines.count, events.count)
        for line in lines { try expect(Commerce.ShopLine.states.contains(line.state), line.state) }
        let stopped = try lines.first { $0.reason == "bot_check" }.unwrap("a shop stopped by a bot check")
        try expectEqual(stopped.state, "stopped")
        try expectEqual(stopped.final, true)
        try expectEqual(stopped.nextSteps.map(\.kind), ["open_in_your_chrome"])
        // One line per shop, in its latest state, in the order shops first appeared; a final state never goes back.
        let latest = Commerce.ShopLine.latest(lines)
        // Each domain once, in first-seen order (no NSOrderedSet: on Linux it boxes Swift strings and doesn't dedupe them).
        var seen = Set<String>()
        try expectEqual(latest.map(\.shopDomain), lines.map(\.shopDomain).filter { seen.insert($0).inserted })
        try expectEqual(latest.first { $0.shopDomain == "tv-shop-a.example" }?.state, "found")
        try expectEqual(latest.first { $0.shopDomain == "tienda-c.example" }?.state, "timed_out")
        let backwards = Commerce.ShopLine.latest([stopped, Commerce.ShopLine(searchID: stopped.searchID, shopDomain: stopped.shopDomain, source: stopped.source,
                                                                             state: "searching", count: 0, ms: 0, reason: nil, words: "", final: false, nextSteps: [])])
        try expectEqual(backwards.map(\.state), ["stopped"])
        // A shop that timed out or stopped is never "none".
        for line in lines where line.state == "none" { try expect(line.reason == nil, line.shopDomain) }
    },
    Test("screen 2: the cards, numbered once and in order, each with its shop's own domain and a KIFF thumbnail ref") {
        let page = try fixture("results-cards.json")
        let products = try decode([Commerce.Event].self, page["events"]).compactMap(\.product)
        try expectEqual(products.map(\.rank), [1, 2, 3])
        for product in products {
            try expect(product.url.hasPrefix("https://"), product.url)
            try expectEqual(URL(string: product.url)?.host?.hasSuffix(product.shop.domain), true)
            try expect(!product.thumbRef.isEmpty && !product.thumbRef.contains("/"), "a ref, never an address: \(product.thumbRef)")
            try expect(product.price.written(try words("en")) != nil, product.currency)
        }
    },
    Test("screen 3: a late, lower price comes as its own card with what it beats, in the same currency") {
        let events = try decode([Commerce.Event].self, try fixture("late-lower-price.json")["events"])
        let late = try events.compactMap(\.late).first { $0.kind == "lower_price" }.unwrap("a lower price")
        try expectEqual(late.product.rank, nil)
        try expect(late.beatsProductID != nil && late.wasMinor != nil, "what it beats")
        try expectEqual(events.last?.kind, "done")
    },
    Test("screen 4: a product's detail names its seller, its returns and its delivery") {
        let product = try decode(Commerce.Product.self, try fixture("product-detail.json")["product"])
        try expect(product.seller?.legalName.isEmpty == false && product.returnsPolicy?.isEmpty == false, "seller and returns")
        // Every key the app writes itself is a shared line at the pin, in every language it ships.
        let english = try words("en")
        for key in ["approve_on_your_phone", "photo_choose", "photo_paste", "price_from", "price_was", "seller_unstated", "show_more",
                    "still_checking", "unit.item", "unit_price"] {
            try expect(english("commerce." + key) != "commerce." + key, "commerce.\(key) at the pin")
        }
        try expect(product.imageRefs.allSatisfy { !$0.contains("/") }, "refs only")
    },
    Test("screen 6: a cart is an estimate with no hold until the shop prices it; priced, its hold and expiry are there") {
        let estimate = try decode(Commerce.Cart.self, try fixture("cart-estimate.json")["cart"])
        try expectEqual(estimate.totalIsEstimate, true)
        try expectEqual(estimate.maxHoldMinor, nil)
        let priced = try decode(Commerce.Cart.self, try fixture("cart-priced.json")["cart"])
        try expectEqual(priced.totalIsEstimate, false)
        try expect(priced.maxHoldMinor != nil && priced.expiresAt != nil && priced.hash != nil, "priced")
        let lines = priced.lines.reduce(0) { $0 + $1.qty * $1.unitMinor }
        try expectEqual(priced.totalMinor, lines + (priced.deliveryMinor ?? 0) - priced.discountsMinor)
    },
    Test("screen 7: a checkout carries what KIFF's purchase answer needs, and a Mac signs it only with its key, only where keys may") {
        let page = try fixture("approval.json")
        let checkout = try decode(Commerce.Checkout.self, page["checkout"])
        try expect(checkout.id.hasPrefix("pc_") && !checkout.tenant.isEmpty && !checkout.hold.exceptionID.isEmpty, "the case")
        try expect(checkout.maxHoldMinor >= checkout.signedTotalMinor, "the card holds at least the total")
        try expectEqual(checkout.signsHere(securityKey: true), true)
        try expectEqual(checkout.signsHere(securityKey: false), false)
        let phoneOnly = try decode(Commerce.Checkout.self, page["phone_only"])
        try expectEqual(phoneOnly.signsHere(securityKey: true), false)
        try expectEqual((page["cannot_sign"] as? [String: Any])?["words"] as? String, "Approve on your phone")
    },
    Test("screen 8: orders keep their states apart; an authorization never reads as ordered") {
        let orders = try decode([Commerce.Order].self, try fixture("orders.json")["orders"])
        try expect(orders.count >= 5, "every state")
        for order in orders where order.payment == "authorized" { try expect(order.reconciliation != "ordered" || order.orderState == "confirmed", order.id) }
        try expect(orders.allSatisfy { !$0.words.isEmpty && !$0.boughtFor.isEmpty }, "words as sent")
    },
    Test("screen 9: a refusal says whether money moved, offers its next steps, and words a Card window with the app's own keys") {
        let refusals = try decode([Commerce.Refusal].self, try fixture("refusals.json")["refusals"])
        for refusal in refusals { try expect(["none", "settled", "unknown"].contains(refusal.money), refusal.code) }
        try expect(refusals.contains { $0.money == "unknown" && !$0.mayBuyAgain }, "nothing bought again while unknown")
        for refusal in refusals {
            guard let window = refusal.cardWindow else { continue }
            try expect(CardWindow.each(window, try words("en")) != nil, "card.window.* for \(window)")
        }
    },
    Test("screen 10: a search from a photo says the photo is used once, never kept") {
        let search = try decode(Commerce.Search.self, try fixture("photo-search.json")["search"])
        try expectEqual(search.photo, true)
        try expect(search.photoNote?.isEmpty == false, "the photo's note")
    },
    Test("regions: yen with no minor digits, and an Arabic search from the UAE, drawn in the person's locale with Latin digits") {
        let regions = try fixture("regions.json")["regions"] as? [[String: Any]] ?? []
        try expectEqual(regions.count, 2)
        for region in regions {
            let search = try decode(Commerce.Search.self, region["search"])
            let products = try decode([Commerce.Event].self, region["events"]).compactMap(\.product)
            try expect(!products.isEmpty, search.locale)
            for product in products { try expectEqual(product.currency, search.currency) }
        }
        let english = try words("en")
        try expectEqual(Commerce.Money(minor: 58000, currency: "JPY").written(english), "¥58,000")
        let arabic = try words("ar")
        let aed = try Commerce.Money(minor: 129900, currency: "AED").written(arabic).unwrap("AED")
        try expect(aed.contains("1,299.00") || aed.contains("1299.00") || aed.contains("1٬299.00") || aed.unicodeScalars.allSatisfy { !(0x660...0x669).contains($0.value) },
                   "Latin digits: \(aed)")
        try expectEqual(Commerce.Money(minor: 37900, currency: "EUR").written(english), "€379.00")
        try expectEqual(Commerce.Money(minor: 100, currency: "XYZ").written(english), nil)
        // Only the contract's codes are drawn, at the digits ISO 4217's table agrees with: a 3-digit currency (KWD, IQD) and
        // any code the contract doesn't list (INR, HUF) are refused in v1, never guessed.
        for code in ["INR", "BRL", "HUF", "IDR", "KWD", "IQD", "VND", "CLF"] {
            try expect(Commerce.minorDigits(code) == nil, code)
            try expect(Commerce.Money(minor: 1250, currency: code).written(english) == nil, code)
        }
        for (code, digits) in [("EUR", 2), ("JPY", 0), ("KRW", 0), ("AED", 2), ("ILS", 2)] { try expectEqual(Commerce.minorDigits(code), digits) }
        for code in ["eur", "EU", "EURO", "XYZ", "€", ""] { try expect(Commerce.minorDigits(code) == nil, code) }
    },
    Test("the commerce screens draw the contract's currencies only, at digits ISO 4217's table agrees with") {
        struct Contract: Decodable {
            struct Money: Decodable { let minor_unit_digits: [String: Int] }
            let money: Money
        }
        let contract = try JSONDecoder().decode(Contract.self, from: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/commerce-v1.json")))
        try expectEqual(Commerce.contractDigits, contract.money.minor_unit_digits)
        for (code, digits) in contract.money.minor_unit_digits {
            try expectEqual(CurrencyDigits.of(code), digits)
            try expectEqual(Commerce.minorDigits(code), digits)
        }
    },
    Test("currency digits: the table is tafs's vector at the pin, code for code, and every vector case reads as it says") {
        struct Vector: Decodable {
            struct Case: Decodable { let code: String; let digits: Int? }
            let digits: [String: Int]
            let no_digits: [String]
            let cases: [Case]
        }
        let vector = try JSONDecoder().decode(Vector.self, from: Data(contentsOf: URL(fileURLWithPath: ".shared/vectors/currency-digits.json")))
        try expectEqual(CurrencyDigits.table, vector.digits)
        for code in vector.no_digits { try expect(CurrencyDigits.of(code) == nil, "\(code) has no digits") }
        for c in vector.cases { try expect(CurrencyDigits.of(c.code) == c.digits, "\(c.code)") }
        // The spend limit draws nothing for a code with no digits or not listed, never a guessed 2.
        for code in ["XAU", "HRK", "XYZ"] { try expect(Usage.Balance.Raise.decimals(code) == nil, code) }
        try expectEqual(Usage.Balance.Raise.decimals("VED"), 2)
    },
]

private extension Optional {
    func unwrap(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: "missing: \(what)") }
        return value
    }
}
